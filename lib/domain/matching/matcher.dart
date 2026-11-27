import 'dart:math' as math;

import 'normalize.dart';

/// Input languages the matcher knows. Release phrases carry text and aliases for both.
enum MatchLanguage {
  en('en'),
  ar('ar');

  const MatchLanguage(this.code);

  final String code;
}

/// Web defaults (phrase-library.ts MATCH_THRESHOLD). The release manifest carries its own
/// matchThreshold, which wins when present.
const double kDefaultMatchThreshold = 0.55;

/// Below the match threshold but at least this: ask "Did you mean…?" without signing.
const double kSuggestThreshold = 0.30;

/// How many suggestions "Did you mean…?" offers.
const int kMaxSuggestions = 3;

/// Port of STOPWORDS in phrase-library.ts.
const Set<String> kStopwords = <String>{'a', 'an', 'the', 'is', 'are', 'to', 'of', 'please', 'your', 'you', 'do', 'i', 'me', 'my', 'it', 'at', 'in'};

Map<String, int> _bigrams(String text) {
  final s = text.replaceAll(_spaces, ' ');
  final out = <String, int>{};
  for (var i = 0; i < s.length - 1; i += 1) {
    final gram = s.substring(i, i + 2);
    out[gram] = (out[gram] ?? 0) + 1;
  }
  return out;
}

final RegExp _spaces = RegExp(r'\s+');

/// Sørensen–Dice similarity on character bigrams (UTF-16 code units, as in JavaScript).
double diceSimilarity(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0.0;
  final gramsA = _bigrams(a);
  final gramsB = _bigrams(b);
  var overlap = 0;
  var total = 0;
  for (final entry in gramsA.entries) {
    overlap += math.min(entry.value, gramsB[entry.key] ?? 0);
    total += entry.value;
  }
  for (final count in gramsB.values) {
    total += count;
  }
  return total == 0 ? 0.0 : (2 * overlap) / total;
}

/// Share of the candidate's content words (longer than one character, not stopwords) that
/// appear in the input.
double wordCoverage(String input, String candidate) {
  final words = candidate.split(' ').where((w) => w.length > 1 && !kStopwords.contains(w)).toList();
  if (words.isEmpty) return 0.0;
  final have = input.split(' ').toSet();
  return words.where(have.contains).length / words.length;
}

/// The web's per-candidate score: max(dice, 0.9 x coverage). Both arguments are normalised.
double candidateScore(String query, String candidate) =>
    math.max(diceSimilarity(query, candidate), 0.9 * wordCoverage(query, candidate));

/// One phrase's searchable texts per language, normalised once.
class MatchEntry<T> {
  MatchEntry(this.item, Map<MatchLanguage, List<String>> texts)
      : _normalized = <MatchLanguage, List<String>>{
          for (final entry in texts.entries)
            entry.key: entry.value.map(normalizeText).where((t) => t.isNotEmpty).toList(growable: false),
        };

  final T item;
  final Map<MatchLanguage, List<String>> _normalized;

  List<String> candidates(MatchLanguage language) => _normalized[language] ?? const <String>[];
}

class ScoredItem<T> {
  const ScoredItem(this.item, this.score);

  final T item;
  final double score;
}

/// What the counter does with an input.
sealed class MatchOutcome<T> {
  const MatchOutcome();
}

/// Nothing to match (empty after normalisation).
final class EmptyQuery<T> extends MatchOutcome<T> {
  const EmptyQuery();
}

/// Confident: sign it.
final class Matched<T> extends MatchOutcome<T> {
  const Matched(this.best);

  final ScoredItem<T> best;
}

/// Unsure: offer up to three, sign nothing until one is picked.
final class Suggestions<T> extends MatchOutcome<T> {
  const Suggestions(this.options);

  final List<ScoredItem<T>> options;
}

/// Below the suggestion floor: refuse to guess.
final class NoMatch<T> extends MatchOutcome<T> {
  const NoMatch(this.best);

  final ScoredItem<T>? best;
}

/// Ranks phrases for an input the way the web matcher picks its best one, and applies the
/// thresholds: >= [threshold] signs, [kSuggestThreshold]..[threshold] suggests, below refuses.
class PhraseMatcher<T> {
  PhraseMatcher(List<MatchEntry<T>> entries, {double threshold = kDefaultMatchThreshold})
      : _entries = List<MatchEntry<T>>.unmodifiable(entries),
        threshold = (threshold > 0 && threshold <= 1) ? threshold : kDefaultMatchThreshold;

  final List<MatchEntry<T>> _entries;
  final double threshold;

  int get length => _entries.length;

  /// Every phrase with its best candidate score, highest first; ties keep library order, as the
  /// web's strict `score > best.score` does. Empty when the input normalises to nothing.
  List<ScoredItem<T>> rank(String input, MatchLanguage language) => _rank(normalizeText(input), language);

  List<ScoredItem<T>> _rank(String query, MatchLanguage language) {
    if (query.isEmpty) return <ScoredItem<T>>[];
    final scored = <(int, ScoredItem<T>)>[];
    for (var i = 0; i < _entries.length; i += 1) {
      final entry = _entries[i];
      var best = 0.0;
      for (final candidate in entry.candidates(language)) {
        best = math.max(best, candidateScore(query, candidate));
      }
      scored.add((i, ScoredItem<T>(entry.item, best)));
    }
    scored.sort((a, b) {
      final byScore = b.$2.score.compareTo(a.$2.score);
      return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
    });
    return scored.map((pair) => pair.$2).toList(growable: false);
  }

  MatchOutcome<T> match(String input, MatchLanguage language) {
    final query = normalizeText(input);
    if (query.isEmpty) return EmptyQuery<T>();
    final ranked = _rank(query, language);
    if (ranked.isEmpty) return NoMatch<T>(null);
    final best = ranked.first;
    if (best.score >= threshold) return Matched<T>(best);
    if (best.score >= kSuggestThreshold) {
      return Suggestions<T>(ranked.where((s) => s.score >= kSuggestThreshold).take(kMaxSuggestions).toList(growable: false));
    }
    return NoMatch<T>(best);
  }
}
