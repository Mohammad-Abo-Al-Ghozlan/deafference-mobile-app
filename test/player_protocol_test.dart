import 'dart:convert';

import 'package:deafference_mobile/player/player_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  group('commands', () {
    test('encode the exact JSON the page parses', () {
      expect(jsonDecode(PlayerCommand.playText('r1', 'hello').encode()), <String, Object?>{'type': 'playText', 'requestId': 'r1', 'text': 'hello'});
      expect(jsonDecode(PlayerCommand.showView(PlayerSurface.camera).encode()), <String, Object?>{'type': 'showView', 'view': 'camera'});
      expect(jsonDecode(PlayerCommand.setHandedness(Handedness.left).encode()), <String, Object?>{'type': 'camera.setHandedness', 'mode': 'left'});
      expect(jsonDecode(PlayerCommand.cameraStart.encode()), <String, Object?>{'type': 'camera.start'});
      final clips = jsonDecode(PlayerCommand.playClips('r2', const <ClipRef>[
        ClipRef(url: 'http://127.0.0.1:1/t/content/a.glb', format: 'glb', rig: 'rig', gloss: 'A', fps: 30),
      ]).encode()) as Map<String, Object?>;
      expect(clips['type'], 'playClips');
      expect((clips['clips']! as List<Object?>).single, <String, Object?>{
        'url': 'http://127.0.0.1:1/t/content/a.glb',
        'format': 'glb',
        'rig': 'rig',
        'gloss': 'A',
        'fps': 30,
      });
    });

    test('user text travels as a string literal, never as code', () {
      const hostile = '"); alert(1); ("\\ </script>  ';
      final js = PlayerCommand.playText('r1', hostile).toJavaScript();
      expect(js, startsWith('window.dfx && window.dfx.receive("'));
      expect(decodeCommand(js)['text'], hostile);
    });
  });

  group('events', () {
    test('ready carries engine, library and recognizer facts', () {
      final event = PlayerEvent.decode(jsonEncode(readyEvent(words: <String>['hello', 'water'])));
      expect(event, isA<ReadyEvent>());
      final ready = event! as ReadyEvent;
      expect(ready.protocol, kPlayerProtocol);
      expect(ready.engineVersion, 'test-engine');
      expect(ready.words.map((w) => w.gloss), <String>['hello', 'water']);
      expect(ready.reviewed, isFalse);
      expect(ready.recognizerInstalled, isTrue);
    });

    test('playback, tokens and unplayable keep their request ids and codes', () {
      final playback = PlayerEvent.decode(jsonEncode(<String, Object?>{
        'type': 'playback',
        'requestId': 'r3',
        'state': 'playing',
        'index': 1,
        'total': 3,
        'gloss': 'water',
        'label': 'water',
      }))! as PlaybackEvent;
      expect(playback.playing, isTrue);
      expect(playback.index, 1);
      final tokens = PlayerEvent.decode(jsonEncode(<String, Object?>{
        'type': 'tokens',
        'requestId': 'r3',
        'tokens': <Object?>[
          <String, Object?>{'text': 'hello', 'gloss': 'hello', 'label': 'hello'},
          <String, Object?>{'text': 'zebra', 'gloss': null, 'label': null},
        ],
      }))! as TokensEvent;
      expect(tokens.tokens.map((t) => t.signed), <bool>[true, false]);
      final unplayable = PlayerEvent.decode(jsonEncode(<String, Object?>{
        'type': 'unplayable',
        'requestId': 'r4',
        'code': 'coverage',
        'reason': 'made for a different avatar',
        'coverage': 0.787,
      }))! as UnplayableEvent;
      expect(unplayable.code, 'coverage');
      expect(unplayable.coverage, closeTo(0.787, 1e-9));
    });

    test('conversation results and sentence decode', () {
      final event = PlayerEvent.decode(jsonEncode(<String, Object?>{
        'type': 'conversation',
        'results': <Object?>[
          <String, Object?>{
            'id': 3,
            'verdict': 'choose',
            'status': 'open',
            'chosen': null,
            'rejected': <Object?>[1],
            'truncated': false,
            'reason': null,
            'candidates': <Object?>[
              <String, Object?>{'gloss': 'water', 'label': 'water', 'p': 0.41},
              <String, Object?>{'gloss': 'drink', 'label': 'drink', 'p': 0.3},
            ],
          },
        ],
        'sentence': <Object?>[
          <String, Object?>{'id': 2, 'gloss': 'hello', 'label': 'hello', 'resultId': 1},
        ],
      }))! as ConversationEvent;
      final result = event.results.single;
      expect(result.verdict, ResultVerdict.choose);
      expect(result.status, ResultStatus.open);
      expect(result.chosen, isNull);
      expect(result.rejected, <int>[1]);
      expect(result.candidates.first.p, closeTo(0.41, 1e-9));
      expect(event.sentence.single.label, 'hello');
    });

    test('camera, model and tracking decode, unknown values fall back safely', () {
      final camera = PlayerEvent.decode('{"type":"camera","state":"error","errorCode":"too_slow"}')! as CameraEvent;
      expect(camera.state, CameraState.error);
      expect(camera.errorCode, 'too_slow');
      final odd = PlayerEvent.decode('{"type":"camera","state":"exploded"}')! as CameraEvent;
      expect(odd.state, CameraState.error);
      final model = PlayerEvent.decode('{"type":"model","status":"ready","metrics":{"labels":250,"testTop1":0.7,"testTop5":0.9,"sureAt":0.8}}')! as ModelEvent;
      expect(model.metrics!.labels, 250);
      final tracking = PlayerEvent.decode('{"type":"tracking","fps":12.5,"handsVisible":true,"coach":"too-far"}')! as TrackingEvent;
      expect(tracking.coach, 'too-far');
    });

    test('garbage and unknown types never throw', () {
      expect(PlayerEvent.decode('not json'), isNull);
      expect(PlayerEvent.decode('[1,2]'), isNull);
      expect(PlayerEvent.decode('{"no":"type"}'), isNull);
      expect(PlayerEvent.decode('{"type":"future-event"}'), isA<UnknownEvent>());
      final ready = PlayerEvent.decode('{"type":"ready","protocol":"x","library":{"words":[1,{"gloss":2}]}}')! as ReadyEvent;
      expect(ready.protocol, 0);
      expect(ready.words, isEmpty);
    });
  });
}
