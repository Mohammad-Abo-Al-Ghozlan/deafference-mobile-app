import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deafference_mobile/core/diagnostics.dart';
import 'package:deafference_mobile/data/library/content_store.dart';
import 'package:deafference_mobile/data/library/library_repository.dart';
import 'package:deafference_mobile/data/library/release_api.dart';
import 'package:deafference_mobile/data/settings/settings_controller.dart';
import 'package:deafference_mobile/domain/matching/matcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/samples.dart';

final Uri apiBase = Uri.parse('https://api.deafference.test');

/// A fake release server: pointer, manifest and clips, with switches to break each part.
class FakeReleaseServer {
  FakeReleaseServer({List<Map<String, Object?>>? phrases, int version = 3}) {
    publish(phrases: phrases, version: version);
  }

  late Uint8List manifestBytes;
  late String sha;
  final Map<String, Uint8List> clips = <String, Uint8List>{};
  final List<String> requests = <String>[];
  bool published = true;
  bool offline = false;
  bool corruptManifest = false;
  bool corruptClip = false;
  int? manifestSizeOverride;

  void publish({List<Map<String, Object?>>? phrases, int version = 3}) {
    clips.clear();
    final rawPhrases = phrases ?? demoPhrases();
    // Give every clip real bytes and the matching sha256, as the web validator records them.
    for (final phrase in rawPhrases) {
      for (final sign in phrase['signs']! as List<Map<String, Object?>>) {
        final clip = sign['clip']! as Map<String, Object?>;
        final bytes = Uint8List.fromList(utf8.encode('{"clip":"${clip['id']}"}'));
        clip['sha256'] = sha256OfBytes(bytes);
        clips[clip['url']! as String] = bytes;
      }
    }
    manifestBytes = Uint8List.fromList(utf8.encode(jsonEncode(sampleManifestJson(version: version, phrases: rawPhrases))));
    sha = sha256OfBytes(manifestBytes);
  }

  MockClient get client => MockClient((request) async {
        requests.add(request.url.path);
        if (offline) throw http.ClientException('no route to host');
        final path = request.url.path;
        if (path == '/api/v1/releases/current') {
          if (!published) return http.Response('{"error":"none"}', 404);
          if (request.headers['If-None-Match'] == '"$sha"') return http.Response('', 304);
          return http.Response(
            jsonEncode(<String, Object?>{
              'signLanguage': 'ASL',
              'releaseId': 'release-1',
              'version': 3,
              'sha256': sha,
              'phraseCount': 4,
              'publishedAt': '2026-11-20T10:00:00.000Z',
              'manifestUrl': '/api/v1/releases/release-1/manifest',
            }),
            200,
          );
        }
        if (path == '/api/v1/releases/release-1/manifest') {
          final size = manifestSizeOverride;
          if (size != null) return http.Response.bytes(Uint8List(size), 200);
          final body = corruptManifest ? Uint8List.fromList(<int>[...manifestBytes, 32]) : manifestBytes;
          return http.Response.bytes(body, 200);
        }
        final clip = clips[path];
        if (clip != null) return http.Response.bytes(corruptClip ? Uint8List.fromList(<int>[...clip, 1]) : clip, 200);
        return http.Response('missing', 404);
      });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late SettingsController settings;
  late DiagnosticsLog diagnostics;
  late DateTime now;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = await SettingsController.load(deviceLanguageCode: 'en');
    diagnostics = DiagnosticsLog();
    temp = await Directory.systemTemp.createTemp('dfx-repo-');
    now = DateTime.utc(2026, 11, 26, 12);
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  bool noStaging() {
    final content = Directory('${temp.path}/content');
    return !content.existsSync() || content.listSync().every((e) => !e.path.contains('staging-'));
  }

  LibraryRepository repository(FakeReleaseServer? server) => LibraryRepository(
        store: ContentStore(Directory('${temp.path}/content')),
        api: server == null ? null : ReleaseApi(client: server.client, apiBase: apiBase, signLanguage: 'ASL'),
        settings: settings,
        diagnostics: diagnostics,
        signLanguage: 'ASL',
        clock: () => now,
      );

  test('without an API base the app never syncs and stays on the prototype', () async {
    final repo = repository(null);
    await repo.load();
    expect(repo.state, SyncState.notConfigured);
    expect(await repo.sync(), SyncState.notConfigured);
    expect(repo.hasRelease, isFalse);
  });

  test('404 means nothing published: prototype stays', () async {
    final server = FakeReleaseServer()..published = false;
    final repo = repository(server);
    await repo.load();
    expect(await repo.sync(), SyncState.notPublished);
    expect(repo.hasRelease, isFalse);
    expect(settings.lastUpdateCheck, now);
  });

  test('a new release is downloaded, verified, installed and matched against', () async {
    final server = FakeReleaseServer();
    final repo = repository(server);
    await repo.load();
    expect(await repo.sync(), SyncState.installed);
    expect(repo.release!.sha256, server.sha);
    expect(repo.release!.manifest.version, 3);
    // The fbx clip is not downloaded; the four playable ones are.
    expect(server.requests.where((p) => p.startsWith('/content/clips/')).length, 4);
    final outcome = repo.matcher!.match('where is the pain', MatchLanguage.en);
    expect(outcome, isA<Matched<Object?>>());
    final arabic = repo.matcher!.match('اين الالم', MatchLanguage.ar);
    expect(arabic, isA<Matched<Object?>>());

    // A fresh repository (next app start) loads it from disk without the network.
    final restarted = repository(null);
    await restarted.load();
    expect(restarted.release?.sha256, server.sha);
  });

  test('304 when the active release is current', () async {
    final server = FakeReleaseServer();
    final repo = repository(server);
    await repo.load();
    await repo.sync();
    expect(await repo.sync(), SyncState.upToDate);
  });

  test('a manifest that does not match the pointer sha256 is rejected', () async {
    final server = FakeReleaseServer()..corruptManifest = true;
    final repo = repository(server);
    await repo.load();
    expect(await repo.sync(), SyncState.damaged);
    expect(repo.hasRelease, isFalse);
    expect(diagnostics.entries.first.code, 'integrity');
    expect(noStaging(), isTrue);
  });

  test('a clip that does not match its sha256 leaves the current release untouched', () async {
    final server = FakeReleaseServer(version: 1);
    final repo = repository(server);
    await repo.load();
    await repo.sync();
    final before = repo.release!.sha256;
    server
      ..publish(version: 2)
      ..corruptClip = true;
    expect(await repo.sync(), SyncState.damaged);
    expect(repo.release!.sha256, before);
    expect(noStaging(), isTrue);
  });

  test('an unknown schema asks for an app update and keeps the last release', () async {
    final server = FakeReleaseServer();
    server.manifestBytes = Uint8List.fromList(utf8.encode(jsonEncode(sampleManifestJson(schema: 'deafference.library.v2'))));
    server.sha = sha256OfBytes(server.manifestBytes);
    final repo = repository(server);
    await repo.load();
    expect(await repo.sync(), SyncState.needsAppUpdate);
    expect(repo.hasRelease, isFalse);
  });

  test('offline keeps the last release and reports offline', () async {
    final server = FakeReleaseServer();
    final repo = repository(server);
    await repo.load();
    await repo.sync();
    server.offline = true;
    expect(await repo.sync(), SyncState.offline);
    expect(repo.hasRelease, isTrue);
  });

  test('an oversized manifest is refused', () async {
    final server = FakeReleaseServer()..manifestSizeOverride = 3 * 1024 * 1024;
    final repo = repository(server);
    await repo.load();
    expect(await repo.sync(), SyncState.failed);
    expect(repo.lastError?.code, 'too_large');
  });

  test('concurrent syncs share one run (single flight)', () async {
    final server = FakeReleaseServer();
    final repo = repository(server);
    await repo.load();
    final results = await Future.wait(<Future<SyncState>>[repo.sync(), repo.sync(), repo.sync()]);
    expect(results, everyElement(SyncState.installed));
    expect(server.requests.where((p) => p == '/api/v1/releases/current').length, 1);
  });

  test('automatic checks run at most once a day and only when switched on', () async {
    final server = FakeReleaseServer();
    final repo = repository(server);
    await repo.load();
    await repo.maybeAutoSync();
    expect(server.requests.length, greaterThan(0));
    server.requests.clear();
    now = now.add(const Duration(hours: 23));
    await repo.maybeAutoSync();
    expect(server.requests, isEmpty);
    now = now.add(const Duration(hours: 2));
    await settings.setAutoUpdate(false);
    await repo.maybeAutoSync();
    expect(server.requests, isEmpty);
    await settings.setAutoUpdate(true);
    await repo.maybeAutoSync();
    expect(server.requests, isNotEmpty);
  });
}
