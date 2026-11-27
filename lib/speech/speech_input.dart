import '../domain/matching/matcher.dart';

/// Why the microphone cannot be used right now.
enum SpeechIssue {
  /// Microphone or speech-recognition permission is off.
  permission,

  /// No on-device recognizer for this language: the mic stays off rather than sending audio to a
  /// cloud service (design doc: Security, privacy).
  offlineUnavailable,

  /// Nothing was heard.
  noSpeech,

  /// Anything else; typing still works.
  failed,
}

typedef SpeechTextCallback = void Function(String text, bool isFinal);

/// On-device speech recognition behind an interface, so the counter is testable without a mic.
abstract interface class SpeechInput {
  bool get isListening;

  /// Starts a session. Returns the issue that prevents it, or null when listening started.
  /// Partial and final text go to [onText]; a failure during the session to [onIssue];
  /// [onDone] runs once when the session ends for any reason.
  Future<SpeechIssue?> listen({
    required MatchLanguage language,
    required SpeechTextCallback onText,
    required void Function(SpeechIssue issue) onIssue,
    required void Function() onDone,
  });

  /// Ends the session and delivers the final text.
  Future<void> stop();

  /// Ends the session and drops any text.
  Future<void> cancel();

  /// Forgets cached failures (a permission granted in Settings, an offline pack installed), so the
  /// next [listen] checks again. Called when the app comes back to the foreground.
  void reset();
}

/// Text-to-speech for the visitor's sentence.
abstract interface class SpeechOutput {
  /// Speaks [text] with an on-device voice for [languageTag] (e.g. en-US). False when no voice
  /// is available.
  Future<bool> speak(String text, {required String languageTag});

  Future<void> stop();
}
