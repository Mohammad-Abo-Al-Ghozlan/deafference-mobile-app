import 'dart:convert';
import 'dart:io';

import 'package:deafference_mobile/domain/matching/matcher.dart';
import 'package:deafference_mobile/domain/matching/normalize.dart';
import 'package:flutter_test/flutter_test.dart';

/// Parity with the web matcher (risk R2). test/fixtures/matcher_parity.json is generated from
/// src/components/site/phrase-library.ts by tool/gen_matcher_fixtures.mjs, so these tests compare
/// the Dart port against the web code's own outputs, case by case.
void main() {
  final fixture = jsonDecode(File('test/fixtures/matcher_parity.json').readAsStringSync()) as Map<String, Object?>;
  List<Map<String, Object?>> list(String key) => (fixture[key]! as List<Object?>).cast<Map<String, Object?>>();

  final phrases = list('phrases');
  MatchLanguage languageOf(String code) => code == 'ar' ? MatchLanguage.ar : MatchLanguage.en;
  List<String> texts(Map<String, Object?> phrase, String code) {
    final text = phrase['text']! as Map<String, Object?>;
    final aliases = phrase['aliases']! as Map<String, Object?>;
    return <String>[text[code]! as String, ...(aliases[code]! as List<Object?>).cast<String>()];
  }

  final matcher = PhraseMatcher<String>(
    <MatchEntry<String>>[
      for (final phrase in phrases)
        MatchEntry<String>(phrase['id']! as String, <MatchLanguage, List<String>>{
          MatchLanguage.en: texts(phrase, 'en'),
          MatchLanguage.ar: texts(phrase, 'ar'),
        }),
    ],
    threshold: (fixture['threshold']! as num).toDouble(),
  );

  test('threshold and stopwords are the web values', () {
    expect((fixture['threshold']! as num).toDouble(), kDefaultMatchThreshold);
    expect((fixture['stopwords']! as List<Object?>).cast<String>().toSet(), kStopwords);
  });

  test('normalizeText matches the web normalize() on every fixture input', () {
    final cases = list('normalize');
    expect(cases, isNotEmpty);
    for (final c in cases) {
      final input = c['input']! as String;
      expect(normalizeText(input), c['output']! as String, reason: 'input ${jsonEncode(input)}');
    }
  });

  test('dice and word coverage match the web', () {
    for (final pair in list('pairs')) {
      final a = pair['a']! as String;
      final b = pair['b']! as String;
      expect(diceSimilarity(a, b), closeTo((pair['dice']! as num).toDouble(), 1e-12), reason: 'dice $a | $b');
      expect(wordCoverage(a, b), closeTo((pair['coverage']! as num).toDouble(), 1e-12), reason: 'coverage $a | $b');
    }
  });

  test('per-phrase scores and the best phrase match matchPhrase() on the web', () {
    final cases = list('match');
    expect(cases.length, greaterThan(300));
    for (final c in cases) {
      final input = c['input']! as String;
      final language = languageOf(c['locale']! as String);
      final want = (c['scores']! as List<Object?>).cast<num>().map((n) => n.toDouble()).toList();
      final ranked = matcher.rank(input, language);
      if (want.isEmpty) {
        expect(ranked, isEmpty, reason: 'input ${jsonEncode(input)}');
        continue;
      }
      final byId = <String, double>{for (final s in ranked) s.item: s.score};
      for (var i = 0; i < phrases.length; i += 1) {
        expect(byId[phrases[i]['id']! as String], closeTo(want[i], 1e-12), reason: 'input ${jsonEncode(input)} phrase $i');
      }
      final best = c['best'] as Map<String, Object?>?;
      expect(best, isNotNull);
      expect(ranked.first.item, best!['id']! as String, reason: 'best for ${jsonEncode(input)}');
      expect(ranked.first.score, closeTo((best['score']! as num).toDouble(), 1e-12));
    }
  });

  test('outcomes follow the thresholds: sign, suggest up to three, or refuse', () {
    var matched = 0;
    var suggested = 0;
    var refused = 0;
    for (final c in list('match')) {
      final outcome = matcher.match(c['input']! as String, languageOf(c['locale']! as String));
      final expected = c['best'] as Map<String, Object?>?;
      final score = expected == null ? null : (expected['score']! as num).toDouble();
      switch (outcome) {
        case EmptyQuery<String>():
          expect(expected, isNull);
        case Matched<String>(:final best):
          matched += 1;
          expect(best.score, greaterThanOrEqualTo(kDefaultMatchThreshold));
        case Suggestions<String>(:final options):
          suggested += 1;
          expect(score, lessThan(kDefaultMatchThreshold));
          expect(score, greaterThanOrEqualTo(kSuggestThreshold));
          expect(options.length, inInclusiveRange(1, kMaxSuggestions));
          expect(options.every((o) => o.score >= kSuggestThreshold), isTrue);
        case NoMatch<String>():
          refused += 1;
          expect(score == null || score < kSuggestThreshold, isTrue);
      }
    }
    expect(matched, greaterThan(0));
    expect(suggested, greaterThan(0));
    expect(refused, greaterThan(0));
  });
}
