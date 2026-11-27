import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app_scope.dart';
import '../../core/icons.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/tokens.dart';
import '../../player/player_controller.dart';
import '../../player/player_protocol.dart';
import '../../ui/bezel_card.dart';
import '../../ui/dfx_button.dart';
import '../../ui/status_widgets.dart';

/// How many guesses a "Which sign was it?" result offers (engine CHOICES).
const int kChoices = 3;

/// "Sign to me": the visitor signs, the recognizer reads, the staff member sees words build up.
/// The camera starts only on a tap and stops when this tab is left or the app goes to the
/// background. Frames stay inside the web view's memory.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  bool _speaking = false;
  bool _ttsFailed = false;

  Future<void> _speak(List<SentenceWord> sentence) async {
    if (_speaking || sentence.isEmpty) return;
    final output = AppScope.of(context).speechOutput;
    setState(() {
      _speaking = true;
      _ttsFailed = false;
    });
    final ok = await output.speak(sentence.map((w) => w.label).join(' '), languageTag: 'en-US');
    if (!mounted) return;
    setState(() {
      _speaking = false;
      _ttsFailed = !ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final player = services.player;
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[player, services.settings]),
      builder: (context, _) {
        final palette = DfxPalette.of(context);
        final camera = player.camera;
        final conversation = player.conversation;
        return ListView(
          padding: const EdgeInsets.fromLTRB(DfxSpace.l, DfxSpace.m, DfxSpace.l, DfxSpace.xxl),
          children: <Widget>[
            if (!camera.active) _StartCard(player: player, camera: camera) else _LiveStatus(player: player, camera: camera),
            const SizedBox(height: DfxSpace.l),
            Row(
              children: <Widget>[
                Text(strings.signingHand, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted)),
                const SizedBox(width: DfxSpace.m),
                Expanded(
                  child: SegmentedButton<Handedness>(
                    showSelectedIcon: false,
                    segments: <ButtonSegment<Handedness>>[
                      ButtonSegment<Handedness>(value: Handedness.auto, label: Text(strings.handAuto)),
                      ButtonSegment<Handedness>(value: Handedness.right, label: Text(strings.handRight)),
                      ButtonSegment<Handedness>(value: Handedness.left, label: Text(strings.handLeft)),
                    ],
                    selected: <Handedness>{services.settings.handedness},
                    onSelectionChanged: (selection) {
                      final mode = selection.first;
                      player.setHandedness(mode);
                      services.settings.setHandedness(mode);
                    },
                  ),
                ),
              ],
            ),
            for (final result in conversation.results) ...<Widget>[
              const SizedBox(height: DfxSpace.m),
              _ResultTile(result: result, player: player),
            ],
            const SizedBox(height: DfxSpace.xl),
            SectionLabel(strings.sentenceTitle),
            const SizedBox(height: DfxSpace.s),
            BezelCard(
              padding: const EdgeInsets.all(DfxSpace.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (conversation.sentence.isEmpty)
                    Text(strings.sentenceEmpty, style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted))
                  else
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Wrap(
                        spacing: DfxSpace.s,
                        runSpacing: DfxSpace.s,
                        children: <Widget>[
                          for (final word in conversation.sentence)
                            InputChip(
                              label: Text(word.label, style: theme.textTheme.titleMedium),
                              onDeleted: () => player.deleteWord(word.id),
                              deleteButtonTooltipMessage: strings.deleteWord(word.label),
                              shape: const StadiumBorder(),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: DfxSpace.s),
                  Text(strings.wordsInEnglish, style: theme.textTheme.bodySmall!.copyWith(color: palette.muted)),
                  const SizedBox(height: DfxSpace.l),
                  Wrap(
                    spacing: DfxSpace.s,
                    runSpacing: DfxSpace.s,
                    children: <Widget>[
                      DfxButton(
                        label: strings.speakAloud,
                        icon: AppIcons.speak,
                        loading: _speaking,
                        onPressed: conversation.sentence.isEmpty ? null : () => _speak(conversation.sentence),
                      ),
                      DfxButton(
                        label: strings.deleteLast,
                        icon: AppIcons.backspace,
                        variant: DfxButtonVariant.secondary,
                        onPressed: conversation.sentence.isEmpty ? null : player.deleteLastWord,
                      ),
                      DfxButton(
                        label: strings.clearSentence,
                        icon: AppIcons.clear,
                        variant: DfxButtonVariant.quiet,
                        onPressed: conversation.sentence.isEmpty && conversation.results.isEmpty ? null : player.clearConversation,
                      ),
                    ],
                  ),
                  if (_ttsFailed) ...<Widget>[
                    const SizedBox(height: DfxSpace.m),
                    StatusBanner(tone: StatusTone.warning, message: strings.ttsUnavailable),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({required this.player, required this.camera});

  final PlayerController player;
  final CameraSnapshot camera;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final palette = DfxPalette.of(context);
    final metrics = camera.metrics;
    final error = camera.state == CameraState.error ? camera.errorCode : null;
    return BezelCard(
      padding: const EdgeInsets.all(DfxSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(strings.cameraIntro, style: theme.textTheme.titleMedium),
          const SizedBox(height: DfxSpace.s),
          Row(
            children: <Widget>[
              Icon(AppIcons.privacy, size: 16, color: palette.muted),
              const SizedBox(width: DfxSpace.s),
              Expanded(child: Text(strings.cameraPrivacy, style: theme.textTheme.bodySmall!.copyWith(color: palette.muted))),
            ],
          ),
          if (metrics != null) ...<Widget>[
            const SizedBox(height: DfxSpace.s),
            Text(
              strings.modelAccuracy(metrics.labels, metrics.testTop1, metrics.testTop5),
              style: theme.textTheme.bodySmall!.copyWith(color: palette.muted),
            ),
          ],
          const SizedBox(height: DfxSpace.m),
          PrototypeBadge(label: strings.prototypeBadge),
          if (error != null) ...<Widget>[
            const SizedBox(height: DfxSpace.m),
            StatusBanner(
              tone: StatusTone.error,
              message: strings.cameraError(error),
              actionLabel: error == 'camera_denied' ? strings.openSettings : null,
              onAction: error == 'camera_denied' ? () => openAppSettings() : null,
            ),
          ],
          const SizedBox(height: DfxSpace.l),
          DfxButton(
            label: strings.startCamera,
            icon: AppIcons.camera,
            large: true,
            loading: camera.state == CameraState.starting,
            onPressed: player.isReady ? player.startCamera : null,
          ),
        ],
      ),
    );
  }
}

class _LiveStatus extends StatelessWidget {
  const _LiveStatus({required this.player, required this.camera});

  final PlayerController player;
  final CameraSnapshot camera;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final coach = camera.coach;
    final paused = camera.state == CameraState.paused;
    final slow = paused && camera.errorCode == 'too_slow';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          liveRegion: true,
          child: Text(strings.cameraState(camera.state.name), style: theme.textTheme.titleMedium),
        ),
        const SizedBox(height: DfxSpace.s),
        Wrap(
          spacing: DfxSpace.s,
          runSpacing: DfxSpace.s,
          children: <Widget>[
            TagChip(
              label: camera.handsVisible ? strings.handsVisible : strings.handsNotVisible,
              icon: AppIcons.hand,
              strong: camera.handsVisible,
            ),
            if (coach != null && strings.coachTip(coach).isNotEmpty) TagChip(label: strings.coachTip(coach), icon: AppIcons.info, strong: true),
            if (camera.model == ModelStatus.loading) TagChip(label: strings.modelLoading),
          ],
        ),
        if (slow) ...<Widget>[
          const SizedBox(height: DfxSpace.m),
          StatusBanner(tone: StatusTone.warning, message: strings.cameraError('too_slow')),
        ],
        const SizedBox(height: DfxSpace.m),
        Wrap(
          spacing: DfxSpace.s,
          runSpacing: DfxSpace.s,
          children: <Widget>[
            if (paused)
              DfxButton(label: strings.resumeCamera, icon: AppIcons.resume, onPressed: player.resumeCamera)
            else
              DfxButton(label: strings.pauseCamera, icon: AppIcons.pause, variant: DfxButtonVariant.secondary, onPressed: player.pauseCamera),
            DfxButton(
              label: strings.stopCamera,
              icon: AppIcons.cameraOff,
              variant: DfxButtonVariant.secondary,
              onPressed: () {
                player.stopCamera();
                player.showSurface(PlayerSurface.avatar);
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({required this.result, required this.player});

  final ResultInfo result;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final palette = DfxPalette.of(context);
    final chosen = result.chosen;
    if (result.status == ResultStatus.added && chosen != null && chosen < result.candidates.length) {
      final candidate = result.candidates[chosen];
      return StatusBanner(tone: StatusTone.info, message: strings.resultAdded(candidate.label));
    }
    if (result.status == ResultStatus.open && result.candidates.isNotEmpty) {
      final choices = <int>[
        for (var i = 0; i < result.candidates.length; i += 1)
          if (!result.rejected.contains(i)) i,
      ].take(kChoices).toList();
      return BezelCard(
        padding: const EdgeInsets.all(DfxSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(strings.resultChoose, style: theme.textTheme.titleMedium),
            const SizedBox(height: DfxSpace.m),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(
                spacing: DfxSpace.s,
                runSpacing: DfxSpace.s,
                children: <Widget>[
                  for (final index in choices)
                    DfxButton(
                      label: '${result.candidates[index].label} ${strings.percent(result.candidates[index].p)}',
                      variant: index == choices.first ? DfxButtonVariant.primary : DfxButtonVariant.secondary,
                      onPressed: () => player.choose(result.id, index),
                    ),
                ],
              ),
            ),
            const SizedBox(height: DfxSpace.s),
            DfxButton(label: strings.noneOfThese, variant: DfxButtonVariant.quiet, onPressed: () => player.reject(result.id)),
          ],
        ),
      );
    }
    if (result.verdict == ResultVerdict.retry || result.verdict == ResultVerdict.miss) {
      final reason = strings.recognitionReason(result.reason);
      return StatusBanner(
        tone: StatusTone.warning,
        message: reason == null ? strings.resultRetry : '${strings.resultRetry} $reason',
        actionLabel: strings.dismiss,
        onAction: () => player.dismiss(result.id),
      );
    }
    return Text(
      result.chosen != null && result.chosen! < result.candidates.length ? result.candidates[result.chosen!].label : '',
      style: theme.textTheme.bodyMedium!.copyWith(color: palette.muted),
    );
  }
}
