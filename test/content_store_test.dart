import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deafference_mobile/data/library/content_store.dart';
import 'package:deafference_mobile/domain/library/manifest.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/samples.dart';

void main() {
  late Directory temp;
  late ContentStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('dfx-store-');
    store = ContentStore(Directory('${temp.path}/content'));
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  /// Installs a release built from [phrases] and returns it.
  Future<InstalledRelease> install({int version = 3, List<Map<String, Object?>>? phrases}) async {
    final json = sampleManifestJson(version: version, phrases: phrases);
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(json)));
    final manifest = LibraryManifest.parse(jsonDecode(utf8.decode(bytes)), expectedLanguage: 'ASL');
    final staged = await store.createStaging();
    for (final clip in manifest.clips.where((c) => c.playable)) {
      await staged.writeClip(clip, Uint8List.fromList(utf8.encode('{"clip":"${clip.id}"}')));
    }
    return store.commit(staged, sha256: sha256OfBytes(bytes), manifestBytes: bytes, manifest: manifest);
  }

  test('a committed release loads back, with every playable clip on disk', () async {
    final installed = await install();
    final loaded = await store.loadActive(expectedLanguage: 'ASL');
    expect(loaded, isNotNull);
    expect(loaded!.sha256, installed.sha256);
    expect(loaded.manifest.phrases.length, 4);
    for (final clip in loaded.manifest.clips.where((c) => c.playable)) {
      expect(File('${loaded.directory.path}/clips/${clip.fileName}').existsSync(), isTrue);
    }
    expect(loaded.clipPath(loaded.manifest.clips.first), startsWith('releases/${installed.sha256}/clips/'));
  });

  test('the previous release is kept as fallback and older ones are pruned', () async {
    final first = await install(version: 1);
    final second = await install(version: 2);
    final third = await install(version: 3);
    final releases = Directory('${store.root.path}/releases').listSync().map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last).toSet();
    expect(releases, <String>{second.sha256, third.sha256});
    expect(releases.contains(first.sha256), isFalse);
  });

  test('a tampered manifest on disk falls back to the previous release', () async {
    final good = await install(version: 1);
    final bad = await install(version: 2);
    File('${bad.directory.path}/manifest.json').writeAsStringSync('{"tampered": true}');
    final problems = <String>[];
    final loaded = await store.loadActive(expectedLanguage: 'ASL', onProblem: (code, _) => problems.add(code));
    expect(loaded?.sha256, good.sha256);
    expect(problems, containsAll(<String>['integrity', 'fallback']));
    // The fallback is now the active release.
    expect((await store.loadActive(expectedLanguage: 'ASL'))?.sha256, good.sha256);
  });

  test('a missing clip makes the release unusable', () async {
    final installed = await install();
    final clip = installed.manifest.clips.firstWhere((c) => c.playable);
    File('${installed.directory.path}/clips/${clip.fileName}').deleteSync();
    expect(await store.loadActive(expectedLanguage: 'ASL'), isNull);
  });

  test('unfinished downloads are cleaned at startup and never become active', () async {
    final staged = await store.createStaging();
    final manifest = sampleManifest();
    await staged.writeClip(manifest.clips.first, Uint8List.fromList(<int>[1, 2, 3]));
    expect(staged.directory.existsSync(), isTrue);
    expect(await store.loadActive(expectedLanguage: 'ASL'), isNull);
    await store.cleanStaging();
    expect(staged.directory.existsSync(), isFalse);
  });

  test('discarding a staging folder removes it', () async {
    final staged = await store.createStaging();
    await staged.discard();
    expect(staged.directory.existsSync(), isFalse);
  });
}
