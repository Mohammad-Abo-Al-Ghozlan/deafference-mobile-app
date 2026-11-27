import 'package:flutter/material.dart';

import '../core/theme/tokens.dart';

/// Double-bezel container: an outer shell (radius 22, hairline, 6 px padding) holding an inner
/// core (radius 16) with its own surface. Used for the avatar stage and result cards.
class BezelCard extends StatelessWidget {
  const BezelCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.coreColor,
    this.accent,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Inner surface; defaults to the palette surface.
  final Color? coreColor;

  /// Optional tone for the shell's hairline (success, error, accent).
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.shell,
        borderRadius: BorderRadius.circular(DfxRadius.outer),
        border: Border.all(color: accent ?? palette.hairline, width: accent == null ? 1 : 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(DfxRadius.bezel),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DfxRadius.inner),
          child: ColoredBox(
            color: coreColor ?? palette.surface,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}
