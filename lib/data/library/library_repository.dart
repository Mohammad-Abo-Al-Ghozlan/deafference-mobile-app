import 'package:flutter/foundation.dart';

import '../../core/config.dart';
import '../../core/diagnostics.dart';
import '../../core/errors.dart';
import '../../domain/library/manifest.dart';
import '../../domain/matching/matcher.dart';
import '../settings/settings_controller.dart';
import 'content_store.dart';
import 'release_api.dart';

enum SyncState {
  idle,
  notConfigured,
  checking,
  upToDate,
  installed,
  notPublished,
  offline,
  needsAppUpdate,
  storageFull,
  damaged,
  failed,
}

/// The active phrase library: a verified Deaf-reviewed release when one is installed, otherwise
/// the bundled prototype (which lives in the player and is English-only).
///
/// Sync (design doc: Release sync) is single-flight: concurrent callers share one run. A release
/// is downloaded into a staging folder, every file verified, and only then activated atomically;
/// any failure leaves the current release untouched.
class LibraryRepository extends ChangeNotifier {
  LibraryRepository({
    required ContentStore store,
    required ReleaseApi? api,
    required SettingsController settings,
    required DiagnosticsLog diagnostics,
    required this.signLanguage,
    DateTime Function()? clock,
    this.downloadConcurrency = 3,
  })  : _store = store,
        _api = api,
        _settings = settings,
        _diagnostics = diagnostics,
        _clock = clock ?? DateTime.now;

  final ContentStore _store;
  final ReleaseApi? _api;
  final SettingsController _settings;
  final DiagnosticsLog _diagnostics;
  final DateTime Function() _clock;
  final String signLanguage;
  final int downloadConcurrency;

  InstalledRelease? _release;
  PhraseMatcher<ReleasePhrase>? _matcher;
  SyncState _state = SyncState.idle;
  DfxException? _lastError;
  Future<SyncState>? _inFlight;

  InstalledRelease? get release => _release;

  /// Matcher over the active release, or null in prototype mode.
  PhraseMatcher<ReleasePhrase>? get matcher => _matcher;

  bool get hasRelease => _release != null;
  SyncState get state => _state;
  DfxException? get lastError => _lastError;
  bool get updatesConfigured => _api != null;
  bool get syncing => _inFlight != null;
  DateTime? get lastChecked => _settings.lastUpdateCheck;

  /// Startup: drop unfinished downloads, then load the active (or previous) release.
  /// Never throws: a damaged content folder must not stop the app from starting.
  Future<void> load() async {
    try {
      await _store.cleanStaging();
      final release = await _store.loadActive(
        expectedLanguage: signLanguage,
        onProblem: (code, detail) => _diagnostics.record('library', code, detail),
      );
      if (release != null) _activate(release);
    } catch (error) {
      _diagnostics.recordError('library', error);
    }
    if (_api == null) _state = SyncState.notConfigured;
    notifyListeners();
  }

  /// Daily check when automatic updates are on (design doc: at most once per 24 h).
  Future<void> maybeAutoSync() async {
    if (_api == null || !_settings.autoUpdate) return;
    final last = _settings.lastUpdateCheck;
    if (last != null && _clock().difference(last) < AppConfig.updateInterval) return;
    await sync();
  }

  /// Checks for a new release now. Concurrent calls share one run.
  Future<SyncState> sync() {
    final running = _inFlight;
    if (running != null) return running;
    final run = _sync().whenComplete(() {
      _inFlight = null;
      notifyListeners();
    });
    _inFlight = run;
    notifyListeners();
    return run;
  }

  Future<SyncState> _sync() async {
    final api = _api;
    if (api == null) return _finish(SyncState.notConfigured);
    _state = SyncState.checking;
    _lastError = null;
    notifyListeners();
    try {
      final current = _release;
      final result = await api.fetchPointer(activeSha256: current?.sha256);
      await _settings.setLastUpdateCheck(_clock());
      switch (result) {
        case PointerNotModified():
          return _finish(SyncState.upToDate);
        case PointerNotPublished():
          return _finish(SyncState.notPublished);
        case PointerFound(:final pointer):
          if (pointer.signLanguage != signLanguage) {
            throw ManifestFormatException('pointer is for ${pointer.signLanguage}');
          }
          if (current != null && current.sha256 == pointer.sha256) return _finish(SyncState.upToDate);
          final installed = await _install(api, pointer);
          _activate(installed);
          _diagnostics.record('library', 'installed', 'v${installed.manifest.version} ${installed.sha256.substring(0, 8)}');
          return _finish(SyncState.installed);
      }
    } on DfxException catch (error) {
      _lastError = error;
      _diagnostics.recordError('sync', error);
      return _finish(_stateFor(error));
    } catch (error) {
      _diagnostics.recordError('sync', error);
      return _finish(SyncState.failed);
    }
  }

  Future<InstalledRelease> _install(ReleaseApi api, ReleasePointer pointer) async {
    final manifestBytes = await api.fetchManifest(pointer);
    final manifest = LibraryManifest.parse(decodeJsonBytes(manifestBytes), expectedLanguage: signLanguage);
    final staged = await _store.createStaging();
    try {
      final queue = manifest.clips.where((clip) => clip.playable).toList();
      var failed = false;
      Future<void> worker() async {
        while (!failed && queue.isNotEmpty) {
          final clip = queue.removeLast();
          try {
            await staged.writeClip(clip, await api.fetchClip(clip));
          } catch (_) {
            failed = true;
            rethrow;
          }
        }
      }

      await Future.wait(<Future<void>>[for (var i = 0; i < downloadConcurrency; i += 1) worker()]);
      return await _store.commit(staged, sha256: pointer.sha256, manifestBytes: manifestBytes, manifest: manifest);
    } catch (_) {
      await staged.discard();
      rethrow;
    }
  }

  /// Visible for tests: make [release] active without a download.
  @visibleForTesting
  void debugActivate(InstalledRelease release) {
    _activate(release);
    notifyListeners();
  }

  void _activate(InstalledRelease release) {
    _release = release;
    _matcher = PhraseMatcher<ReleasePhrase>(
      <MatchEntry<ReleasePhrase>>[
        for (final phrase in release.manifest.phrases)
          MatchEntry<ReleasePhrase>(phrase, <MatchLanguage, List<String>>{
            for (final language in MatchLanguage.values) language: phrase.searchTexts(language),
          }),
      ],
      threshold: release.manifest.matchThreshold,
    );
    _diagnostics.setFact(
      'library.release',
      '${release.manifest.signLanguage} v${release.manifest.version}, ${release.manifest.phrases.length} phrases, ${release.sha256.substring(0, 12)}',
    );
  }

  SyncState _finish(SyncState state) {
    _state = state;
    notifyListeners();
    return state;
  }

  static SyncState _stateFor(DfxException error) => switch (error) {
        NetworkUnavailableException() => SyncState.offline,
        UnsupportedSchemaException() => SyncState.needsAppUpdate,
        IntegrityException() => SyncState.damaged,
        StorageFullException() => SyncState.storageFull,
        HttpStatusException() || ManifestFormatException() || PayloadTooLargeException() || StorageException() || PlayerException() => SyncState.failed,
      };
}
