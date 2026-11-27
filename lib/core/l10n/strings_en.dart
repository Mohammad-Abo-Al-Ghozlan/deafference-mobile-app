import 'strings.dart';

class StringsEn extends AppStrings {
  const StringsEn();

  static const List<String> _months = <String>['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  bool get isArabic => false;

  @override
  String get tabCounter => 'Counter';
  @override
  String get tabPhrasebook => 'Phrasebook';
  @override
  String get tabSignToMe => 'Sign to me';
  @override
  String get tabSettings => 'Settings';
  @override
  String get close => 'Close';

  @override
  String get playerStarting => 'Getting the signer ready…';
  @override
  String get playerRestarting => 'Restarting the signer…';
  @override
  String get playerFailed => 'The signer stopped working.';
  @override
  String get playerRetry => 'Try again';
  @override
  String get captionsOnlyDevice => "This device can't show the signer. Phrases appear as text.";
  @override
  String get stageLabel => 'Signing avatar';
  @override
  String signProgress(int index, int total) => 'Sign $index of $total';
  @override
  String get replay => 'Replay';
  @override
  String get stop => 'Stop';
  @override
  String get showToVisitor => 'Show to visitor';
  @override
  String get prototypeBadge => 'Prototype, not reviewed by Deaf signers';
  @override
  String get prototypeNote =>
      'These signs come from a research dataset. Deaf signers have not reviewed them, so they may be wrong or unnatural.';

  @override
  String unplayable(String code, double? coverage) {
    switch (code) {
      case 'coverage':
        final share = ((coverage ?? 0) * 100).round();
        return 'This sign was made for a different avatar ($share% of its joints match), so it is shown as text.';
      case 'clip_format':
        return "This sign's file type isn't supported yet, so it is shown as text.";
      case 'no_clips':
        return 'This phrase has no signs yet, so it is shown as text.';
      case 'webgl':
        return captionsOnlyDevice;
      default:
        return "This sign's file is missing or damaged, so it is shown as text.";
    }
  }

  @override
  String get counterHint =>
      'Speak or type a phrase. Deafference signs phrases from its library. It does not translate free speech.';
  @override
  String get inputLanguageLabel => 'You speak';
  @override
  String get englishWordsOnly => 'English words only (prototype)';
  @override
  String get tapToSpeak => 'Tap to speak';
  @override
  String get listeningTapToStop => 'Listening. Tap to stop';
  @override
  String get preparingMic => 'Starting the microphone…';
  @override
  String get typePhrase => 'Type a phrase';
  @override
  String get signIt => 'Sign';
  @override
  String get typeInstead => 'Type instead';
  @override
  String libraryRelease(int version, int phrases) => 'Library v$version, $phrases phrases';
  @override
  String libraryPrototype(int words) => 'Prototype library, $words English words';
  @override
  String get matchStrong => 'Strong match';
  @override
  String get matchOk => 'Match';
  @override
  String get matchUnsure => 'Not sure';
  @override
  String get matchNone => 'No match';
  @override
  String get didYouMean => 'Did you mean…';
  @override
  String get noneOfThese => 'None of these';
  @override
  String get noMatchTitle => 'No phrase in the library matches';
  @override
  String get noMatchBody => 'Try the phrasebook, or say it another way.';
  @override
  String get openPhrasebook => 'Open phrasebook';
  @override
  String get prototypeArabicRejected =>
      'The prototype only knows English words. Arabic works once a reviewed library is installed.';
  @override
  String notInPrototype(List<String> words) => 'Not in the prototype: ${words.join(', ')}';
  @override
  String get prototypeNoWords => 'None of these words are in the prototype.';
  @override
  String get emergency => 'Emergency';

  @override
  String sector(String sector) {
    switch (sector) {
      case 'healthcare':
        return 'Healthcare';
      case 'pharmacy':
        return 'Pharmacy';
      case 'government':
        return 'Government services';
      case 'transport':
        return 'Transport';
      case 'banking':
        return 'Banking';
      case 'general':
        return 'General';
      default:
        return sector;
    }
  }

  @override
  String get micPermission => 'Microphone or speech recognition access is off.';
  @override
  String get micOffline => "Offline speech isn't available for this language on this device. Type instead.";
  @override
  String get micNoSpeech => "Didn't catch that. Try again.";
  @override
  String get micFailed => 'Speech recognition stopped. Try again or type.';
  @override
  String get openSettings => 'Open settings';

  @override
  String get searchPhrases => 'Search phrases';
  @override
  String get searchWords => 'Search words';
  @override
  String get noResults => 'Nothing matches your search.';
  @override
  String get captionsOnlyTag => 'Text only';
  @override
  String get prototypeWordsTitle => 'Prototype words';
  @override
  String get playingTag => 'Signing';

  @override
  String get cameraIntro => 'Ask the visitor to face the camera and sign one word at a time.';
  @override
  String get cameraPrivacy => 'Video stays on this device and is never saved.';
  @override
  String get startCamera => 'Start camera';
  @override
  String get stopCamera => 'Stop camera';
  @override
  String get pauseCamera => 'Pause';
  @override
  String get resumeCamera => 'Resume';

  @override
  String cameraState(String state) {
    switch (state) {
      case 'starting':
        return 'Starting the camera…';
      case 'ready':
        return 'Ready. Sign a word.';
      case 'signing':
        return 'Seeing a sign…';
      case 'reading':
        return 'Reading the sign…';
      case 'paused':
        return 'Paused';
      default:
        return 'Camera off';
    }
  }

  @override
  String cameraError(String? code) {
    switch (code) {
      case 'camera_denied':
        return 'Camera access is off. Allow it in Settings to read signs.';
      case 'camera_missing':
        return 'No camera was found.';
      case 'camera_busy':
        return 'Another app is using the camera.';
      case 'camera_unsupported':
        return "This device can't use the camera here.";
      case 'model_missing':
      case 'model_failed':
        return "The sign reader couldn't load.";
      case 'tracking_failed':
        return 'Hand tracking stopped. Start the camera again.';
      case 'too_slow':
        return 'This device is too slow to read signs reliably.';
      default:
        return "The camera couldn't start.";
    }
  }

  @override
  String coachTip(String tip) {
    switch (tip) {
      case 'dark':
        return 'More light, please';
      case 'no-person':
        return 'Step into the picture';
      case 'shoulders':
        return 'Show both shoulders';
      case 'too-close':
        return 'Step back a little';
      case 'too-far':
        return 'Come a little closer';
      case 'off-center':
        return 'Move to the middle';
      default:
        return '';
    }
  }

  @override
  String get handsVisible => 'Hands visible';
  @override
  String get handsNotVisible => 'No hands in view';

  @override
  String modelAccuracy(int labels, double? top1, double? top5) {
    if (top1 == null || top5 == null) return 'Reads $labels ASL signs.';
    return 'Reads $labels ASL signs. Tested: ${percent(top1)} right on the first guess, ${percent(top5)} within five.';
  }

  @override
  String get modelLoading => 'Loading the sign reader…';
  @override
  String get signingHand => 'Signing hand';
  @override
  String get handAuto => 'Auto';
  @override
  String get handRight => 'Right';
  @override
  String get handLeft => 'Left';
  @override
  String resultAdded(String label) => 'Added: $label';
  @override
  String get resultChoose => 'Which sign was it?';
  @override
  String get resultRetry => "Couldn't read that sign. Try again.";

  @override
  String? recognitionReason(String? reason) {
    if (reason == null) return null;
    if (reason.contains('no_hands')) return 'No hands were seen.';
    if (reason.contains('no_shoulders')) return 'Shoulders were not in the picture.';
    if (reason.contains('too_short')) return 'The sign was too short.';
    return null;
  }

  @override
  String get dismiss => 'Dismiss';
  @override
  String get sentenceTitle => 'Visitor said';
  @override
  String get sentenceEmpty => 'Recognised words appear here.';
  @override
  String get speakAloud => 'Speak aloud';
  @override
  String get deleteLast => 'Delete last';
  @override
  String get clearSentence => 'Clear';
  @override
  String deleteWord(String label) => 'Delete $label';
  @override
  String get wordsInEnglish => 'Words are shown in English.';
  @override
  String get ttsUnavailable => "Speech output isn't available on this device.";

  @override
  String get visitorExitHint => 'Staff: press and hold anywhere to close';

  @override
  String get settingsLanguage => 'App language';
  @override
  String get settingsSpeed => 'Signing speed';
  @override
  String get speedNormal => 'Normal';
  @override
  String get speedSlow => 'Slow';
  @override
  String get settingsReduceMotion => 'Reduce motion';
  @override
  String get settingsReduceMotionSub => 'Interface animations off. Your device setting also applies.';
  @override
  String get settingsLibrary => 'Phrase library';
  @override
  String get autoUpdates => 'Check for new phrases daily';
  @override
  String get autoUpdatesSub => 'Downloads reviewed phrases. Sends nothing about you.';
  @override
  String get checkNow => 'Check now';
  @override
  String get updatesNotConfigured =>
      "Updates aren't set up in this build. The app uses the phrases it already has.";

  @override
  String lastChecked(DateTime? at) => at == null ? 'Never checked' : 'Last checked ${formatDateTime(at)}';

  @override
  String get syncChecking => 'Checking for new phrases…';
  @override
  String get syncUpToDate => 'Up to date';
  @override
  String syncInstalled(int version) => 'Library v$version installed';
  @override
  String syncOffline(int? version) =>
      version == null ? 'Offline. Using the prototype library.' : 'Using library v$version (offline)';
  @override
  String get syncNotPublished => 'No reviewed library has been published yet.';
  @override
  String get syncNeedsAppUpdate => 'Update the app to get the newest phrases.';
  @override
  String get syncStorageFull => 'Not enough storage to update.';
  @override
  String get syncDamaged => 'The update was damaged, so it was not installed.';
  @override
  String get syncFailed => "Couldn't check for new phrases.";
  @override
  String get settingsPrivacy => 'Privacy';
  @override
  String get privacyBody =>
      'Nothing about you or your visitors leaves this device. There is no account and no analytics. '
      'Speech is recognised on the device, and camera video is never saved or sent.';
  @override
  String get settingsAbout => 'About';
  @override
  String get versionLabel => 'Version';
  @override
  String get licences => 'Licences';
  @override
  String get diagnostics => 'Diagnostics';

  @override
  String get diagnosticsIntro =>
      'For support. This report stays on the device until you copy it, and it never contains what was said, typed or signed.';
  @override
  String get copyReport => 'Copy report';
  @override
  String get copied => 'Copied';
  @override
  String get clearLog => 'Clear errors';
  @override
  String get noErrors => 'No errors recorded.';
  @override
  String get recentErrors => 'Recent errors';
  @override
  String get systemFacts => 'System';

  @override
  String formatDateTime(DateTime at) {
    final local = at.toLocal();
    final time = '${AppStrings.twoDigits(local.hour)}:${AppStrings.twoDigits(local.minute)}';
    return '${local.day} ${_months[local.month - 1]}, $time';
  }
}
