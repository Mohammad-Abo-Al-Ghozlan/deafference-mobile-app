import 'dart:convert';

import 'package:deafference_mobile/core/errors.dart';
import 'package:deafference_mobile/domain/library/manifest.dart';
import 'package:deafference_mobile/domain/matching/matcher.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/samples.dart';

Object? roundTrip(Map<String, Object?> json) => jsonDecode(jsonEncode(json));

LibraryManifest parse(Map<String, Object?> json) => LibraryManifest.parse(roundTrip(json), expectedLanguage: 'ASL');

void main() {
  test('parses the web release shape', () {
    final manifest = parse(sampleManifestJson());
    expect(manifest.version, 3);
    expect(manifest.matchThreshold, 0.55);
    expect(manifest.phrases.map((p) => p.id), <String>['where-hurt', 'call-ambulance', 'thank-you', 'show-id']);
    final ambulance = manifest.phrases[1];
    expect(ambulance.emergency, isTrue);
    expect(ambulance.signs.map((s) => s.clip.format), <ClipFormat>[ClipFormat.glb, ClipFormat.jsonQuat]);
    expect(ambulance.playable, isTrue);
    expect(ambulance.captionAt(0, MatchLanguage.en), 'AMBULANCE');
    expect(ambulance.captionAt(1, MatchLanguage.ar), 'إشارة 2');
    expect(ambulance.searchTexts(MatchLanguage.en), <String>['We are calling an ambulance', 'call an ambulance', 'ambulance is coming']);
  });

  test('fbx clips are kept but the phrase is text only', () {
    final showId = parse(sampleManifestJson()).phrases.last;
    expect(showId.signs.single.clip.format, ClipFormat.fbx);
    expect(showId.playable, isFalse);
  });

  test('clips are deduplicated by id and version, with safe file names', () {
    final shared = sampleSign(gloss: 'HELLO', clipId: 'clip-hello');
    final manifest = parse(sampleManifestJson(phrases: <Map<String, Object?>>[
      samplePhrase(id: 'a', en: 'hello', ar: 'مرحبا', signs: <Map<String, Object?>>[shared]),
      samplePhrase(id: 'b', en: 'hello again', ar: 'مرحبا مجددا', signs: <Map<String, Object?>>[shared, sampleSign(gloss: 'AGAIN', clipId: 'clip-again', format: 'glb')]),
    ]));
    expect(manifest.clips.map((c) => c.fileName).toSet(), <String>{'clip-hello-v1.json', 'clip-again-v1.glb'});
  });

  test('another schema is refused with UnsupportedSchemaException', () {
    expect(() => parse(sampleManifestJson(schema: 'deafference.library.v2')), throwsA(isA<UnsupportedSchemaException>()));
  });

  test('another sign language is refused', () {
    expect(() => parse(sampleManifestJson(language: 'JSL')), throwsA(isA<ManifestFormatException>()));
  });

  test('threshold must be in (0, 1]', () {
    expect(() => parse(sampleManifestJson(threshold: 0)), throwsA(isA<ManifestFormatException>()));
    expect(() => parse(sampleManifestJson(threshold: 1.5)), throwsA(isA<ManifestFormatException>()));
    expect(parse(sampleManifestJson(threshold: 1)).matchThreshold, 1.0);
  });

  test('ids that could escape the content folder are refused', () {
    for (final id in <String>['../evil', 'a/b', r'a\b', '', 'x' * 65]) {
      final json = sampleManifestJson(phrases: <Map<String, Object?>>[
        samplePhrase(id: 'p', en: 'x', ar: 'س', signs: <Map<String, Object?>>[sampleSign(gloss: 'X', clipId: id)]),
      ]);
      expect(() => parse(json), throwsA(isA<ManifestFormatException>()), reason: 'clip id "$id"');
    }
  });

  test('clip URLs must be https or root-relative', () {
    for (final url in <String>['http://cdn.example/x.glb', '//cdn.example/x.glb', 'javascript:alert(1)', 'file:///etc/passwd', 'https://user@cdn.example/x']) {
      final json = sampleManifestJson(phrases: <Map<String, Object?>>[
        samplePhrase(id: 'p', en: 'x', ar: 'س', signs: <Map<String, Object?>>[sampleSign(gloss: 'X', clipId: 'c', url: url)]),
      ]);
      expect(() => parse(json), throwsA(isA<ManifestFormatException>()), reason: url);
    }
    expect(LibraryManifest.isAllowedClipUrl('/content/clips/c.glb'), isTrue);
    expect(LibraryManifest.isAllowedClipUrl('https://cdn.example/c.glb'), isTrue);
  });

  test('a malformed sha256 is refused, uppercase is normalised', () {
    final bad = sampleManifestJson(phrases: <Map<String, Object?>>[
      samplePhrase(id: 'p', en: 'x', ar: 'س', signs: <Map<String, Object?>>[sampleSign(gloss: 'X', clipId: 'c', sha256: 'abc')]),
    ]);
    expect(() => parse(bad), throwsA(isA<ManifestFormatException>()));
    final upper = 'AB' * 32;
    final ok = parse(sampleManifestJson(phrases: <Map<String, Object?>>[
      samplePhrase(id: 'p', en: 'x', ar: 'س', signs: <Map<String, Object?>>[sampleSign(gloss: 'X', clipId: 'c', sha256: upper)]),
    ]));
    expect(ok.phrases.single.signs.single.clip.sha256, upper.toLowerCase());
  });

  test('duplicate phrase ids are refused', () {
    final json = sampleManifestJson(phrases: <Map<String, Object?>>[
      samplePhrase(id: 'same', en: 'a', ar: 'أ'),
      samplePhrase(id: 'same', en: 'b', ar: 'ب'),
    ]);
    expect(() => parse(json), throwsA(isA<ManifestFormatException>()));
  });

  test('wrong types and over-long text are refused with the path in the message', () {
    final json = sampleManifestJson();
    final phrases = (json['phrases']! as List<Map<String, Object?>>);
    phrases.first['emergency'] = 'yes';
    expect(
      () => parse(json),
      throwsA(isA<ManifestFormatException>().having((e) => e.detail, 'detail', contains('manifest.phrases[0].emergency'))),
    );
    final long = sampleManifestJson(phrases: <Map<String, Object?>>[samplePhrase(id: 'p', en: 'x' * 501, ar: 'س')]);
    expect(() => parse(long), throwsA(isA<ManifestFormatException>()));
    expect(() => LibraryManifest.parse(<Object?>[], expectedLanguage: 'ASL'), throwsA(isA<ManifestFormatException>()));
  });

  test('release pointer parses the API body and validates sha256 and URL', () {
    final pointer = ReleasePointer.parse(roundTrip(<String, Object?>{
      'signLanguage': 'ASL',
      'releaseId': '7f0c7c1e-9d43-4c4e-9a52-0d0f0f0f0f0f',
      'version': 3,
      'sha256': 'A' * 64,
      'phraseCount': 4,
      'publishedAt': '2026-11-20T10:00:00.000Z',
      'manifestUrl': '/api/v1/releases/7f0c7c1e-9d43-4c4e-9a52-0d0f0f0f0f0f/manifest',
    }));
    expect(pointer.sha256, 'a' * 64);
    expect(pointer.version, 3);
    expect(
      () => ReleasePointer.parse(roundTrip(<String, Object?>{
        'signLanguage': 'ASL',
        'releaseId': 'x',
        'version': 3,
        'sha256': 'short',
        'phraseCount': 4,
        'publishedAt': 'now',
        'manifestUrl': '/m',
      })),
      throwsA(isA<ManifestFormatException>()),
    );
  });
}
