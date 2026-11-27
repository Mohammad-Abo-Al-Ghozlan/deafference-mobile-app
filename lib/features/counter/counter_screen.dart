import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app_scope.dart';
import '../../core/config.dart';
import '../../core/icons.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/tokens.dart';
import '../../domain/matching/matcher.dart';
import '../../player/player_controller.dart';
import '../../player/player_protocol.dart';
import '../../speech/speech_input.dart';
import '../../ui/bezel_card.dart';
import '../../ui/dfx_button.dart';
import '../../ui/speak_button.dart';
import '../../ui/status_widgets.dart';
import 'counter_controller.dart';

/// Confidence in words and colour together (never colour alone).
String confidenceLabel(AppStrings strings, double score, double threshold) {
  if (score >= 0.8) return strings.matchStrong;
  if (score >= threshold) return strings.matchOk;
  if (score >= kSuggestThreshold) return strings.matchUnsure;
  return strings.matchNone;
}

class CounterScreen extends StatefulWidget {
  const CounterScreen({super.key, required this.onOpenPhrasebook});

  final VoidCallback onOpenPhrasebook;

  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends State<CounterScreen> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit(CounterController counter) {
    if (_text.text.trim().isEmpty) {
      _focus.requestFocus();
      return;
    }
    counter.submitText(_text.text);
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final counter = services.counter;
    final strings = AppStrings.of(context);
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[counter, services.library, services.player]),
      builder: (context, _) {
        final release = services.library.release;
        final prototype = counter.prototypeMode;
        final language = counter.inputLanguage;
        final issue = counter.micIssue;
        return ListView(
          padding: const EdgeInsets.fromLTRB(DfxSpace.l, DfxSpace.m, DfxSpace.l, DfxSpace.xxl),
          children: <Widget>[
            Text(
              release != null
                  ? strings.libraryRelease(release.manifest.version, release.manifest.phrases.length)
                  : strings.libraryPrototype(services.player.libraryWords.length),
              style: theme.textTheme.labelMedium!.copyWith(color: palette.muted),
            ),
            if (prototype) ...<Widget>[
              const SizedBox(height: DfxSpace.s),
              Align(alignment: AlignmentDirectional.centerStart, child: PrototypeBadge(label: strings.prototypeBadge)),
            ],
            const SizedBox(height: DfxSpace.l),
            _LanguagePicker(counter: counter, prototype: prototype),
            const SizedBox(height: DfxSpace.m),
            SpeakButton(
              state: switch (counter.micState) {
                MicState.idle => SpeakButtonState.idle,
                MicState.preparing => SpeakButtonState.preparing,
                MicState.listening => SpeakButtonState.listening,
                MicState.unavailable => SpeakButtonState.unavailable,
              },
              label: switch (counter.micState) {
                MicState.listening => strings.listeningTapToStop,
                MicState.preparing => strings.preparingMic,
                MicState.unavailable => strings.typeInstead,
                MicState.idle => strings.tapToSpeak,
              },
              onPressed: counter.micState == MicState.unavailable ? () => _focus.requestFocus() : counter.toggleMic,
            ),
            if (counter.partial.isNotEmpty) ...<Widget>[
              const SizedBox(height: DfxSpace.m),
              Semantics(
                liveRegion: true,
                child: Text(
                  counter.partial,
                  style: theme.textTheme.bodyLarge!.copyWith(color: palette.muted),
                  textDirection: language == MatchLanguage.ar ? TextDirection.rtl : TextDirection.ltr,
                ),
              ),
            ],
            if (issue != null) ...<Widget>[
              const SizedBox(height: DfxSpace.m),
              StatusBanner(
                tone: issue == SpeechIssue.noSpeech ? StatusTone.info : StatusTone.warning,
                message: switch (issue) {
                  SpeechIssue.permission => strings.micPermission,
                  SpeechIssue.offlineUnavailable => strings.micOffline,
                  SpeechIssue.noSpeech => strings.micNoSpeech,
                  SpeechIssue.failed => strings.micFailed,
                },
                actionLabel: issue == SpeechIssue.permission ? strings.openSettings : null,
                onAction: issue == SpeechIssue.permission ? () => openAppSettings() : null,
              ),
            ],
            const SizedBox(height: DfxSpace.l),
            _TypeRow(
              controller: _text,
              focusNode: _focus,
              language: language,
              hint: strings.typePhrase,
              buttonLabel: strings.signIt,
              onSubmit: () => _submit(counter),
            ),
            const SizedBox(height: DfxSpace.xl),
            _ResultView(counter: counter, onOpenPhrasebook: widget.onOpenPhrasebook, onTypeInstead: () => _focus.requestFocus()),
          ],
        );
      },
    );
  }
}

class _LanguagePicker extends StatelessWidget {
  const _LanguagePicker({required this.counter, required this.prototype});

  final CounterController counter;
  final bool prototype;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final palette = DfxPalette.of(context);
    if (prototype) {
      return Row(
        children: <Widget>[
          Icon(AppIcons.info, size: 18, color: palette.muted),
          const SizedBox(width: DfxSpace.s),
          Expanded(child: Text(strings.englishWordsOnly, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted))),
        ],
      );
    }
    return Row(
      children: <Widget>[
        Text(strings.inputLanguageLabel, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted)),
        const SizedBox(width: DfxSpace.m),
        Expanded(
          child: SegmentedButton<MatchLanguage>(
            showSelectedIcon: false,
            segments: const <ButtonSegment<MatchLanguage>>[
              ButtonSegment<MatchLanguage>(value: MatchLanguage.en, label: Text(AppStrings.englishName)),
              ButtonSegment<MatchLanguage>(value: MatchLanguage.ar, label: Text(AppStrings.arabicName)),
            ],
            selected: <MatchLanguage>{counter.inputLanguage},
            onSelectionChanged: (selection) => counter.setInputLanguage(selection.first),
          ),
        ),
      ],
    );
  }
}

class _TypeRow extends StatelessWidget {
  const _TypeRow({
    required this.controller,
    required this.focusNode,
    required this.language,
    required this.hint,
    required this.buttonLabel,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final MatchLanguage language;
  final String hint;
  final String buttonLabel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(DfxRadius.input),
          borderSide: BorderSide(color: color, width: width),
        );
    return Row(
      children: <Widget>[
        Expanded(
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            textDirection: language == MatchLanguage.ar ? TextDirection.rtl : TextDirection.ltr,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => onSubmit(),
            inputFormatters: <TextInputFormatter>[LengthLimitingTextInputFormatter(AppConfig.maxInputChars)],
            minLines: 1,
            maxLines: 3,
            style: Theme.of(context).textTheme.bodyLarge,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: Theme.of(context).textTheme.bodyLarge!.copyWith(color: palette.muted),
              filled: true,
              fillColor: palette.surface,
              contentPadding: const EdgeInsets.symmetric(horizontal: DfxSpace.l, vertical: DfxSpace.m + 2),
              border: border(palette.hairline, 1),
              enabledBorder: border(palette.hairline, 1),
              focusedBorder: border(DfxColors.signal, 2),
            ),
          ),
        ),
        const SizedBox(width: DfxSpace.s),
        DfxButton(label: buttonLabel, onPressed: onSubmit, trailingIcon: AppIcons.send),
      ],
    );
  }
}

class _ResultView extends StatelessWidget {
  const _ResultView({required this.counter, required this.onOpenPhrasebook, required this.onTypeInstead});

  final CounterController counter;
  final VoidCallback onOpenPhrasebook;
  final VoidCallback onTypeInstead;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    final services = AppScope.of(context);
    final threshold = services.library.matcher?.threshold ?? kDefaultMatchThreshold;
    final result = counter.result;
    switch (result) {
      case NoResult():
        return Text(strings.counterHint, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted));
      case PhraseResult():
        return _PhraseCard(result: result, threshold: threshold, playback: services.player.playback);
      case SuggestionResult(:final options, :final language):
        return BezelCard(
          padding: const EdgeInsets.all(DfxSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(strings.didYouMean, style: theme.textTheme.titleMedium),
              const SizedBox(height: DfxSpace.m),
              for (final option in options) ...<Widget>[
                _SuggestionButton(
                  text: option.item.text.of(language),
                  detail: '${confidenceLabel(strings, option.score, threshold)} ${strings.percent(option.score)}',
                  textDirection: language == MatchLanguage.ar ? TextDirection.rtl : TextDirection.ltr,
                  onPressed: () => counter.choose(option, language),
                ),
                const SizedBox(height: DfxSpace.s),
              ],
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: DfxButton(label: strings.noneOfThese, variant: DfxButtonVariant.quiet, onPressed: counter.rejectSuggestions),
              ),
            ],
          ),
        );
      case NoMatchResult():
        return BezelCard(
          padding: const EdgeInsets.all(DfxSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(strings.noMatchTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: DfxSpace.xs),
              Text(strings.noMatchBody, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted)),
              const SizedBox(height: DfxSpace.l),
              Wrap(
                spacing: DfxSpace.s,
                runSpacing: DfxSpace.s,
                children: <Widget>[
                  DfxButton(label: strings.openPhrasebook, icon: AppIcons.phrasebook, onPressed: onOpenPhrasebook),
                  DfxButton(label: strings.typeInstead, icon: AppIcons.keyboard, variant: DfxButtonVariant.secondary, onPressed: onTypeInstead),
                ],
              ),
            ],
          ),
        );
      case PrototypeResult():
        return _PrototypeCard(result: result, playback: services.player.playback);
      case PrototypeArabicResult():
        return StatusBanner(tone: StatusTone.warning, message: strings.prototypeArabicRejected);
    }
  }
}

class _SuggestionButton extends StatelessWidget {
  const _SuggestionButton({required this.text, required this.detail, required this.textDirection, required this.onPressed});

  final String text;
  final String detail;
  final TextDirection textDirection;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    return Material(
      color: palette.page,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DfxRadius.input)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DfxTarget.primary),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DfxSpace.l, vertical: DfxSpace.m),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(text, style: theme.textTheme.bodyLarge, textDirection: textDirection),
                      Text(detail, style: theme.textTheme.bodySmall!.copyWith(color: palette.muted)),
                    ],
                  ),
                ),
                Icon(AppIcons.send, size: 20, color: palette.accentText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhraseCard extends StatelessWidget {
  const _PhraseCard({required this.result, required this.threshold, required this.playback});

  final PhraseResult result;
  final double threshold;
  final PlaybackState playback;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    final phrase = result.phrase;
    final other = result.language == MatchLanguage.ar ? MatchLanguage.en : MatchLanguage.ar;
    final score = result.score;
    final unplayable = playback.requestId == result.requestId ? playback.unplayable : null;
    return BezelCard(
      accent: score == null || score >= 0.8 ? palette.success : null,
      padding: const EdgeInsets.all(DfxSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            phrase.text.of(result.language),
            style: theme.textTheme.titleLarge,
            textDirection: result.language == MatchLanguage.ar ? TextDirection.rtl : TextDirection.ltr,
          ),
          const SizedBox(height: DfxSpace.xs),
          Text(
            phrase.text.of(other),
            style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted),
            textDirection: other == MatchLanguage.ar ? TextDirection.rtl : TextDirection.ltr,
          ),
          const SizedBox(height: DfxSpace.m),
          Wrap(
            spacing: DfxSpace.s,
            runSpacing: DfxSpace.s,
            children: <Widget>[
              if (score != null) TagChip(label: '${confidenceLabel(strings, score, threshold)} ${strings.percent(score)}', icon: AppIcons.check, strong: score >= threshold),
              if (phrase.emergency) TagChip(label: strings.emergency, icon: AppIcons.emergency, strong: true),
              TagChip(label: strings.sector(phrase.sector)),
            ],
          ),
          if (unplayable != null) ...<Widget>[
            const SizedBox(height: DfxSpace.m),
            StatusBanner(tone: StatusTone.warning, message: strings.unplayable(unplayable.code, unplayable.coverage)),
          ],
        ],
      ),
    );
  }
}

class _PrototypeCard extends StatelessWidget {
  const _PrototypeCard({required this.result, required this.playback});

  final PrototypeResult result;
  final PlaybackState playback;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    final tokens = playback.requestId == result.requestId ? playback.tokens : null;
    final missing = <String>[
      for (final token in tokens ?? const <TokenInfo>[]) if (!token.signed && token.text.trim().isNotEmpty) token.text,
    ];
    final signed = (tokens ?? const <TokenInfo>[]).where((t) => t.signed).toList();
    return BezelCard(
      accent: palette.accentText,
      padding: const EdgeInsets.all(DfxSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Align(alignment: AlignmentDirectional.centerStart, child: PrototypeBadge(label: strings.prototypeBadge)),
          const SizedBox(height: DfxSpace.m),
          Text(result.text, style: theme.textTheme.titleLarge, textDirection: TextDirection.ltr),
          if (tokens != null) ...<Widget>[
            const SizedBox(height: DfxSpace.m),
            Wrap(
              spacing: DfxSpace.s,
              runSpacing: DfxSpace.s,
              children: <Widget>[for (final token in signed) TagChip(label: token.label ?? token.text, strong: true)],
            ),
            if (signed.isEmpty) ...<Widget>[
              const SizedBox(height: DfxSpace.s),
              Text(strings.prototypeNoWords, style: theme.textTheme.bodyMedium),
            ] else if (missing.isNotEmpty) ...<Widget>[
              const SizedBox(height: DfxSpace.s),
              Text(strings.notInPrototype(missing), style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted)),
            ],
          ],
          const SizedBox(height: DfxSpace.m),
          Text(strings.prototypeNote, style: theme.textTheme.bodySmall!.copyWith(color: palette.muted)),
        ],
      ),
    );
  }
}
