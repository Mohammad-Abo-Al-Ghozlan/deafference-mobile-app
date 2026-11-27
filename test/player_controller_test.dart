import 'package:deafference_mobile/core/diagnostics.dart';
import 'package:deafference_mobile/player/player_controller.dart';
import 'package:deafference_mobile/player/player_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  late FakePlayerHost host;
  late FakePlayerServer server;
  late FakeCameraPermission permission;
  late DiagnosticsLog diagnostics;
  late PlayerController player;

  PlayerController build({Duration heartbeat = const Duration(milliseconds: 150), Duration start = const Duration(milliseconds: 400)}) {
    return PlayerController(
      host: host,
      server: server,
      diagnostics: diagnostics,
      cameraPermission: permission,
      heartbeatTimeout: heartbeat,
      startTimeout: start,
      watchdogInterval: const Duration(milliseconds: 20),
    );
  }

  Future<void> boot() async {
    await player.start();
    host.emit(<String, Object?>{'type': 'loaded', 'protocol': 1});
    host.emit(readyEvent());
  }

  setUp(() {
    host = FakePlayerHost();
    server = FakePlayerServer();
    permission = FakeCameraPermission();
    diagnostics = DiagnosticsLog();
    player = build();
  });

  tearDown(() => player.dispose());

  test('start opens the loopback page, loaded triggers init, ready applies state', () async {
    await player.start();
    expect(server.starts, 1);
    expect(host.lastPage, server.pageUri);
    expect(player.status, PlayerStatus.starting);
    host.emit(<String, Object?>{'type': 'loaded', 'protocol': 1});
    expect(host.commandTypes, <String>['init']);
    host.emit(readyEvent());
    expect(player.status, PlayerStatus.ready);
    expect(player.libraryWords.map((w) => w.gloss), contains('hello'));
    expect(host.commandTypes, containsAll(<String>['setStage', 'setReducedMotion', 'showView']));
    expect(diagnostics.facts['player.engine'], 'test-engine');
  });

  test('a play request made before ready is sent once the page is ready', () async {
    await player.start();
    final id = player.playText('hello water');
    expect(host.commandTypes, isNot(contains('playText')));
    host.emit(readyEvent());
    final play = host.commands.singleWhere((c) => c['type'] == 'playText');
    expect(play['requestId'], id);
    expect(play['text'], 'hello water');
  });

  test('tokens, playback and unplayable apply only to the current request', () async {
    await boot();
    final first = player.playText('hello');
    final second = player.playText('water');
    host.emit(<String, Object?>{'type': 'tokens', 'requestId': first, 'tokens': <Object?>[]});
    expect(player.playback.tokens, isNull);
    host.emit(<String, Object?>{
      'type': 'tokens',
      'requestId': second,
      'tokens': <Object?>[
        <String, Object?>{'text': 'water', 'gloss': 'water', 'label': 'water'},
      ],
    });
    expect(player.playback.tokens!.single.gloss, 'water');
    host.emit(<String, Object?>{'type': 'playback', 'requestId': second, 'state': 'playing', 'index': 0, 'total': 1, 'gloss': 'water', 'label': 'water'});
    expect(player.playback.playing, isTrue);
    expect(player.playback.label, 'water');
    host.emit(<String, Object?>{'type': 'playback', 'requestId': first, 'state': 'idle', 'index': -1, 'total': 0});
    expect(player.playback.playing, isTrue, reason: 'stale request ignored');
    final third = player.playClips(const <ClipRef>[]);
    host.emit(<String, Object?>{'type': 'unplayable', 'requestId': third, 'code': 'no_clips', 'reason': 'none', 'coverage': null});
    expect(player.playback.unplayable!.code, 'no_clips');
  });

  test('showAsText marks a request as text only without the page', () async {
    await boot();
    final id = player.showAsText('clip_format');
    expect(player.playback.requestId, id);
    expect(player.playback.unplayable!.code, 'clip_format');
  });

  test('no heartbeat for the timeout restarts the web view', () async {
    await boot();
    expect(host.opens, 1);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(host.opens, greaterThanOrEqualTo(2));
    expect(player.restarts, greaterThanOrEqualTo(1));
    expect(diagnostics.entries.any((e) => e.code == 'restart' && e.detail == 'heartbeat'), isTrue);
  });

  test('heartbeats keep the page alive', () async {
    await boot();
    for (var i = 0; i < 10; i += 1) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      host.emit(<String, Object?>{'type': 'heartbeat', 't': i * 40});
    }
    expect(host.opens, 1);
    expect(player.restarts, 0);
  });

  test('restarts stop after three in the window and a manual retry starts again', () async {
    player.dispose();
    player = build(start: const Duration(milliseconds: 60));
    await player.start();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(player.status, PlayerStatus.failed);
    expect(player.restarts, PlayerController.maxRestarts);
    expect(diagnostics.entries.any((e) => e.code == 'gave_up'), isTrue);
    await player.retry();
    expect(player.restarts, PlayerController.maxRestarts + 1);
    expect(player.status, PlayerStatus.restarting);
  });

  test('a page speaking another protocol version is refused', () async {
    await player.start();
    host.emit(readyEvent(protocol: 2));
    expect(player.status, PlayerStatus.failed);
    expect(diagnostics.entries.first.code, 'protocol_mismatch');
  });

  test('camera: denied permission never starts the camera', () async {
    await boot();
    permission.allow = false;
    host.clearSent();
    await player.startCamera();
    expect(player.camera.state, CameraState.error);
    expect(player.camera.errorCode, 'camera_denied');
    expect(host.commandTypes, isNot(contains('camera.start')));
  });

  test('camera: start shows the camera surface, hiding the app stops it', () async {
    await boot();
    host.clearSent();
    await player.startCamera();
    expect(host.commandTypes, containsAllInOrder(<String>['showView', 'camera.start']));
    host.emit(<String, Object?>{'type': 'camera', 'state': 'ready', 'errorCode': null});
    expect(player.camera.active, isTrue);
    player.onAppHidden();
    expect(host.commandTypes.last, 'camera.stop');
    expect(player.camera.state, CameraState.off);
  });

  test('page errors are logged without command payloads', () async {
    await boot();
    host.emit(<String, Object?>{'type': 'error', 'code': 'command_failed', 'message': 'playText: something about the words'});
    final entry = diagnostics.entries.first;
    expect(entry.code, 'command_failed');
    expect(entry.detail, 'playText');
  });

  test('captions only when the stage reports WebGL unavailable', () async {
    await boot();
    expect(player.captionsOnly, isFalse);
    host.emit(<String, Object?>{'type': 'stage', 'state': 'unavailable'});
    expect(player.captionsOnly, isTrue);
  });
}
