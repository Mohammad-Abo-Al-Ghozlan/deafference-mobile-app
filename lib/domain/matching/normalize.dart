import 'unicode_tables.dart';

/// Port of `normalize()` from the web app (src/components/site/phrase-library.ts), step for step:
///
///   lowercase -> NFKC -> drop Arabic diacritics and tatweel -> unify alef forms -> ى→ي -> ة→ه
///   -> drop apostrophes -> non letters/digits become spaces -> collapse spaces -> trim
///
/// Dart has no Unicode normalisation, so NFKC is done with generated tables covering the blocks
/// English and Arabic input meet (lib/domain/matching/unicode_tables.dart). Parity with the web
/// is checked by test/matcher_parity_test.dart on fixtures produced by the web code itself.
String normalizeText(String text) {
  var s = _nfkc(text.toLowerCase());
  s = s.replaceAll(_diacritics, '');
  s = s.replaceAll(_alefVariants, 'ا');
  s = s.replaceAll('ى', 'ي');
  s = s.replaceAll('ة', 'ه');
  s = s.replaceAll(_apostrophes, '');
  s = s.replaceAll(_nonWord, ' ');
  s = s.replaceAll(_whitespace, ' ');
  return s.trim();
}

/// Arabic harakat U+064B..U+0652 and tatweel U+0640.
final RegExp _diacritics = RegExp('[ً-ْـ]');

/// إ أ آ
final RegExp _alefVariants = RegExp('[إأآ]');

final RegExp _apostrophes = RegExp("[’']");
final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
final RegExp _whitespace = RegExp(r'\s+');

int _combiningClass(int codePoint) => kCombiningClass[codePoint] ?? 0;

/// NFKC for the covered blocks: compatibility mapping, canonical ordering of combining marks,
/// then canonical composition (UAX #15).
String _nfkc(String input) {
  if (input.isEmpty) return input;
  final codePoints = <int>[];
  for (final rune in input.runes) {
    final mapped = kCompat[rune];
    if (mapped == null) {
      codePoints.add(rune);
    } else {
      codePoints.addAll(mapped.runes);
    }
  }
  _orderMarks(codePoints);
  return String.fromCharCodes(_compose(codePoints));
}

/// Stable sort of every run of combining marks by combining class (runs are a few marks long).
void _orderMarks(List<int> codePoints) {
  var i = 0;
  while (i < codePoints.length) {
    if (_combiningClass(codePoints[i]) == 0) {
      i += 1;
      continue;
    }
    var end = i;
    while (end < codePoints.length && _combiningClass(codePoints[end]) != 0) {
      end += 1;
    }
    for (var k = i + 1; k < end; k += 1) {
      final codePoint = codePoints[k];
      final cls = _combiningClass(codePoint);
      var j = k - 1;
      while (j >= i && _combiningClass(codePoints[j]) > cls) {
        codePoints[j + 1] = codePoints[j];
        j -= 1;
      }
      codePoints[j + 1] = codePoint;
    }
    i = end;
  }
}

/// Canonical composition: a mark joins the last starter unless a mark in between has a class of
/// zero or at least its own (it is "blocked").
List<int> _compose(List<int> codePoints) {
  final out = <int>[codePoints.first];
  var starter = 0;
  var lastClass = _combiningClass(codePoints.first);
  if (lastClass != 0) {
    lastClass = 256;
    starter = -1;
  }
  for (var i = 1; i < codePoints.length; i += 1) {
    final codePoint = codePoints[i];
    final cls = _combiningClass(codePoint);
    if (starter >= 0) {
      final composite = kCompose[(out[starter] << 16) | codePoint];
      if (composite != null && (lastClass < cls || lastClass == 0)) {
        out[starter] = composite;
        continue;
      }
    }
    if (cls == 0) starter = out.length;
    lastClass = cls;
    out.add(codePoint);
  }
  return out;
}
