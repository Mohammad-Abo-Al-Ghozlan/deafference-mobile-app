import 'dart:io';

import 'package:deafference_mobile/core/diagnostics.dart';
import 'package:deafference_mobile/data/library/content_store.dart';
import 'package:deafference_mobile/data/library/library_repository.dart';
import 'package:deafference_mobile/data/settings/settings_controller.dart';
import 'package:deafference_mobile/domain/matching/matcher.dart';
import 'package:deafference_mobile/features/counter/counter_controller.dart';
import 'package:deafference_mobile/player/player_controller.dart';
import 'package:deafference_mobile/speech/speech_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';
import 'support/samples.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsController settings;
  late LibraryRepository library;
  late FakePlayerHost host;
  late PlayerController player;
  late FakeSpeechInput speech;
  late CounterController counter;
  late DateTime now;
  final sha = 'f' * 64;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = await SettingsController.load(deviceLanguageCode: 'en');
    final diagnostics = DiagnosticsLog();
    library = LibraryRepository(
      store: ContentStore(Directory.systemTemp),
      api: null,
      settings: settings,
      diagnostics: diagnostics,
      signLanguage: 'ASL',
    );
    host = FakePlayerHost();
    player = PlayerController(
      host: host,
      server: FakePlayerServer(),
      diagnostics: diagnostics,
      cameraPermission: FakeCameraPermission(),
      heartbeatTimeout: const Duration(hours: 1),
    );
    await player.start();
    host.emit(readyEvent());
    speech = FakeSpeechInput();
    now = DateTime.utc(2026, 11, 26, 12);
    counter = CounterController(library: library, player: player, speech: speech, settings: settings, clock: () => now);
  });

  tearDown(() {
    counter.dispose();
    player.dispose();
  });

  /// Moves past the double-tap guard.
  void later() => now = now.add(const Duration(seconds: 1));

  void useRelease() => library.debugActivate(InstalledRelease(sha256: sha, manifest: sampleManifest(), directory: Directory.systemTemp));

  group('prototype mode (no release installed)', () {
    test('English text goes to the engine word lookup', () {
      host.clearSent();
      counter.submitText('hello water');
      expect(counter.result, isA<PrototypeResult>());
      final play = host.commands.singleWhere((c) => c['type'] == 'playText');
      expect(play['text'], 'hello water');
    });

    test('Arabic is refused and the input language is locked to English', () async {
      await settings.setInputLanguage(MatchLanguage.ar);
      expect(counter.inputLanguage, MatchLanguage.en);
      host.clearSent();
      counter.submitText('مرحبا');
      expect(counter.result, isA<PrototypeArabicResult>());
      expect(host.commandTypes, isNot(contains('playText')));
    });

    test('input longer than 500 characters is cut', () {
      host.clearSent();
      counter.submitText('water ' * 200);
      final play = host.commands.singleWhere((c) => c['type'] == 'playText');
      expect((play['text']! as String).length, 500);
    });
  });

  group('release mode', () {
    setUp(useRelease);

    test('a confident match signs the phrase from verified clips', () {
      host.clearSent();
      counter.submitText('where does it ache');
      final result = counter.result as PhraseResult;
      expect(result.phrase.id, 'where-hurt');
      expect(result.score, greaterThanOrEqualTo(0.55));
      final play = host.commands.singleWhere((c) => c['type'] == 'playClips');
      final clip = (play['clips']! as List<Object?>).single! as Map<String, Object?>;
      expect(clip['url'], 'http://127.0.0.1:4321/token/content/releases/$sha/clips/clip-where-hurt-v1.json');
      expect(clip['format'], 'json_quat');
      expect(play['requestId'], result.requestId);
    });

    test('Arabic input matches Arabic phrase text', () async {
      await counter.setInputLanguage(MatchLanguage.ar);
      counter.submitText('شكرا جزيلا');
      final result = counter.result as PhraseResult;
      expect(result.phrase.id, 'thank-you');
      expect(result.language, MatchLanguage.ar);
    });

    test('an unsure input suggests and signs nothing until a pick', () {
      host.clearSent();
      counter.submitText('pain in my leg');
      final result = counter.result as SuggestionResult;
      expect(result.options.first.item.id, 'where-hurt');
      expect(host.commandTypes, isNot(contains('playClips')));
      later();
      counter.choose(result.options.first, result.language);
      expect((counter.result as PhraseResult).phrase.id, 'where-hurt');
      expect(host.commandTypes, contains('playClips'));
    });

    test('"None of these" refuses instead of guessing', () {
      counter.submitText('pain in my leg');
      counter.rejectSuggestions();
      expect(counter.result, isA<NoMatchResult>());
    });

    test('below the suggestion floor nothing is offered', () async {
      await counter.setInputLanguage(MatchLanguage.ar);
      host.clearSent();
      counter.submitText('الطقس جميل اليوم');
      expect(counter.result, isA<NoMatchResult>());
      expect(host.commandTypes, isNot(contains('playClips')));
    });

    test('a phrase whose clip format the player cannot read is shown as text', () {
      host.clearSent();
      counter.submitText('show the card');
      final result = counter.result as PhraseResult;
      expect(result.phrase.id, 'show-id');
      expect(host.commandTypes, isNot(contains('playClips')));
      expect(player.playback.unplayable?.code, 'clip_format');
    });

    test('a second tap within the guard is ignored', () {
      host.clearSent();
      counter.submitText('where does it ache');
      counter.submitText('show the card');
      expect(host.commands.where((c) => c['type'] == 'playClips').length, 1);
      expect((counter.result as PhraseResult).phrase.id, 'where-hurt');
    });
  });

  group('speech', () {
    test('permission denied disables the mic with the reason', () async {
      speech.nextIssue = SpeechIssue.permission;
      await counter.toggleMic();
      expect(counter.micState, MicState.unavailable);
      expect(counter.micIssue, SpeechIssue.permission);
    });

    test('no on-device engine disables the mic for that language', () async {
      speech.nextIssue = SpeechIssue.offlineUnavailable;
      await counter.toggleMic();
      expect(counter.micState, MicState.unavailable);
      expect(counter.micIssue, SpeechIssue.offlineUnavailable);
    });

    test('partial words show while listening, the final text is decided', () async {
      useRelease();
      await counter.toggleMic();
      expect(counter.micState, MicState.listening);
      speech.hear('where does', isFinal: false);
      expect(counter.partial, 'where does');
      speech.hear('where does it ache');
      expect(counter.partial, isEmpty);
      expect(counter.micState, MicState.idle);
      expect((counter.result as PhraseResult).phrase.id, 'where-hurt');
    });

    test('nothing heard is reported but keeps the mic available', () async {
      await counter.toggleMic();
      speech.fail(SpeechIssue.noSpeech);
      expect(counter.micIssue, SpeechIssue.noSpeech);
      expect(counter.micState, MicState.idle);
    });

    test('coming back to the foreground gives a blocked mic another try', () async {
      speech.nextIssue = SpeechIssue.permission;
      await counter.toggleMic();
      expect(counter.micState, MicState.unavailable);
      counter.onAppVisible();
      expect(speech.resets, 1);
      expect(counter.micState, MicState.idle);
      expect(counter.micIssue, isNull);
    });

    test('going to the background cancels listening', () async {
      await counter.toggleMic();
      expect(speech.isListening, isTrue);
      counter.onAppHidden();
      expect(speech.isListening, isFalse);
      expect(counter.micState, MicState.idle);
    });
  });
}
