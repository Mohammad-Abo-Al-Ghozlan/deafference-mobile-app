import 'package:flutter/material.dart';

import '../core/l10n/strings.dart';
import '../core/theme/tokens.dart';
import '../ui/dfx_button.dart';
import 'player_controller.dart';

/// The web view plus its loading, restarting and failed states. The web view never receives
/// touches: the stage has no gestures (no orbit, no zoom), so nothing on it can be selected,
/// scrolled or zoomed by accident, and the visitor view's long press reaches Flutter.
class PlayerView extends StatelessWidget {
  const PlayerView({super.key, required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final palette = DfxPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final view = controller.buildView();
        final status = controller.status;
        return Semantics(
          label: strings.stageLabel,
          image: true,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ColoredBox(color: palette.page),
              if (view != null) IgnorePointer(child: ExcludeSemantics(child: view)),
              if (status != PlayerStatus.ready)
                _Overlay(
                  status: status,
                  message: switch (status) {
                    PlayerStatus.failed => strings.playerFailed,
                    PlayerStatus.restarting => strings.playerRestarting,
                    _ => strings.playerStarting,
                  },
                  retryLabel: strings.playerRetry,
                  onRetry: controller.retry,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Overlay extends StatelessWidget {
  const _Overlay({required this.status, required this.message, required this.retryLabel, required this.onRetry});

  final PlayerStatus status;
  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    final animate = !MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: palette.page,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(DfxSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Semantics(
                liveRegion: true,
                child: Text(message, style: theme.textTheme.bodyLarge!.copyWith(color: palette.muted), textAlign: TextAlign.center),
              ),
              const SizedBox(height: DfxSpace.l),
              if (status == PlayerStatus.failed)
                DfxButton(label: retryLabel, onPressed: onRetry)
              else if (animate)
                SizedBox(
                  width: 120,
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    borderRadius: BorderRadius.circular(2),
                    color: DfxColors.signal,
                    backgroundColor: palette.hairline,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
