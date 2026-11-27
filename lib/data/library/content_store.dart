import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../core/errors.dart';
import '../../domain/library/manifest.dart';

/// An installed, verified release.
class InstalledRelease {
  const InstalledRelease({required this.sha256, required this.manifest, required this.directory});

  /// sha256 of the manifest bytes: the release's identity.
  final String sha256;
  final LibraryManifest manifest;
  final Directory directory;

  /// Path of a clip relative to the content root, as the loopback server serves it.
  String clipPath(ReleaseClip clip) => 'releases/$sha256/clips/${clip.fileName}';
}

/// A release being downloaded. Nothing in it is visible to the app until [ContentStore.commit].
class StagedRelease {
  StagedRelease._(this.directory);

  final Directory directory;
  bool _closed = false;

  Directory get _clips => Directory('${directory.path}/clips');

  Future<void> writeClip(ReleaseClip clip, Uint8List bytes) async {
    if (_closed) throw const StorageException('staging already closed');
    await ContentStore._guard(() async {
      await _clips.create(recursive: true);
      await File('${_clips.path}/${clip.fileName}').writeAsBytes(bytes, flush: true);
    });
  }

  Future<void> discard() async {
    _closed = true;
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
    } on FileSystemException {
      // Startup cleanup removes leftovers.
    }
  }
}

/// Release files on disk, with atomic activation (review decision E4).
///
///   <root>/releases/<sha256>/manifest.json   exact bytes the server published
///   <root>/releases/<sha256>/clips/<id>-v<version>.<glb|json>
///   <root>/active.json                       {"active": sha, "previous": sha|null}
///   <root>/staging-<random>/                 an unfinished download (deleted on failure/startup)
///
/// A release becomes visible only when its folder is complete and renamed into place and
/// active.json is replaced by rename; the previous release stays as the fallback.
class ContentStore {
  ContentStore(this.root, {Random? random}) : _random = random ?? Random();

  final Directory root;
  final Random _random;

  File get _activeFile => File('${root.path}/active.json');

  Directory releaseDirectory(String sha) => Directory('${root.path}/releases/$sha');

  /// Removes unfinished downloads left by a crash or a killed app.
  Future<void> cleanStaging() async {
    if (!await root.exists()) return;
    await for (final entity in root.list(followLinks: false)) {
      if (entity is Directory && _name(entity).startsWith('staging-')) {
        try {
          await entity.delete(recursive: true);
        } on FileSystemException {
          // Try again next start.
        }
      }
    }
  }

  Future<StagedRelease> createStaging() async {
    final suffix = List<int>.generate(8, (_) => _random.nextInt(256)).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final directory = Directory('${root.path}/staging-$suffix');
    await _guard(() => directory.create(recursive: true));
    return StagedRelease._(directory);
  }

  /// Writes the manifest last, moves the folder into place, then switches active.json.
  Future<InstalledRelease> commit(
    StagedRelease staged, {
    required String sha256,
    required Uint8List manifestBytes,
    required LibraryManifest manifest,
  }) async {
    final target = releaseDirectory(sha256);
    final previous = await _readActive();
    await _guard(() async {
      await File('${staged.directory.path}/manifest.json').writeAsBytes(manifestBytes, flush: true);
      await Directory('${root.path}/releases').create(recursive: true);
      if (await target.exists()) await target.delete(recursive: true);
      await staged.directory.rename(target.path);
      staged._closed = true;
      final keep = previous.active != sha256 ? previous.active : previous.previous;
      await _writeActive(active: sha256, previous: keep);
    });
    await _prune();
    return InstalledRelease(sha256: sha256, manifest: manifest, directory: target);
  }

  /// The active release if it is intact, else the previous one, else null.
  Future<InstalledRelease?> loadActive({required String expectedLanguage, void Function(String code, String detail)? onProblem}) async {
    final pointer = await _readActive();
    for (final sha in <String?>[pointer.active, pointer.previous]) {
      if (sha == null) continue;
      try {
        final release = await _load(sha, expectedLanguage);
        if (sha != pointer.active) {
          onProblem?.call('fallback', 'using previous release ${sha.substring(0, 8)}');
          try {
            await _writeActive(active: sha, previous: null);
          } on FileSystemException {
            // Still usable this session; the pointer is fixed on the next successful write.
          }
        }
        return release;
      } on DfxException catch (error) {
        onProblem?.call(error.code, 'release ${sha.substring(0, 8)}: ${error.detail}');
      }
    }
    return null;
  }

  Future<InstalledRelease> _load(String sha, String expectedLanguage) async {
    final directory = releaseDirectory(sha);
    final file = File('${directory.path}/manifest.json');
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on FileSystemException catch (error) {
      throw StorageException('manifest unreadable: ${error.osError?.errorCode ?? ''}');
    }
    if (sha256OfBytes(bytes) != sha) throw const IntegrityException('stored manifest changed');
    final manifest = LibraryManifest.parse(decodeJsonBytes(bytes), expectedLanguage: expectedLanguage);
    final release = InstalledRelease(sha256: sha, manifest: manifest, directory: directory);
    final missing = await _guard(() async {
      for (final clip in manifest.clips) {
        if (!clip.playable) continue;
        if (!await File('${directory.path}/clips/${clip.fileName}').exists()) return clip.id;
      }
      return null;
    });
    if (missing != null) throw StorageException('clip $missing missing');
    return release;
  }

  Future<_ActivePointer> _readActive() async {
    try {
      final json = jsonDecode(await _activeFile.readAsString());
      if (json is Map<String, Object?>) {
        final active = json['active'];
        final previous = json['previous'];
        return _ActivePointer(
          active: active is String && _isSha(active) ? active : null,
          previous: previous is String && _isSha(previous) ? previous : null,
        );
      }
    } on FileSystemException {
      // No release installed yet.
    } on FormatException {
      // A torn write cannot happen (rename), but a damaged file must not stop the app.
    }
    return const _ActivePointer(active: null, previous: null);
  }

  Future<void> _writeActive({required String active, required String? previous}) async {
    await root.create(recursive: true);
    final temp = File('${root.path}/active.json.tmp');
    await temp.writeAsString(jsonEncode(<String, Object?>{'active': active, 'previous': previous}), flush: true);
    await temp.rename(_activeFile.path);
  }

  /// Deletes release folders other than the active and previous ones.
  Future<void> _prune() async {
    final pointer = await _readActive();
    final keep = <String?>{pointer.active, pointer.previous};
    final releases = Directory('${root.path}/releases');
    if (!await releases.exists()) return;
    await for (final entity in releases.list(followLinks: false)) {
      if (entity is Directory && !keep.contains(_name(entity))) {
        try {
          await entity.delete(recursive: true);
        } on FileSystemException {
          // Pruned next time.
        }
      }
    }
  }

  static String _name(FileSystemEntity entity) {
    final segments = entity.uri.pathSegments.where((s) => s.isNotEmpty).toList();
    return segments.isEmpty ? '' : segments.last;
  }

  static bool _isSha(String value) => RegExp(r'^[a-f0-9]{64}$').hasMatch(value);

  /// Runs file work and maps errors: ENOSPC (28 on Linux, Android and Darwin) to
  /// [StorageFullException], anything else to [StorageException].
  static Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on FileSystemException catch (error) {
      final code = error.osError?.errorCode;
      if (code == 28) throw const StorageFullException('no space left on device');
      throw StorageException('${error.message} (${code ?? '-'})');
    }
  }
}

class _ActivePointer {
  const _ActivePointer({required this.active, required this.previous});

  final String? active;
  final String? previous;
}

String sha256OfBytes(List<int> bytes) => sha256.convert(bytes).toString();

/// UTF-8 JSON bytes to a value; malformed input becomes [ManifestFormatException].
Object? decodeJsonBytes(List<int> bytes) {
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException catch (error) {
    throw ManifestFormatException('not JSON: ${error.message}');
  }
}
