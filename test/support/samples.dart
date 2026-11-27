import 'dart:convert';

import 'package:deafference_mobile/domain/library/manifest.dart';

/// Manifests in the exact shape the web publishes (releases.ts), for tests.
Map<String, Object?> sampleSign({
  required String gloss,
  required String clipId,
  String format = 'json_quat',
  String? sha256,
  String? url,
  int version = 1,
}) {
  return <String, Object?>{
    'gloss': gloss,
    'signId': 'sign-$clipId',
    'clip': <String, Object?>{
      'id': clipId,
      'version': version,
      'url': url ?? '/content/clips/$clipId.${format == 'glb' ? 'glb' : 'json'}',
      'sha256': sha256,
      'format': format,
      'rig': 'deafference-avatar-v1',
      'durationMs': 1200,
      'fps': 30,
      'hasNonManual': false,
    },
  };
}

Map<String, Object?> samplePhrase({
  required String id,
  required String en,
  required String ar,
  List<String> aliasesEn = const <String>[],
  List<String> aliasesAr = const <String>[],
  String sector = 'healthcare',
  bool emergency = false,
  List<Map<String, Object?>>? signs,
}) {
  final signList = signs ?? <Map<String, Object?>>[sampleSign(gloss: id.toUpperCase(), clipId: 'clip-$id')];
  return <String, Object?>{
    'id': id,
    'slug': id,
    'revision': 1,
    'sector': sector,
    'emergency': emergency,
    'text': <String, Object?>{'en': en, 'ar': ar},
    'aliases': <String, Object?>{'en': aliasesEn, 'ar': aliasesAr},
    'gloss': <String, Object?>{
      'en': <String>[for (final sign in signList) sign['gloss']! as String],
      'ar': <String>[for (var i = 0; i < signList.length; i += 1) 'إشارة ${i + 1}'],
    },
    'signs': signList,
  };
}

/// Three demo phrases from the web's landing page library, as a release.
List<Map<String, Object?>> demoPhrases() => <Map<String, Object?>>[
      samplePhrase(
        id: 'where-hurt',
        en: 'Where does it hurt?',
        ar: 'أين تشعر بالألم؟',
        aliasesEn: <String>['where is the pain', 'show me where it hurts'],
        aliasesAr: <String>['أين الألم'],
      ),
      samplePhrase(
        id: 'call-ambulance',
        en: 'We are calling an ambulance',
        ar: 'نحن نتصل بالإسعاف',
        aliasesEn: <String>['call an ambulance', 'ambulance is coming'],
        aliasesAr: <String>['اتصل بالإسعاف'],
        emergency: true,
        signs: <Map<String, Object?>>[
          sampleSign(gloss: 'AMBULANCE', clipId: 'clip-ambulance', format: 'glb'),
          sampleSign(gloss: 'CALL', clipId: 'clip-call'),
        ],
      ),
      samplePhrase(
        id: 'thank-you',
        en: 'Thank you, have a nice day',
        ar: 'شكرًا لك، يومك سعيد',
        aliasesEn: <String>['thanks', 'thank you'],
        aliasesAr: <String>['شكرا'],
        sector: 'general',
      ),
      samplePhrase(
        id: 'show-id',
        en: 'Please show me your ID card',
        ar: 'من فضلك أرني بطاقة هويتك',
        sector: 'government',
        signs: <Map<String, Object?>>[sampleSign(gloss: 'ID-CARD', clipId: 'clip-id', format: 'fbx')],
      ),
    ];

Map<String, Object?> sampleManifestJson({
  String schema = kManifestSchema,
  String language = 'ASL',
  num threshold = 0.55,
  int version = 3,
  List<Map<String, Object?>>? phrases,
}) {
  return <String, Object?>{
    'schema': schema,
    'signLanguage': language,
    'version': version,
    'publishedAt': '2026-11-20T10:00:00.000Z',
    'matchThreshold': threshold,
    'disclaimer': 'Curated phrase-to-sign library reviewed by Deaf signers.',
    'phrases': phrases ?? demoPhrases(),
  };
}

LibraryManifest sampleManifest({List<Map<String, Object?>>? phrases}) =>
    LibraryManifest.parse(jsonDecode(jsonEncode(sampleManifestJson(phrases: phrases))), expectedLanguage: 'ASL');
