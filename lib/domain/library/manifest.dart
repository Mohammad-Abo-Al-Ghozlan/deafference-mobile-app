import '../../core/errors.dart';
import '../matching/matcher.dart';

/// Release manifest the web publishes (src/server/modules/content/releases.ts). The app accepts
/// exactly this schema; anything else keeps the last good release (risk R10).
const String kManifestSchema = 'deafference.library.v1';

/// Limits applied while parsing. Generous for real content, small enough that a broken or hostile
/// manifest cannot exhaust memory or reach outside the content folder.
abstract final class ManifestLimits {
  static const int phrases = 2000;
  static const int signsPerPhrase = 40;
  static const int listItems = 40;
  static const int textChars = 500;
  static const int glossChars = 80;
  static const int urlChars = 2000;
}

final RegExp _safeId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final RegExp _sha256 = RegExp(r'^[a-fA-F0-9]{64}$');

enum ClipFormat {
  glb('glb'),
  jsonQuat('json_quat'),
  fbx('fbx'),
  unknown('unknown');

  const ClipFormat(this.wire);

  /// The name used in the manifest and the player protocol.
  final String wire;

  static ClipFormat parse(String raw) {
    for (final format in values) {
      if (format.wire == raw && format != unknown) return format;
    }
    return unknown;
  }
}

class LocalizedText {
  const LocalizedText({required this.en, required this.ar});

  final String en;
  final String ar;

  String of(MatchLanguage language) => language == MatchLanguage.ar ? ar : en;
}

class LocalizedList {
  const LocalizedList({required this.en, required this.ar});

  final List<String> en;
  final List<String> ar;

  List<String> of(MatchLanguage language) => language == MatchLanguage.ar ? ar : en;
}

class ReleaseClip {
  const ReleaseClip({
    required this.id,
    required this.version,
    required this.url,
    required this.sha256,
    required this.format,
    required this.formatName,
    required this.rig,
    required this.durationMs,
    required this.fps,
    required this.hasNonManual,
  });

  final String id;
  final int version;

  /// https URL or root-relative path, as published.
  final String url;

  /// Lowercase hex, or null when the release did not record one.
  final String? sha256;
  final ClipFormat format;

  /// The format exactly as published (kept for diagnostics when unknown).
  final String formatName;
  final String rig;
  final int durationMs;
  final int fps;
  final bool hasNonManual;

  /// Formats the player can sign (review decision E1).
  bool get playable => format == ClipFormat.glb || format == ClipFormat.jsonQuat;

  /// Local file name: ids are validated against [_safeId], so this never contains a path.
  String get fileName => '$id-v$version.${format == ClipFormat.glb ? 'glb' : 'json'}';
}

class ReleaseSign {
  const ReleaseSign({required this.gloss, required this.signId, required this.clip});

  final String gloss;
  final String signId;
  final ReleaseClip clip;
}

class ReleasePhrase {
  const ReleasePhrase({
    required this.id,
    required this.slug,
    required this.revision,
    required this.sector,
    required this.emergency,
    required this.text,
    required this.aliases,
    required this.gloss,
    required this.signs,
  });

  final String id;
  final String slug;
  final int revision;
  final String sector;
  final bool emergency;
  final LocalizedText text;
  final LocalizedList aliases;

  /// Caption per sign, per language (illustrative labels, not transcriptions).
  final LocalizedList gloss;
  final List<ReleaseSign> signs;

  /// True when every sign has a clip the player can sign.
  bool get playable => signs.isNotEmpty && signs.every((s) => s.clip.playable);

  /// Texts the matcher searches for [language]: the phrase, then its aliases.
  List<String> searchTexts(MatchLanguage language) => <String>[text.of(language), ...aliases.of(language)];

  /// Caption for sign [index] in [language], falling back to the sign's own gloss.
  String captionAt(int index, MatchLanguage language) {
    final labels = gloss.of(language);
    if (labels.length == signs.length && index >= 0 && index < labels.length) return labels[index];
    if (index >= 0 && index < signs.length) return signs[index].gloss;
    return '';
  }
}

class LibraryManifest {
  const LibraryManifest({
    required this.signLanguage,
    required this.version,
    required this.publishedAt,
    required this.matchThreshold,
    required this.disclaimer,
    required this.phrases,
  });

  final String signLanguage;
  final int version;
  final String publishedAt;
  final double matchThreshold;
  final String disclaimer;
  final List<ReleasePhrase> phrases;

  /// Every distinct clip in the release (one download per clip version).
  List<ReleaseClip> get clips {
    final byFile = <String, ReleaseClip>{};
    for (final phrase in phrases) {
      for (final sign in phrase.signs) {
        byFile.putIfAbsent(sign.clip.fileName, () => sign.clip);
      }
    }
    return byFile.values.toList(growable: false);
  }

  /// Validates and parses decoded JSON. Throws [UnsupportedSchemaException] for another schema
  /// and [ManifestFormatException] for anything malformed or over a limit.
  static LibraryManifest parse(Object? json, {required String expectedLanguage}) {
    final root = JsonReader.object(json, 'manifest');
    final schema = root.string('schema', maxChars: 80);
    if (schema != kManifestSchema) throw UnsupportedSchemaException(schema);
    final language = root.string('signLanguage', maxChars: 16);
    if (language != expectedLanguage) {
      throw ManifestFormatException('manifest.signLanguage is $language, expected $expectedLanguage');
    }
    final threshold = root.number('matchThreshold');
    if (!(threshold > 0 && threshold <= 1)) throw const ManifestFormatException('manifest.matchThreshold out of range');
    final phraseList = root.list('phrases', maxItems: ManifestLimits.phrases);
    final phrases = <ReleasePhrase>[];
    final ids = <String>{};
    for (var i = 0; i < phraseList.length; i += 1) {
      final phrase = _phrase(JsonReader.object(phraseList[i], 'manifest.phrases[$i]'));
      if (!ids.add(phrase.id)) throw ManifestFormatException('manifest.phrases[$i].id is duplicated');
      phrases.add(phrase);
    }
    return LibraryManifest(
      signLanguage: language,
      version: root.integer('version', min: 1, max: 1000000),
      publishedAt: root.string('publishedAt', maxChars: 40),
      matchThreshold: threshold,
      disclaimer: root.string('disclaimer', maxChars: 2000, allowEmpty: true),
      phrases: List<ReleasePhrase>.unmodifiable(phrases),
    );
  }

  static ReleasePhrase _phrase(JsonReader p) {
    final signList = p.list('signs', maxItems: ManifestLimits.signsPerPhrase);
    final signs = <ReleaseSign>[
      for (var i = 0; i < signList.length; i += 1) _sign(JsonReader.object(signList[i], '${p.path}.signs[$i]')),
    ];
    final text = p.child('text');
    final aliases = p.child('aliases');
    final gloss = p.child('gloss');
    return ReleasePhrase(
      id: p.id('id'),
      slug: p.string('slug', maxChars: 120),
      revision: p.integer('revision', min: 0, max: 1000000),
      sector: p.string('sector', maxChars: 40),
      emergency: p.boolean('emergency'),
      text: LocalizedText(
        en: text.string('en', maxChars: ManifestLimits.textChars),
        ar: text.string('ar', maxChars: ManifestLimits.textChars),
      ),
      aliases: LocalizedList(
        en: aliases.strings('en', maxChars: ManifestLimits.textChars),
        ar: aliases.strings('ar', maxChars: ManifestLimits.textChars),
      ),
      gloss: LocalizedList(
        en: gloss.strings('en', maxChars: ManifestLimits.glossChars),
        ar: gloss.strings('ar', maxChars: ManifestLimits.glossChars),
      ),
      signs: List<ReleaseSign>.unmodifiable(signs),
    );
  }

  static ReleaseSign _sign(JsonReader s) {
    final c = s.child('clip');
    final url = c.string('url', maxChars: ManifestLimits.urlChars);
    if (!isAllowedClipUrl(url)) throw ManifestFormatException('${c.path}.url must be https or root-relative');
    final sha = c.optionalString('sha256');
    if (sha != null && !_sha256.hasMatch(sha)) throw ManifestFormatException('${c.path}.sha256 is not a sha256');
    final formatName = c.string('format', maxChars: 20);
    return ReleaseSign(
      gloss: s.string('gloss', maxChars: ManifestLimits.glossChars),
      signId: s.id('signId'),
      clip: ReleaseClip(
        id: c.id('id'),
        version: c.integer('version', min: 1, max: 1000000),
        url: url,
        sha256: sha?.toLowerCase(),
        format: ClipFormat.parse(formatName),
        formatName: formatName,
        rig: c.string('rig', maxChars: 80),
        durationMs: c.integer('durationMs', min: 1, max: 60000),
        fps: c.integer('fps', min: 1, max: 240),
        hasNonManual: c.boolean('hasNonManual'),
      ),
    );
  }

  /// The server's assetUrl rule: an https URL or a root-relative path (not protocol-relative).
  static bool isAllowedClipUrl(String url) {
    if (url.startsWith('/')) return !url.startsWith('//');
    final uri = Uri.tryParse(url);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty;
  }
}

/// `GET /api/v1/releases/current` body: the pointer to the current release.
class ReleasePointer {
  const ReleasePointer({
    required this.signLanguage,
    required this.releaseId,
    required this.version,
    required this.sha256,
    required this.phraseCount,
    required this.publishedAt,
    required this.manifestUrl,
  });

  final String signLanguage;
  final String releaseId;
  final int version;

  /// Lowercase hex of the manifest bytes.
  final String sha256;
  final int phraseCount;
  final String publishedAt;
  final String manifestUrl;

  static ReleasePointer parse(Object? json) {
    final r = JsonReader.object(json, 'pointer');
    final sha = r.string('sha256', maxChars: 64);
    if (!_sha256.hasMatch(sha)) throw const ManifestFormatException('pointer.sha256 is not a sha256');
    final manifestUrl = r.string('manifestUrl', maxChars: ManifestLimits.urlChars);
    if (!LibraryManifest.isAllowedClipUrl(manifestUrl)) {
      throw const ManifestFormatException('pointer.manifestUrl must be https or root-relative');
    }
    return ReleasePointer(
      signLanguage: r.string('signLanguage', maxChars: 16),
      releaseId: r.string('releaseId', maxChars: 64),
      version: r.integer('version', min: 1, max: 1000000),
      sha256: sha.toLowerCase(),
      phraseCount: r.integer('phraseCount', min: 0, max: ManifestLimits.phrases),
      publishedAt: r.string('publishedAt', maxChars: 40),
      manifestUrl: manifestUrl,
    );
  }
}

/// Typed, bounded access to decoded JSON objects; every failure names its path.
class JsonReader {
  JsonReader._(this._map, this.path);

  factory JsonReader.object(Object? value, String path) {
    if (value is Map<String, Object?>) return JsonReader._(value, path);
    throw ManifestFormatException('$path is not an object');
  }

  final Map<String, Object?> _map;
  final String path;

  Never _fail(String key, String expected) => throw ManifestFormatException('$path.$key: expected $expected');

  JsonReader child(String key) => JsonReader.object(_map[key], '$path.$key');

  String string(String key, {required int maxChars, bool allowEmpty = false}) {
    final value = _map[key];
    if (value is! String) _fail(key, 'a string');
    if (!allowEmpty && value.trim().isEmpty) _fail(key, 'a non-empty string');
    if (value.length > maxChars) _fail(key, 'at most $maxChars characters');
    return value;
  }

  String? optionalString(String key) {
    final value = _map[key];
    if (value == null) return null;
    if (value is! String) _fail(key, 'a string or null');
    return value;
  }

  /// A safe identifier: letters, digits, '-' and '_' only, so it can name a file.
  String id(String key) {
    final value = string(key, maxChars: 64);
    if (!_safeId.hasMatch(value)) _fail(key, 'an id of letters, digits, - or _');
    return value;
  }

  int integer(String key, {required int min, required int max}) {
    final value = _map[key];
    if (value is! int) _fail(key, 'an integer');
    if (value < min || value > max) _fail(key, 'an integer in $min..$max');
    return value;
  }

  double number(String key) {
    final value = _map[key];
    if (value is! num) _fail(key, 'a number');
    return value.toDouble();
  }

  bool boolean(String key) {
    final value = _map[key];
    if (value is! bool) _fail(key, 'true or false');
    return value;
  }

  List<Object?> list(String key, {required int maxItems}) {
    final value = _map[key];
    if (value is! List<Object?>) _fail(key, 'a list');
    if (value.length > maxItems) _fail(key, 'at most $maxItems items');
    return value;
  }

  List<String> strings(String key, {required int maxChars}) {
    final items = list(key, maxItems: ManifestLimits.listItems);
    return List<String>.unmodifiable(<String>[
      for (var i = 0; i < items.length; i += 1)
        if (items[i] case final String s when s.length <= maxChars) s else _fail('$key[$i]', 'a string of at most $maxChars characters'),
    ]);
  }
}
