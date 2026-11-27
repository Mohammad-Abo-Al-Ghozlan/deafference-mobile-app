import 'dart:convert';

import 'package:deafference_mobile/domain/matching/matcher.dart';
import 'package:deafference_mobile/player/asset_server.dart';
import 'package:deafference_mobile/player/player_host.dart';
import 'package:deafference_mobile/speech/speech_input.dart';
import 'package:flutter/widgets.dart';

/// Records what the controller sends and lets a test play the page's part.
class FakePlayerHost implements PlayerHost {
  final List<String> sent = <String>[];
  int opens = 0;
  int closes = 0;
  Uri? lastPage;
  bool _open = false;
  void Function(String message)? _onMessage;
  Future<bool> Function()? cameraRequest;

  @override
  bool get isOpen => _open;

  @override
  int get generation => opens;

  @override
  Future<void> open({
    required Uri page,
    required Color background,
    required bool Function(Uri uri) allowNavigation,
    required void Function(String message) onMessage,
    required Future<bool> Function() onCameraRequest,
    required void Function(String detail) onFailure,
  }) async {
    opens += 1;
    _open = true;
    lastPage = page;
    _onMessage = onMessage;
    cameraRequest = onCameraRequest;
  }

  @override
  Future<void> send(String javaScript) async => sent.add(javaScript);

  @override
  Widget? buildView() => _open ? const ColoredBox(color: Color(0xFFDDDDDD)) : null;

  @override
  Future<void> close() async {
    closes += 1;
    _open = false;
  }

  /// Delivers one event as the page would.
  void emit(Map<String, Object?> event) => _onMessage?.call(jsonEncode(event));

  List<Map<String, Object?>> get commands => sent.map(decodeCommand).toList();

  List<String> get commandTypes => commands.map((c) => c['type']! as String).toList();

  void clearSent() => sent.clear();
}

/// The command JSON inside `window.dfx && window.dfx.receive("<json>");`.
Map<String, Object?> decodeCommand(String javaScript) {
  final start = javaScript.indexOf('receive(') + 'receive('.length;
  final end = javaScript.lastIndexOf(')');
  final literal = jsonDecode(javaScript.substring(start, end)) as String;
  return jsonDecode(literal) as Map<String, Object?>;
}

class FakePlayerServer implements PlayerServer {
  bool running = false;
  int starts = 0;

  @override
  bool get isRunning => running;

  @override
  Uri get pageUri => Uri.parse('http://127.0.0.1:4321/token/player/index.html');

  @override
  Uri contentUri(String relativePath) => Uri.parse('http://127.0.0.1:4321/token/content/$relativePath');

  @override
  bool owns(Uri uri) => uri.host == '127.0.0.1' && uri.port == 4321 && uri.path.startsWith('/token/');

  @override
  Future<void> start() async {
    running = true;
    starts += 1;
  }

  @override
  Future<void> stop() async {
    running = false;
  }
}

class FakeCameraPermission implements CameraPermission {
  FakeCameraPermission({this.allow = true});

  bool allow;
  int requests = 0;

  @override
  Future<bool> request() async {
    requests += 1;
    return allow;
  }
}

class FakeSpeechInput implements SpeechInput {
  SpeechIssue? nextIssue;
  int listens = 0;
  MatchLanguage? lastLanguage;
  bool _listening = false;
  SpeechTextCallback? _onText;
  void Function(SpeechIssue issue)? _onIssue;
  void Function()? _onDone;

  @override
  bool get isListening => _listening;

  @override
  Future<SpeechIssue?> listen({
    required MatchLanguage language,
    required SpeechTextCallback onText,
    required void Function(SpeechIssue issue) onIssue,
    required void Function() onDone,
  }) async {
    listens += 1;
    lastLanguage = language;
    final issue = nextIssue;
    if (issue != null) return issue;
    _listening = true;
    _onText = onText;
    _onIssue = onIssue;
    _onDone = onDone;
    return null;
  }

  void hear(String text, {bool isFinal = true}) {
    _onText?.call(text, isFinal);
    if (isFinal) _finish();
  }

  void fail(SpeechIssue issue) {
    _onIssue?.call(issue);
    _finish();
  }

  void _finish() {
    _listening = false;
    final done = _onDone;
    _onDone = null;
    done?.call();
  }

  @override
  Future<void> stop() async => _finish();

  @override
  Future<void> cancel() async => _finish();

  int resets = 0;

  @override
  void reset() => resets += 1;
}

class FakeSpeechOutput implements SpeechOutput {
  final List<String> spoken = <String>[];
  bool available = true;

  @override
  Future<bool> speak(String text, {required String languageTag}) async {
    if (!available) return false;
    spoken.add(text);
    return true;
  }

  @override
  Future<void> stop() async {}
}

/// A `ready` event like the page sends.
Map<String, Object?> readyEvent({int protocol = 1, bool avatar = true, List<String> words = const <String>['hello', 'water', 'thankyou']}) {
  return <String, Object?>{
    'type': 'ready',
    'protocol': protocol,
    'engine': <String, Object?>{'version': 'test-engine', 'three': '186'},
    'avatar': avatar,
    'library': <String, Object?>{
      'language': 'asl',
      'fps': 30,
      'reviewed': false,
      'approved': 0,
      'words': <Object?>[
        for (final word in words) <String, Object?>{'gloss': word, 'label': word},
      ],
    },
    'recognizer': <String, Object?>{'installed': true},
  };
}
