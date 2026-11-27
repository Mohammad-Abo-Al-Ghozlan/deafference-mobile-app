import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/config.dart';
import '../core/diagnostics.dart';
import 'asset_server.dart';
import 'player_host.dart';
import 'player_protocol.dart';

enum PlayerStatus { idle, starting, ready, restarting, failed }

/// The one request being signed (or shown as text) right now.
@immutable
class PlaybackState {
  const PlaybackState({
    this.requestId,
    this.playing = false,
    this.index = -1,
    this.total = 0,
    this.gloss,
    this.label,
    this.tokens,
    this.unplayable,
  });

  static const PlaybackState idle = PlaybackState();

  final String? requestId;
  final bool playing;

  /// Segment being signed, or -1.
  final int index;
  final int total;
  final String? gloss;
  final String? label;

  /// Words the engine looked up (prototype text) or the clips' glosses (release).
  final List<TokenInfo>? tokens;

  /// Set when the request is shown as text instead of signed.
  final UnplayableEvent? unplayable;
}

/// Camera reader state as last reported by the page.
@immutable
class CameraSnapshot {
  const CameraSnapshot({
    this.state = CameraState.off,
    this.errorCode,
    this.model = ModelStatus.idle,
    this.metrics,
    this.fps,
    this.handsVisible = false,
    this.coach,
  });

  final CameraState state;
  final String? errorCode;
  final ModelStatus model;
  final RecognizerMetrics? metrics;
  final double? fps;
  final bool handsVisible;
  final String? coach;

  bool get active => state != CameraState.off && state != CameraState.error;

  CameraSnapshot withState(CameraState next, String? error) => CameraSnapshot(
        state: next,
        errorCode: error,
        model: model,
        metrics: metrics,
        fps: next == CameraState.off || next == CameraState.error ? null : fps,
        handsVisible: next == CameraState.off || next == CameraState.error ? false : handsVisible,
        coach: next == CameraState.off || next == CameraState.error ? null : coach,
      );

  CameraSnapshot withModel(ModelStatus status, RecognizerMetrics? next) => CameraSnapshot(
        state: state,
        errorCode: errorCode,
        model: status,
        metrics: next ?? metrics,
        fps: fps,
        handsVisible: handsVisible,
        coach: coach,
      );

  CameraSnapshot withTracking(TrackingEvent event) => CameraSnapshot(
        state: state,
        errorCode: errorCode,
        model: model,
        metrics: metrics,
        fps: event.fps,
        handsVisible: event.handsVisible,
        coach: event.coach,
      );
}

/// Owns the embedded player: the loopback server, the web view, the protocol and the watchdog.
///
/// Liveness (review decision E4): the page sends a heartbeat every 2 s; with none for
/// [heartbeatTimeout] while ready, or no `ready` within [startTimeout], the web view is recreated.
/// More than [maxRestarts] restarts within [restartWindow] stop the loop and show a retry button.
/// Commands sent before `ready` are not lost: the view, rate and stage are re-applied and the
/// latest play request is replayed once the page is ready.
class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.host,
    required this.server,
    required this.diagnostics,
    required this.cameraPermission,
    DateTime Function()? clock,
    this.heartbeatTimeout = AppConfig.heartbeatTimeout,
    this.startTimeout = AppConfig.playerStartTimeout,
    Duration watchdogInterval = const Duration(seconds: 1),
  })  : _clock = clock ?? DateTime.now,
        _watchdogInterval = watchdogInterval {
    _lastBeat = _clock();
  }

  static const int maxRestarts = 3;
  static const Duration restartWindow = Duration(minutes: 2);

  final PlayerHost host;
  final PlayerServer server;
  final DiagnosticsLog diagnostics;
  final CameraPermission cameraPermission;
  final Duration heartbeatTimeout;
  final Duration startTimeout;
  final DateTime Function() _clock;
  final Duration _watchdogInterval;

  PlayerStatus _status = PlayerStatus.idle;
  ReadyEvent? _ready;
  StageState _stage = StageState.ok;
  PlaybackState _playback = PlaybackState.idle;
  CameraSnapshot _camera = const CameraSnapshot();
  ConversationEvent _conversation = ConversationEvent.empty;
  int _restarts = 0;
  final List<DateTime> _recentRestarts = <DateTime>[];
  DateTime? _startedAt;
  late DateTime _lastBeat;
  bool _inBackground = false;
  bool _restarting = false;
  bool _disposed = false;
  Timer? _watchdog;
  int _sequence = 0;

  PlayerSurface _surface = PlayerSurface.avatar;
  double _rate = 1;
  StageColors _stageColors = StageColors.light;
  Color _backgroundColor = const Color(0xFFF4F2ED);
  bool _reducedMotion = false;
  PlayerCommand? _pendingPlay;

  PlayerStatus get status => _status;
  bool get isReady => _status == PlayerStatus.ready;
  ReadyEvent? get info => _ready;
  StageState get stage => _stage;
  PlaybackState get playback => _playback;
  CameraSnapshot get camera => _camera;
  ConversationEvent get conversation => _conversation;
  int get restarts => _restarts;
  PlayerSurface get surface => _surface;
  double get rate => _rate;

  /// The avatar cannot be shown (no WebGL, lost context or failed avatar): captions only.
  bool get captionsOnly => _stage != StageState.ok || (_ready != null && !_ready!.avatar);

  /// Prototype library words (gloss + English label) once the page is ready.
  List<WordInfo> get libraryWords => _ready?.words ?? const <WordInfo>[];

  /// The web view, or null before it exists.
  Widget? buildView() => host.buildView();

  Future<void> start() async {
    if (_status != PlayerStatus.idle || _disposed) return;
    _watchdog ??= Timer.periodic(_watchdogInterval, (_) => _tick());
    await _open(PlayerStatus.starting);
  }

  /// Colours for the next page load and the live stage.
  void setAppearance({required StageColors stage, required Color background}) {
    _backgroundColor = background;
    if (_stageColors == stage) return;
    _stageColors = stage;
    if (isReady) _send(PlayerCommand.setStage(stage));
  }

  void setReducedMotion(bool value) {
    if (_reducedMotion == value) return;
    _reducedMotion = value;
    if (isReady) _send(PlayerCommand.setReducedMotion(value));
  }

  /// 1.0 normal, 0.7 slow (the page clamps to 0.5..1.5).
  void setRate(double rate) {
    if (_rate == rate) return;
    _rate = rate;
    if (isReady) _send(PlayerCommand.setRate(rate));
  }

  void showSurface(PlayerSurface surface) {
    if (_surface == surface) return;
    _surface = surface;
    if (isReady) _send(PlayerCommand.showView(surface));
    _changed();
  }

  // ── playback ──────────────────────────────────────────────────────────────────────────────────

  /// Prototype: the engine looks the English words up in the bundled library.
  String playText(String text) => _play((id) => PlayerCommand.playText(id, text));

  String playGlosses(List<String> glosses) => _play((id) => PlayerCommand.playGlosses(id, glosses));

  /// Release: verified clips served from the content folder.
  String playClips(List<ClipRef> clips) => _play((id) => PlayerCommand.playClips(id, clips));

  /// A request decided in Dart to be text only (unsupported format, missing file).
  String showAsText(String code) {
    final id = _nextId();
    if (isReady) _send(PlayerCommand.stop);
    _playback = PlaybackState(requestId: id, unplayable: UnplayableEvent(requestId: id, code: code, reason: '', coverage: null));
    _changed();
    return id;
  }

  void replay() {
    if (isReady) _send(PlayerCommand.replay);
  }

  void stop() {
    _pendingPlay = null;
    if (isReady) _send(PlayerCommand.stop);
  }

  String _nextId() => 'r${++_sequence}';

  String _play(PlayerCommand Function(String id) build) {
    final id = _nextId();
    final command = build(id);
    _playback = PlaybackState(requestId: id);
    if (isReady) {
      _send(command);
    } else {
      _pendingPlay = command;
    }
    _changed();
    return id;
  }

  // ── camera ────────────────────────────────────────────────────────────────────────────────────

  Future<void> startCamera() async {
    if (!isReady || _camera.active) return;
    _camera = _camera.withState(CameraState.starting, null);
    _changed();
    final allowed = await cameraPermission.request();
    if (_disposed) return;
    if (!allowed) {
      _camera = _camera.withState(CameraState.error, 'camera_denied');
      diagnostics.record('camera', 'camera_denied');
      _changed();
      return;
    }
    showSurface(PlayerSurface.camera);
    _send(PlayerCommand.cameraStart);
  }

  void stopCamera() {
    if (_camera.state == CameraState.off) return;
    if (isReady) _send(PlayerCommand.cameraStop);
    _camera = _camera.withState(CameraState.off, null);
    _changed();
  }

  void pauseCamera() => _send(PlayerCommand.cameraPause);

  void resumeCamera() => _send(PlayerCommand.cameraResume);

  void setHandedness(Handedness mode) => _send(PlayerCommand.setHandedness(mode));

  void choose(int resultId, int index) => _send(PlayerCommand.choose(resultId, index));

  void reject(int resultId) => _send(PlayerCommand.reject(resultId));

  void dismiss(int resultId) => _send(PlayerCommand.dismiss(resultId));

  void deleteWord(int wordId) => _send(PlayerCommand.deleteWord(wordId));

  void deleteLastWord() => _send(PlayerCommand.deleteLastWord);

  void clearConversation() => _send(PlayerCommand.clearConversation);

  // ── lifecycle ─────────────────────────────────────────────────────────────────────────────────

  /// App hidden or paused: camera off (review decision E4), watchdog quiet.
  void onAppHidden() {
    _inBackground = true;
    stopCamera();
  }

  /// Back in front: give the page a fresh heartbeat window, and restart if the OS took the socket.
  void onAppVisible() {
    if (!_inBackground) return;
    _inBackground = false;
    _lastBeat = _clock();
    if (_status == PlayerStatus.starting || _status == PlayerStatus.restarting) _startedAt = _clock();
    if (_status != PlayerStatus.idle && !server.isRunning) unawaited(restart('server_lost'));
  }

  /// Manual retry after the restart loop gave up.
  Future<void> retry() async {
    _recentRestarts.clear();
    await restart('manual');
  }

  Future<void> restart(String reason) async {
    if (_restarting || _disposed) return;
    final now = _clock();
    _recentRestarts.removeWhere((at) => now.difference(at) > restartWindow);
    if (_recentRestarts.length >= maxRestarts) {
      _status = PlayerStatus.failed;
      diagnostics.record('player', 'gave_up', reason);
      _changed();
      return;
    }
    _recentRestarts.add(now);
    _restarting = true;
    _restarts += 1;
    diagnostics
      ..record('player', 'restart', reason)
      ..setFact('player.restarts', '$_restarts');
    _ready = null;
    _stage = StageState.ok;
    _camera = const CameraSnapshot();
    _conversation = ConversationEvent.empty;
    _playback = PlaybackState.idle;
    try {
      await host.close();
      if (!server.isRunning) await server.start();
      await _open(PlayerStatus.restarting);
    } finally {
      _restarting = false;
    }
  }

  Future<void> _open(PlayerStatus status) async {
    _status = status;
    _startedAt = _clock();
    _changed();
    try {
      if (!server.isRunning) await server.start();
      await host.open(
        page: server.pageUri,
        background: _backgroundColor,
        allowNavigation: server.owns,
        onMessage: _onMessage,
        onCameraRequest: cameraPermission.request,
        onFailure: (detail) => diagnostics.record('player', 'load_failed', detail),
      );
    } catch (error) {
      // The watchdog retries after startTimeout.
      diagnostics.recordError('player', error);
    }
    _changed();
  }

  void _tick() {
    if (_inBackground || _restarting || _disposed) return;
    final now = _clock();
    if (_status == PlayerStatus.ready && now.difference(_lastBeat) > heartbeatTimeout) {
      unawaited(restart('heartbeat'));
      return;
    }
    final startedAt = _startedAt;
    final starting = _status == PlayerStatus.starting || _status == PlayerStatus.restarting;
    if (starting && startedAt != null && now.difference(startedAt) > startTimeout) {
      unawaited(restart('start_timeout'));
    }
  }

  // ── events ────────────────────────────────────────────────────────────────────────────────────

  /// Visible for tests: one raw bridge message.
  @visibleForTesting
  void handleMessage(String raw) => _onMessage(raw);

  void _onMessage(String raw) {
    if (_disposed) return;
    final event = PlayerEvent.decode(raw);
    if (event == null) {
      diagnostics.record('player', 'bad_event');
      return;
    }
    switch (event) {
      case LoadedEvent():
        _send(PlayerCommand.init(stage: _stageColors, reducedMotion: _reducedMotion));
      case ReadyEvent():
        _onReady(event);
      case HeartbeatEvent():
        _lastBeat = _clock();
      case StageEvent(:final state):
        _stage = state;
        if (state != StageState.ok) diagnostics.record('player', 'stage_${state.name}');
        _changed();
      case TokensEvent(:final requestId, :final tokens):
        if (requestId != _playback.requestId) return;
        _playback = PlaybackState(
          requestId: requestId,
          playing: _playback.playing,
          index: _playback.index,
          total: _playback.total,
          gloss: _playback.gloss,
          label: _playback.label,
          tokens: tokens,
          unplayable: _playback.unplayable,
        );
        _changed();
      case PlaybackEvent():
        _onPlayback(event);
      case UnplayableEvent(:final requestId):
        if (requestId != _playback.requestId) return;
        diagnostics.record('player', 'unplayable_${event.code}', event.reason);
        _playback = PlaybackState(requestId: requestId, tokens: _playback.tokens, unplayable: event);
        _changed();
      case CameraEvent(:final state, :final errorCode):
        if (state == CameraState.error) diagnostics.record('camera', errorCode ?? 'error');
        _camera = _camera.withState(state, errorCode);
        _changed();
      case ModelEvent(:final status, :final metrics):
        if (status == ModelStatus.error || status == ModelStatus.missing) diagnostics.record('camera', 'model_${status.name}');
        _camera = _camera.withModel(status, metrics);
        _changed();
      case TrackingEvent(:final fps):
        diagnostics.setFact('camera.fps', fps.toStringAsFixed(1));
        _camera = _camera.withTracking(event);
        _changed();
      case ConversationEvent():
        _conversation = event;
        _changed();
      case ErrorEvent(:final code, :final message):
        // command_failed messages start with the command type; keep only that part, so nothing
        // derived from user input can reach the log.
        final detail = code == 'command_failed' ? message.split(':').first : message;
        diagnostics.record('page', code, detail);
      case UnknownEvent(:final type):
        diagnostics.record('player', 'unknown_event', type);
    }
  }

  void _onReady(ReadyEvent event) {
    if (event.protocol != kPlayerProtocol) {
      diagnostics.record('player', 'protocol_mismatch', 'page ${event.protocol}, app $kPlayerProtocol');
      _status = PlayerStatus.failed;
      _changed();
      return;
    }
    _ready = event;
    _status = PlayerStatus.ready;
    _lastBeat = _clock();
    if (!event.avatar) _stage = StageState.unavailable;
    diagnostics
      ..setFact('player.engine', event.engineVersion)
      ..setFact('player.three', 'r${event.threeRevision}')
      ..setFact('player.protocol', '${event.protocol}')
      ..setFact('player.avatar', event.avatar ? 'ok' : 'unavailable')
      ..setFact('library.prototype', '${event.words.length} words, ${event.approved} approved')
      ..setFact('camera.recognizer', event.recognizerInstalled ? 'installed' : 'missing');
    _send(PlayerCommand.setStage(_stageColors));
    _send(PlayerCommand.setReducedMotion(_reducedMotion));
    if (_rate != 1) _send(PlayerCommand.setRate(_rate));
    _send(PlayerCommand.showView(_surface));
    final pending = _pendingPlay;
    _pendingPlay = null;
    if (pending != null) _send(pending);
    _changed();
  }

  void _onPlayback(PlaybackEvent event) {
    final id = event.requestId;
    if (id != null && id != _playback.requestId) return;
    _playback = PlaybackState(
      requestId: _playback.requestId,
      playing: event.playing,
      index: event.index,
      total: event.total,
      gloss: event.gloss,
      label: event.label,
      tokens: _playback.tokens,
      unplayable: _playback.unplayable,
    );
    _changed();
  }

  void _send(PlayerCommand command) {
    if (!host.isOpen) return;
    unawaited(
      host.send(command.toJavaScript()).catchError((Object error) {
        diagnostics.record('player', 'send_failed', command.type);
      }),
    );
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _watchdog?.cancel();
    unawaited(host.close());
    unawaited(server.stop());
    super.dispose();
  }
}
