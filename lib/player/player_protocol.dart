import 'dart:convert';

/// Dart side of player protocol v1 (player/src/protocol.ts). Change both files together and bump
/// [kPlayerProtocol] on any breaking change. Commands go in through `window.dfx.receive(json)`;
/// events come back through the `DfxBridge` JavaScript channel.
const int kPlayerProtocol = 1;

/// Name of the JavaScript channel the page posts events to.
const String kBridgeChannel = 'DfxBridge';

/// Background and glows of the 3D stage, as CSS colours.
class StageColors {
  const StageColors({required this.base, required this.glowA, required this.glowB});

  static const StageColors light = StageColors(
    base: '#F4F2ED',
    glowA: 'rgba(232, 163, 61, 0.22)',
    glowB: 'rgba(14, 17, 22, 0.06)',
  );

  static const StageColors dark = StageColors(
    base: '#181C23',
    glowA: 'rgba(232, 163, 61, 0.16)',
    glowB: 'rgba(0, 0, 0, 0.28)',
  );

  final String base;
  final String glowA;
  final String glowB;

  Map<String, Object?> toJson() => <String, Object?>{'base': base, 'glowA': glowA, 'glowB': glowB};

  @override
  bool operator ==(Object other) => other is StageColors && other.base == base && other.glowA == glowA && other.glowB == glowB;

  @override
  int get hashCode => Object.hash(base, glowA, glowB);
}

/// One release clip for `playClips`: a loopback URL plus what the player needs to read it.
class ClipRef {
  const ClipRef({required this.url, required this.format, required this.rig, required this.gloss, required this.fps});

  final String url;
  final String format;
  final String rig;
  final String gloss;
  final int fps;

  Map<String, Object?> toJson() => <String, Object?>{'url': url, 'format': format, 'rig': rig, 'gloss': gloss, 'fps': fps};
}

enum PlayerSurface { avatar, camera }

enum Handedness { auto, right, left }

/// A command for the page. [encode] is the exact JSON `window.dfx.receive` gets.
class PlayerCommand {
  const PlayerCommand._(this.type, [this.fields = const <String, Object?>{}]);

  factory PlayerCommand.init({required StageColors stage, required bool reducedMotion}) =>
      PlayerCommand._('init', <String, Object?>{'stage': stage.toJson(), 'reducedMotion': reducedMotion});

  factory PlayerCommand.setStage(StageColors stage) => PlayerCommand._('setStage', <String, Object?>{'stage': stage.toJson()});

  factory PlayerCommand.setReducedMotion(bool value) => PlayerCommand._('setReducedMotion', <String, Object?>{'value': value});

  factory PlayerCommand.playText(String requestId, String text) =>
      PlayerCommand._('playText', <String, Object?>{'requestId': requestId, 'text': text});

  factory PlayerCommand.playGlosses(String requestId, List<String> glosses) =>
      PlayerCommand._('playGlosses', <String, Object?>{'requestId': requestId, 'glosses': glosses});

  factory PlayerCommand.playClips(String requestId, List<ClipRef> clips) => PlayerCommand._(
        'playClips',
        <String, Object?>{'requestId': requestId, 'clips': <Object?>[for (final clip in clips) clip.toJson()]},
      );

  factory PlayerCommand.setRate(double rate) => PlayerCommand._('setRate', <String, Object?>{'rate': rate});

  factory PlayerCommand.showView(PlayerSurface surface) => PlayerCommand._('showView', <String, Object?>{'view': surface.name});

  factory PlayerCommand.setHandedness(Handedness mode) =>
      PlayerCommand._('camera.setHandedness', <String, Object?>{'mode': mode.name});

  factory PlayerCommand.choose(int resultId, int index) =>
      PlayerCommand._('conversation.choose', <String, Object?>{'resultId': resultId, 'index': index});

  factory PlayerCommand.reject(int resultId) => PlayerCommand._('conversation.reject', <String, Object?>{'resultId': resultId});

  factory PlayerCommand.dismiss(int resultId) => PlayerCommand._('conversation.dismiss', <String, Object?>{'resultId': resultId});

  factory PlayerCommand.deleteWord(int wordId) => PlayerCommand._('conversation.deleteWord', <String, Object?>{'wordId': wordId});

  static const PlayerCommand replay = PlayerCommand._('replay');
  static const PlayerCommand stop = PlayerCommand._('stop');
  static const PlayerCommand cameraStart = PlayerCommand._('camera.start');
  static const PlayerCommand cameraStop = PlayerCommand._('camera.stop');
  static const PlayerCommand cameraPause = PlayerCommand._('camera.pause');
  static const PlayerCommand cameraResume = PlayerCommand._('camera.resume');
  static const PlayerCommand deleteLastWord = PlayerCommand._('conversation.deleteLastWord');
  static const PlayerCommand clearConversation = PlayerCommand._('conversation.clear');

  final String type;
  final Map<String, Object?> fields;

  String encode() => jsonEncode(<String, Object?>{'type': type, ...fields});

  /// The JavaScript that delivers this command: the JSON travels as a string literal, never as
  /// code, so text in it cannot run in the page.
  String toJavaScript() => 'window.dfx && window.dfx.receive(${jsonEncode(encode())});';
}

// ── events ─────────────────────────────────────────────────────────────────────────────────────

enum StageState { ok, lost, unavailable }

enum CameraState { off, starting, ready, signing, reading, paused, error }

enum ModelStatus { idle, loading, ready, missing, error }

class WordInfo {
  const WordInfo({required this.gloss, required this.label});

  final String gloss;
  final String label;
}

class TokenInfo {
  const TokenInfo({required this.text, required this.gloss, required this.label});

  final String text;

  /// Null when the word is not in the library.
  final String? gloss;
  final String? label;

  bool get signed => gloss != null;
}

class RecognizerMetrics {
  const RecognizerMetrics({required this.labels, this.testTop1, this.testTop5, this.sureAt});

  final int labels;
  final double? testTop1;
  final double? testTop5;
  final double? sureAt;
}

class CandidateInfo {
  const CandidateInfo({required this.gloss, required this.label, required this.p});

  final String gloss;
  final String label;
  final double p;
}

enum ResultVerdict { sure, choose, retry, miss }

enum ResultStatus { added, open, closed }

class ResultInfo {
  const ResultInfo({
    required this.id,
    required this.verdict,
    required this.status,
    required this.chosen,
    required this.rejected,
    required this.truncated,
    required this.reason,
    required this.candidates,
  });

  final int id;
  final ResultVerdict verdict;
  final ResultStatus status;
  final int? chosen;
  final List<int> rejected;
  final bool truncated;
  final String? reason;
  final List<CandidateInfo> candidates;
}

class SentenceWord {
  const SentenceWord({required this.id, required this.gloss, required this.label, required this.resultId});

  final int id;
  final String gloss;
  final String label;
  final int? resultId;
}

sealed class PlayerEvent {
  const PlayerEvent();

  /// Decodes one bridge message. Returns null for anything that is not a protocol event.
  static PlayerEvent? decode(String raw) {
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, Object?>) return null;
    final e = _Fields(json);
    switch (e.string('type')) {
      case 'loaded':
        return LoadedEvent(protocol: e.integer('protocol'));
      case 'ready':
        final library = e.object('library');
        final engine = e.object('engine');
        return ReadyEvent(
          protocol: e.integer('protocol'),
          engineVersion: engine.string('version') ?? 'unknown',
          threeRevision: engine.string('three') ?? 'unknown',
          avatar: e.boolean('avatar'),
          language: library.string('language') ?? 'asl',
          fps: library.integer('fps'),
          reviewed: library.boolean('reviewed'),
          approved: library.integer('approved'),
          words: <WordInfo>[
            for (final word in library.objects('words'))
              if (word.string('gloss') case final String gloss) WordInfo(gloss: gloss, label: word.string('label') ?? gloss),
          ],
          recognizerInstalled: e.object('recognizer').boolean('installed'),
        );
      case 'heartbeat':
        return HeartbeatEvent(t: e.number('t') ?? 0);
      case 'stage':
        return StageEvent(_enumByName(StageState.values, e.string('state')) ?? StageState.ok);
      case 'tokens':
        return TokensEvent(
          requestId: e.string('requestId') ?? '',
          tokens: <TokenInfo>[
            for (final token in e.objects('tokens'))
              TokenInfo(text: token.string('text') ?? '', gloss: token.string('gloss'), label: token.string('label')),
          ],
        );
      case 'playback':
        return PlaybackEvent(
          requestId: e.string('requestId'),
          playing: e.string('state') == 'playing',
          index: e.integer('index'),
          total: e.integer('total'),
          gloss: e.string('gloss'),
          label: e.string('label'),
        );
      case 'unplayable':
        return UnplayableEvent(
          requestId: e.string('requestId') ?? '',
          code: e.string('code') ?? 'clip_failed',
          reason: e.string('reason') ?? '',
          coverage: e.number('coverage'),
        );
      case 'camera':
        return CameraEvent(state: _enumByName(CameraState.values, e.string('state')) ?? CameraState.error, errorCode: e.string('errorCode'));
      case 'model':
        final metrics = e.optionalObject('metrics');
        return ModelEvent(
          status: _enumByName(ModelStatus.values, e.string('status')) ?? ModelStatus.error,
          metrics: metrics == null
              ? null
              : RecognizerMetrics(
                  labels: metrics.integer('labels'),
                  testTop1: metrics.number('testTop1'),
                  testTop5: metrics.number('testTop5'),
                  sureAt: metrics.number('sureAt'),
                ),
        );
      case 'tracking':
        return TrackingEvent(fps: e.number('fps') ?? 0, handsVisible: e.boolean('handsVisible'), coach: e.string('coach'));
      case 'conversation':
        return ConversationEvent(
          results: <ResultInfo>[for (final r in e.objects('results')) _result(r)],
          sentence: <SentenceWord>[
            for (final w in e.objects('sentence'))
              SentenceWord(id: w.integer('id'), gloss: w.string('gloss') ?? '', label: w.string('label') ?? '', resultId: w.optionalInteger('resultId')),
          ],
        );
      case 'error':
        return ErrorEvent(code: e.string('code') ?? 'unknown', message: e.string('message') ?? '');
      case final String type:
        return UnknownEvent(type);
      case null:
        return null;
    }
  }

  static ResultInfo _result(_Fields r) => ResultInfo(
        id: r.integer('id'),
        verdict: _enumByName(ResultVerdict.values, r.string('verdict')) ?? ResultVerdict.miss,
        status: _enumByName(ResultStatus.values, r.string('status')) ?? ResultStatus.closed,
        chosen: r.optionalInteger('chosen'),
        rejected: r.integers('rejected'),
        truncated: r.boolean('truncated'),
        reason: r.string('reason'),
        candidates: <CandidateInfo>[
          for (final c in r.objects('candidates'))
            CandidateInfo(gloss: c.string('gloss') ?? '', label: c.string('label') ?? '', p: c.number('p') ?? 0),
        ],
      );
}

final class LoadedEvent extends PlayerEvent {
  const LoadedEvent({required this.protocol});

  final int protocol;
}

final class ReadyEvent extends PlayerEvent {
  const ReadyEvent({
    required this.protocol,
    required this.engineVersion,
    required this.threeRevision,
    required this.avatar,
    required this.language,
    required this.fps,
    required this.reviewed,
    required this.approved,
    required this.words,
    required this.recognizerInstalled,
  });

  final int protocol;
  final String engineVersion;
  final String threeRevision;

  /// False when WebGL or the avatar failed: captions only.
  final bool avatar;
  final String language;
  final int fps;

  /// True only when every library word is approved by Deaf reviewers.
  final bool reviewed;
  final int approved;
  final List<WordInfo> words;
  final bool recognizerInstalled;
}

final class HeartbeatEvent extends PlayerEvent {
  const HeartbeatEvent({required this.t});

  final double t;
}

final class StageEvent extends PlayerEvent {
  const StageEvent(this.state);

  final StageState state;
}

final class TokensEvent extends PlayerEvent {
  const TokensEvent({required this.requestId, required this.tokens});

  final String requestId;
  final List<TokenInfo> tokens;
}

final class PlaybackEvent extends PlayerEvent {
  const PlaybackEvent({
    required this.requestId,
    required this.playing,
    required this.index,
    required this.total,
    required this.gloss,
    required this.label,
  });

  final String? requestId;
  final bool playing;
  final int index;
  final int total;
  final String? gloss;
  final String? label;
}

final class UnplayableEvent extends PlayerEvent {
  const UnplayableEvent({required this.requestId, required this.code, required this.reason, required this.coverage});

  final String requestId;

  /// Stable code to localise (no_clips, coverage, clip_format, clip_http, ...).
  final String code;

  /// English detail, for diagnostics only.
  final String reason;
  final double? coverage;
}

final class CameraEvent extends PlayerEvent {
  const CameraEvent({required this.state, required this.errorCode});

  final CameraState state;
  final String? errorCode;
}

final class ModelEvent extends PlayerEvent {
  const ModelEvent({required this.status, required this.metrics});

  final ModelStatus status;
  final RecognizerMetrics? metrics;
}

final class TrackingEvent extends PlayerEvent {
  const TrackingEvent({required this.fps, required this.handsVisible, required this.coach});

  final double fps;
  final bool handsVisible;

  /// dark | no-person | shoulders | too-close | too-far | off-center, or null.
  final String? coach;
}

final class ConversationEvent extends PlayerEvent {
  const ConversationEvent({required this.results, required this.sentence});

  static const ConversationEvent empty = ConversationEvent(results: <ResultInfo>[], sentence: <SentenceWord>[]);

  final List<ResultInfo> results;
  final List<SentenceWord> sentence;
}

final class ErrorEvent extends PlayerEvent {
  const ErrorEvent({required this.code, required this.message});

  final String code;
  final String message;
}

final class UnknownEvent extends PlayerEvent {
  const UnknownEvent(this.type);

  final String type;
}

T? _enumByName<T extends Enum>(List<T> values, String? name) {
  if (name == null) return null;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}

/// Lenient field access: events come from our own page, but a bad value must never crash the app.
class _Fields {
  const _Fields(this._map);

  final Map<String, Object?> _map;

  String? string(String key) {
    final value = _map[key];
    return value is String ? value : null;
  }

  int integer(String key) {
    final value = _map[key];
    return value is num ? value.toInt() : 0;
  }

  int? optionalInteger(String key) {
    final value = _map[key];
    return value is num ? value.toInt() : null;
  }

  double? number(String key) {
    final value = _map[key];
    return value is num ? value.toDouble() : null;
  }

  bool boolean(String key) => _map[key] == true;

  _Fields object(String key) {
    final value = _map[key];
    return _Fields(value is Map<String, Object?> ? value : const <String, Object?>{});
  }

  _Fields? optionalObject(String key) {
    final value = _map[key];
    return value is Map<String, Object?> ? _Fields(value) : null;
  }

  List<_Fields> objects(String key) {
    final value = _map[key];
    if (value is! List<Object?>) return const <_Fields>[];
    return <_Fields>[
      for (final item in value)
        if (item is Map<String, Object?>) _Fields(item),
    ];
  }

  List<int> integers(String key) {
    final value = _map[key];
    if (value is! List<Object?>) return const <int>[];
    return <int>[
      for (final item in value)
        if (item is num) item.toInt(),
    ];
  }
}
