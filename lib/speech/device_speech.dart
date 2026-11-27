import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../domain/matching/matcher.dart';
import 'speech_input.dart';

class _Session {
  _Session(this.language, this.onText, this.onIssue, this.onDone);

  final MatchLanguage language;
  final SpeechTextCallback onText;
  final void Function(SpeechIssue issue) onIssue;
  final void Function() onDone;
  String lastText = '';
  bool finalDelivered = false;
}

/// [SpeechInput] on the OS recognizer (speech_to_text), always with on-device recognition
/// requested. iOS enforces it (requiresOnDeviceRecognition); Android treats it as a strong
/// preference for the offline model. A language whose recognizer fails with a language or network
/// error is marked offline-unavailable for the session and the mic stays off for it.
class DeviceSpeechInput implements SpeechInput {
  DeviceSpeechInput({SpeechToText? engine}) : _stt = engine ?? SpeechToText();

  static const Duration listenFor = Duration(seconds: 30);
  static const Duration pauseFor = Duration(seconds: 3);
  static const Duration finalGrace = Duration(seconds: 2);

  final SpeechToText _stt;
  bool _available = false;
  List<String>? _localeIds;
  String? _systemLocaleId;
  final Set<MatchLanguage> _offlineUnavailable = <MatchLanguage>{};
  _Session? _session;
  Timer? _graceTimer;

  @override
  bool get isListening => _session != null;

  Future<bool> _initialize() async {
    if (_available) return true;
    try {
      _available = await _stt.initialize(onError: _onError, onStatus: _onStatus);
    } on PlatformException {
      _available = false;
    }
    return _available;
  }

  @override
  Future<SpeechIssue?> listen({
    required MatchLanguage language,
    required SpeechTextCallback onText,
    required void Function(SpeechIssue issue) onIssue,
    required void Function() onDone,
  }) async {
    if (_session != null) await cancel();
    if (!await _initialize()) {
      bool permitted;
      try {
        permitted = await _stt.hasPermission;
      } on PlatformException {
        permitted = false;
      }
      return permitted ? SpeechIssue.failed : SpeechIssue.permission;
    }
    if (_offlineUnavailable.contains(language)) return SpeechIssue.offlineUnavailable;
    final localeId = await _localeFor(language);
    if (localeId == null) return SpeechIssue.offlineUnavailable;
    final session = _Session(language, onText, onIssue, onDone);
    _session = session;
    try {
      await _stt.listen(
        onResult: (result) => _onResult(session, result),
        localeId: localeId,
        listenFor: listenFor,
        pauseFor: pauseFor,
        listenOptions: SpeechListenOptions(
          onDevice: true,
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
        ),
      );
    } on PlatformException {
      _end(session);
      return SpeechIssue.failed;
    }
    return null;
  }

  @override
  Future<void> stop() async {
    final session = _session;
    if (session == null) return;
    try {
      await _stt.stop();
    } on PlatformException {
      // Ending below either way.
    }
    // The final result normally follows within a moment; if it never does, finish with what was
    // heard so the counter does not wait forever.
    _graceTimer?.cancel();
    _graceTimer = Timer(finalGrace, () {
      if (_session != session) return;
      if (!session.finalDelivered && session.lastText.isNotEmpty) {
        session.finalDelivered = true;
        session.onText(session.lastText, true);
      }
      _end(session);
    });
  }

  @override
  void reset() {
    if (_session != null) return;
    _available = false;
    _localeIds = null;
    _offlineUnavailable.clear();
  }

  @override
  Future<void> cancel() async {
    final session = _session;
    _session = null;
    _graceTimer?.cancel();
    try {
      await _stt.cancel();
    } on PlatformException {
      // Nothing to cancel.
    }
    session?.onDone();
  }

  void _onResult(_Session session, SpeechRecognitionResult result) {
    if (_session != session || session.finalDelivered) return;
    session.lastText = result.recognizedWords;
    if (result.finalResult) {
      session.finalDelivered = true;
      session.onText(result.recognizedWords, true);
      _end(session);
    } else {
      session.onText(result.recognizedWords, false);
    }
  }

  void _onError(SpeechRecognitionError error) {
    final session = _session;
    if (session == null) return;
    final issue = _issueFor(error.errorMsg);
    if (issue == SpeechIssue.offlineUnavailable) _offlineUnavailable.add(session.language);
    session.onIssue(issue);
    if (error.permanent) _end(session);
  }

  void _onStatus(String status) {
    final session = _session;
    if (session != null && status == 'done') _end(session);
  }

  void _end(_Session session) {
    if (_session != session) return;
    _session = null;
    _graceTimer?.cancel();
    session.onDone();
  }

  static SpeechIssue _issueFor(String code) {
    switch (code) {
      case 'error_permission':
      case 'error_insufficient_permissions':
        return SpeechIssue.permission;
      case 'error_language_not_supported':
      case 'error_language_unavailable':
      case 'error_network':
      case 'error_network_timeout':
      case 'error_server':
      case 'error_server_disconnected':
        return SpeechIssue.offlineUnavailable;
      case 'error_no_match':
      case 'error_speech_timeout':
        return SpeechIssue.noSpeech;
      default:
        return SpeechIssue.failed;
    }
  }

  static String _norm(String id) => id.replaceAll('-', '_').toLowerCase();

  Future<String?> _localeFor(MatchLanguage language) async {
    var ids = _localeIds;
    if (ids == null) {
      try {
        ids = (await _stt.locales()).map((locale) => locale.localeId).toList(growable: false);
        _systemLocaleId = (await _stt.systemLocale())?.localeId;
      } on PlatformException {
        ids = const <String>[];
      }
      _localeIds = ids;
    }
    final code = language.code;
    final system = _systemLocaleId;
    if (system != null && _norm(system).startsWith('${code}_') && ids.contains(system)) return system;
    final preferred = language == MatchLanguage.ar
        ? const <String>['ar_lb', 'ar_jo', 'ar_sa', 'ar_ae', 'ar_eg', 'ar_kw', 'ar_qa']
        : const <String>['en_us', 'en_gb', 'en_au', 'en_ca', 'en_in'];
    for (final want in preferred) {
      for (final id in ids) {
        if (_norm(id) == want) return id;
      }
    }
    for (final id in ids) {
      final n = _norm(id);
      if (n == code || n.startsWith('${code}_')) return id;
    }
    // Some Android devices list no locales at all; try the common one and let errors decide.
    if (ids.isEmpty) return language == MatchLanguage.ar ? 'ar_SA' : 'en_US';
    return null;
  }
}

/// [SpeechOutput] on the OS text-to-speech engine. On Android it prefers a voice that does not
/// need the network, so the visitor's words are spoken on the device.
class DeviceSpeechOutput implements SpeechOutput {
  DeviceSpeechOutput({FlutterTts? engine}) : _tts = engine ?? FlutterTts();

  final FlutterTts _tts;
  String? _configuredTag;

  @override
  Future<bool> speak(String text, {required String languageTag}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return true;
    try {
      if (_configuredTag != languageTag) {
        final Object? available = await _tts.isLanguageAvailable(languageTag);
        if (available != true) return false;
        await _tts.setLanguage(languageTag);
        if (Platform.isAndroid) await _preferLocalVoice(languageTag);
        await _tts.setSpeechRate(Platform.isIOS ? 0.45 : 0.5);
        _configuredTag = languageTag;
      }
      await _tts.stop();
      final Object? result = await _tts.speak(trimmed);
      return result == 1;
    } on PlatformException {
      return false;
    }
  }

  Future<void> _preferLocalVoice(String languageTag) async {
    final Object? voices = await _tts.getVoices;
    if (voices is! List<Object?>) return;
    final wanted = languageTag.toLowerCase();
    Map<String, String>? pick;
    for (final voice in voices) {
      if (voice is! Map<Object?, Object?>) continue;
      final name = voice['name'];
      final locale = voice['locale'];
      if (name is! String || locale is! String) continue;
      if (locale.toLowerCase().replaceAll('_', '-') != wanted) continue;
      final network = voice['network_required'];
      if (name.contains('network') || network == '1' || network == true) continue;
      pick = <String, String>{'name': name, 'locale': locale};
      if (name.contains('local')) break;
    }
    if (pick != null) await _tts.setVoice(pick);
  }

  @override
  Future<void> stop() async {
    try {
      await _tts.stop();
    } on PlatformException {
      // Nothing playing.
    }
  }
}
