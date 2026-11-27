import 'package:flutter/material.dart';

import '../core/icons.dart';
import '../core/theme/tokens.dart';

enum SpeakButtonState { idle, preparing, listening, unavailable }

/// The counter's main control: a large pill with the microphone in its own circle. Listening
/// adds a Signal ring and switches the icon to stop; colour is never the only signal (the label
/// and icon change too).
class SpeakButton extends StatelessWidget {
  const SpeakButton({
    super.key,
    required this.state,
    required this.label,
    required this.onPressed,
  });

  final SpeakButtonState state;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    final listening = state == SpeakButtonState.listening;
    final unavailable = state == SpeakButtonState.unavailable;
    final enabled = onPressed != null && state != SpeakButtonState.preparing;
    final fill = unavailable ? palette.surface : (listening ? DfxColors.ink : DfxColors.signal);
    final foreground = unavailable ? palette.muted : (listening ? DfxColors.paper : DfxColors.ink);
    final icon = listening ? AppIcons.stopListening : (unavailable ? AppIcons.micOff : AppIcons.mic);
    final duration = DfxMotion.of(context, DfxMotion.medium);

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      liveRegion: true,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: duration,
        curve: DfxMotion.curve,
        padding: const EdgeInsets.all(3),
        decoration: ShapeDecoration(
          shape: StadiumBorder(
            side: BorderSide(color: listening ? DfxColors.signal : Colors.transparent, width: 3),
          ),
        ),
        child: Material(
          color: fill,
          shape: StadiumBorder(side: unavailable ? BorderSide(color: palette.hairline) : BorderSide.none),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            customBorder: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 8, end: DfxSpace.xl),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: listening ? DfxColors.signal : (unavailable ? palette.shell : DfxColors.ink.withValues(alpha: 0.08)),
                      ),
                      child: state == SpeakButtonState.preparing
                          ? Padding(
                              padding: const EdgeInsets.all(14),
                              child: CircularProgressIndicator(strokeWidth: 2, color: foreground),
                            )
                          : Icon(icon, color: listening ? DfxColors.ink : foreground),
                    ),
                    const SizedBox(width: DfxSpace.l),
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.titleMedium!.copyWith(color: foreground),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
