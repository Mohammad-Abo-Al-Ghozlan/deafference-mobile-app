import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'strings_ar.dart';
import 'strings_en.dart';

/// Every user-facing string, in English and Arabic (review decision E3: Arabic UI everywhere).
/// Hand-written instead of generated so the app needs no code generation step. Copy rules: no
/// "translate" wording for lookup features, no em dashes, no emoji, real numbers only.
abstract class AppStrings {
  const AppStrings();

  static const LocalizationsDelegate<AppStrings> delegate = _AppStringsDelegate();

  static const List<Locale> supportedLocales = <Locale>[Locale('en'), Locale('ar')];

  static AppStrings of(BuildContext context) =>
      Localizations.of<AppStrings>(context, AppStrings) ?? const StringsEn();

  /// Language names always show in their own script.
  static const String englishName = 'English';
  static const String arabicName = 'العربية';

  bool get isArabic;

  String get appTitle => 'Deafference';

  // ── shell ─────────────────────────────────────────────────────────────────────────────────────
  String get tabCounter;
  String get tabPhrasebook;
  String get tabSignToMe;
  String get tabSettings;
  String get close;

  // ── stage ─────────────────────────────────────────────────────────────────────────────────────
  String get playerStarting;
  String get playerRestarting;
  String get playerFailed;
  String get playerRetry;
  String get captionsOnlyDevice;
  String get stageLabel;
  String signProgress(int index, int total);
  String get replay;
  String get stop;
  String get showToVisitor;
  String get prototypeBadge;
  String get prototypeNote;

  /// Why a phrase is shown as text instead of signed (player `unplayable` codes).
  String unplayable(String code, double? coverage);

  // ── counter ───────────────────────────────────────────────────────────────────────────────────
  String get counterHint;
  String get inputLanguageLabel;
  String get englishWordsOnly;
  String get tapToSpeak;
  String get listeningTapToStop;
  String get preparingMic;
  String get typePhrase;
  String get signIt;
  String get typeInstead;
  String libraryRelease(int version, int phrases);
  String libraryPrototype(int words);
  String get matchStrong;
  String get matchOk;
  String get matchUnsure;
  String get matchNone;
  String percent(double score) => '${(score * 100).round()}%';
  String get didYouMean;
  String get noneOfThese;
  String get noMatchTitle;
  String get noMatchBody;
  String get openPhrasebook;
  String get prototypeArabicRejected;
  String notInPrototype(List<String> words);
  String get prototypeNoWords;
  String get emergency;
  String sector(String sector);

  // ── speech ────────────────────────────────────────────────────────────────────────────────────
  String get micPermission;
  String get micOffline;
  String get micNoSpeech;
  String get micFailed;
  String get openSettings;

  // ── phrasebook ────────────────────────────────────────────────────────────────────────────────
  String get searchPhrases;
  String get searchWords;
  String get noResults;
  String get captionsOnlyTag;
  String get prototypeWordsTitle;
  String get playingTag;

  // ── sign to me ────────────────────────────────────────────────────────────────────────────────
  String get cameraIntro;
  String get cameraPrivacy;
  String get startCamera;
  String get stopCamera;
  String get pauseCamera;
  String get resumeCamera;
  String cameraState(String state);
  String cameraError(String? code);
  String coachTip(String tip);
  String get handsVisible;
  String get handsNotVisible;
  String modelAccuracy(int labels, double? top1, double? top5);
  String get modelLoading;
  String get signingHand;
  String get handAuto;
  String get handRight;
  String get handLeft;
  String resultAdded(String label);
  String get resultChoose;
  String get resultRetry;
  String? recognitionReason(String? reason);
  String get dismiss;
  String get sentenceTitle;
  String get sentenceEmpty;
  String get speakAloud;
  String get deleteLast;
  String get clearSentence;
  String deleteWord(String label);
  String get wordsInEnglish;
  String get ttsUnavailable;

  // ── visitor ───────────────────────────────────────────────────────────────────────────────────
  String get visitorExitHint;

  // ── settings ──────────────────────────────────────────────────────────────────────────────────
  String get settingsLanguage;
  String get settingsSpeed;
  String get speedNormal;
  String get speedSlow;
  String get settingsReduceMotion;
  String get settingsReduceMotionSub;
  String get settingsLibrary;
  String get autoUpdates;
  String get autoUpdatesSub;
  String get checkNow;
  String get updatesNotConfigured;
  String lastChecked(DateTime? at);
  String get syncChecking;
  String get syncUpToDate;
  String syncInstalled(int version);
  String syncOffline(int? version);
  String get syncNotPublished;
  String get syncNeedsAppUpdate;
  String get syncStorageFull;
  String get syncDamaged;
  String get syncFailed;
  String get settingsPrivacy;
  String get privacyBody;
  String get settingsAbout;
  String get versionLabel;
  String get licences;
  String get diagnostics;

  // ── diagnostics ───────────────────────────────────────────────────────────────────────────────
  String get diagnosticsIntro;
  String get copyReport;
  String get copied;
  String get clearLog;
  String get noErrors;
  String get recentErrors;
  String get systemFacts;

  /// "26 Nov, 14:05" in local time.
  String formatDateTime(DateTime at);

  static String twoDigits(int value) => value.toString().padLeft(2, '0');
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en' || locale.languageCode == 'ar';

  @override
  Future<AppStrings> load(Locale locale) => SynchronousFuture<AppStrings>(
        locale.languageCode == 'ar' ? const StringsAr() : const StringsEn(),
      );

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}
