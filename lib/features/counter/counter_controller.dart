import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/config.dart';
import '../../data/library/library_repository.dart';
import '../../data/settings/settings_controller.dart';
import '../../domain/library/manifest.dart';
import '../../domain/matching/matcher.dart';
import '../../player/player_controller.dart';
import '../../player/player_protocol.dart';
import '../../speech/speech_input.dart';

enum MicState { idle, preparing, listening, unavailable }

/// What the counter shows for the last input.
sealed class CounterResult {
  const CounterResult();
}

final class NoResult extends CounterResult {
  const NoResult();
}

/// A reviewed release phrase is being signed (or shown as text when it cannot be).
final class PhraseResult extends CounterResult {
  const PhraseResult({required this.phrase, required this.score, required this.language, required this.requestId});

  final ReleasePhrase phrase;

  /// Matcher confidence, or null when picked from the phrasebook or suggestions.
  final double? score;
  final MatchLanguage language;
  final String requestId;
}

/// Unsure: up to three phrases offered, nothing signed until one is picked (risk R2).
final class SuggestionResult extends CounterResult {
  const SuggestionResult({required this.query, required this.options, required this.language});

  final String query;
  final List<ScoredItem<ReleasePhrase>> options;
  final MatchLanguage language;
}

/// Refused to guess.
final class NoMatchResult extends CounterResult {
  const NoMatchResult({required this.query, required this.bestScore});

  final String query;
  final double? bestScore;
}

/// Prototype mode: English words signed one by one from the unreviewed library (risk R3).
final class PrototypeResult extends CounterResult {
  const PrototypeResult({required this.text, required this.requestId});

  final String text;
  final String requestId;
}

/// Prototype mode got Arabic: the prototype only has English words (review decision E3).
final class PrototypeArabicResult extends CounterResult {
  const PrototypeArabicResult();
}

/// The counter: speech or typing in, a decision out (sign, suggest or refuse), playback through
/// the player. With a release installed, input goes through the phrase matcher in English or
/// Arabic; without one, English words go to the prototype word lookup and Arabic is refused.
class CounterController extends ChangeNotifier {
  CounterController({
    required this.library,
    required this.player,
    required this.speech,
    required this.settings,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    library.addListener(_onLibraryChanged);
  }

  /// Taps closer together than this are treated as one (review decision E4: double-tap guards).
  static const Duration tapGuard = Duration(milliseconds: 400);

  static final RegExp _arabic = RegExp('[؀-ۿݐ-ݿࢠ-ࣿﭐ-﷿ﹰ-﻿]');

  final LibraryRepository library;
  final PlayerController player;
  final SpeechInput speech;
  final SettingsController settings;
  final DateTime Function() _clock;

  CounterResult _result = const NoResult();
  MicState _mic = MicState.idle;
  SpeechIssue? _issue;
  String _partial = '';
  bool _micBusy = false;
  DateTime? _lastAction;
  bool _disposed = false;

  CounterResult get result => _result;
  MicState get micState => _mic;
  SpeechIssue? get micIssue => _issue;

  /// Live words while listening (never stored).
  String get partial => _partial;

  bool get prototypeMode => !library.hasRelease;

  /// The prototype is English-only, so the input language is locked there.
  MatchLanguage get inputLanguage => prototypeMode ? MatchLanguage.en : settings.inputLanguage;

  Future<void> setInputLanguage(MatchLanguage language) async {
    if (prototypeMode || language == settings.inputLanguage) return;
    if (speech.isListening) await speech.cancel();
    _issue = null;
    if (_mic == MicState.unavailable) _mic = MicState.idle;
    await settings.setInputLanguage(language);
    _changed();
  }

  // ── speech ────────────────────────────────────────────────────────────────────────────────────

  Future<void> toggleMic() async {
    if (_micBusy) return;
    if (speech.isListening) {
      await speech.stop();
      return;
    }
    _micBusy = true;
    _issue = null;
    _partial = '';
    _mic = MicState.preparing;
    _changed();
    try {
      final language = inputLanguage;
      player.stop();
      final issue = await speech.listen(
        language: language,
        onText: (text, isFinal) => _onSpeech(text, isFinal, language),
        onIssue: _onSpeechIssue,
        onDone: _onSpeechDone,
      );
      if (issue == null) {
        _mic = MicState.listening;
      } else {
        _issue = issue;
        _mic = _blocks(issue) ? MicState.unavailable : MicState.idle;
      }
    } finally {
      _micBusy = false;
      _changed();
    }
  }

  static bool _blocks(SpeechIssue issue) => issue == SpeechIssue.permission || issue == SpeechIssue.offlineUnavailable;

  void _onSpeech(String text, bool isFinal, MatchLanguage language) {
    if (isFinal) {
      _partial = '';
      _decide(text, language);
    } else {
      _partial = text;
      _changed();
    }
  }

  void _onSpeechIssue(SpeechIssue issue) {
    _issue = issue;
    if (_blocks(issue)) _mic = MicState.unavailable;
    _changed();
  }

  void _onSpeechDone() {
    if (_mic == MicState.listening || _mic == MicState.preparing) {
      final issue = _issue;
      _mic = issue != null && _blocks(issue) ? MicState.unavailable : MicState.idle;
    }
    _partial = '';
    _changed();
  }

  // ── typed input and picks ─────────────────────────────────────────────────────────────────────

  /// Typed text. Ignored when it arrives within [tapGuard] of the previous action.
  void submitText(String text) {
    if (!_guard()) return;
    _issue = null;
    _decide(text, inputLanguage);
  }

  /// A suggestion was picked.
  void choose(ScoredItem<ReleasePhrase> option, MatchLanguage language) {
    if (!_guard()) return;
    _playPhrase(option.item, score: option.score, language: language);
  }

  /// None of the suggestions: refuse rather than guess.
  void rejectSuggestions() {
    final current = _result;
    if (current is! SuggestionResult) return;
    _result = NoMatchResult(query: current.query, bestScore: current.options.isEmpty ? null : current.options.first.score);
    _changed();
  }

  /// A phrase tapped in the phrasebook.
  void playPhrase(ReleasePhrase phrase) {
    if (!_guard()) return;
    _playPhrase(phrase, score: null, language: _displayLanguage());
  }

  /// A prototype word tapped in the phrasebook.
  void playPrototypeWord(WordInfo word) {
    if (!_guard()) return;
    final id = player.playGlosses(<String>[word.gloss]);
    _result = PrototypeResult(text: word.label, requestId: id);
    _changed();
  }

  void clear() {
    player.stop();
    _result = const NoResult();
    _issue = null;
    _changed();
  }

  void onAppHidden() {
    if (speech.isListening) unawaited(speech.cancel());
    _partial = '';
    if (_mic == MicState.listening || _mic == MicState.preparing) _mic = MicState.idle;
    _changed();
  }

  /// Back in front: the person may have granted the microphone or installed an offline language
  /// in Settings, so the mic gets another try.
  void onAppVisible() {
    speech.reset();
    if (_mic == MicState.unavailable) {
      _mic = MicState.idle;
      _issue = null;
      _changed();
    }
  }

  MatchLanguage _displayLanguage() => settings.language == AppLanguage.ar ? MatchLanguage.ar : MatchLanguage.en;

  bool _guard() {
    final now = _clock();
    final last = _lastAction;
    if (last != null && now.difference(last) < tapGuard) return false;
    _lastAction = now;
    return true;
  }

  void _decide(String raw, MatchLanguage language) {
    final text = raw.length > AppConfig.maxInputChars ? raw.substring(0, AppConfig.maxInputChars) : raw;
    if (text.trim().isEmpty) {
      _result = const NoResult();
      _changed();
      return;
    }
    final matcher = library.matcher;
    if (matcher == null) {
      if (_arabic.hasMatch(text)) {
        player.stop();
        _result = const PrototypeArabicResult();
      } else {
        _result = PrototypeResult(text: text.trim(), requestId: player.playText(text));
      }
      _changed();
      return;
    }
    switch (matcher.match(text, language)) {
      case EmptyQuery<ReleasePhrase>():
        _result = const NoResult();
        _changed();
      case Matched<ReleasePhrase>(:final best):
        _playPhrase(best.item, score: best.score, language: language);
      case Suggestions<ReleasePhrase>(:final options):
        player.stop();
        _result = SuggestionResult(query: text.trim(), options: options, language: language);
        _changed();
      case NoMatch<ReleasePhrase>(:final best):
        player.stop();
        _result = NoMatchResult(query: text.trim(), bestScore: best?.score);
        _changed();
    }
  }

  void _playPhrase(ReleasePhrase phrase, {required double? score, required MatchLanguage language}) {
    final release = library.release;
    final String requestId;
    if (release == null || phrase.signs.isEmpty) {
      requestId = player.showAsText('no_clips');
    } else if (!phrase.playable) {
      requestId = player.showAsText('clip_format');
    } else {
      requestId = player.playClips(<ClipRef>[
        for (final sign in phrase.signs)
          ClipRef(
            url: player.server.contentUri(release.clipPath(sign.clip)).toString(),
            format: sign.clip.format.wire,
            rig: sign.clip.rig,
            gloss: sign.gloss,
            fps: sign.clip.fps,
          ),
      ]);
    }
    _result = PhraseResult(phrase: phrase, score: score, language: language, requestId: requestId);
    _changed();
  }

  void _onLibraryChanged() {
    // A new release replaces what is on screen only when nothing is being shown.
    if (_result is NoResult) _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    library.removeListener(_onLibraryChanged);
    super.dispose();
  }
}
