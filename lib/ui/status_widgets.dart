import 'package:flutter/material.dart';

import '../core/icons.dart';
import '../core/theme/tokens.dart';

/// Shown on every surface that plays prototype signs (risk R3).
class PrototypeBadge extends StatelessWidget {
  const PrototypeBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: palette.surface,
          shape: StadiumBorder(side: BorderSide(color: palette.accentText)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DfxSpace.m, vertical: DfxSpace.xs + 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(AppIcons.warning, size: 16, color: palette.accentText),
              const SizedBox(width: DfxSpace.xs + 2),
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium!.copyWith(color: palette.accentText),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum StatusTone { info, progress, warning, error }

/// Inline, persistent status (offline, updating, error, restarting). Never a toast.
class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.tone,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final StatusTone tone;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    final Color color;
    final IconData icon;
    switch (tone) {
      case StatusTone.info:
        color = palette.muted;
        icon = AppIcons.info;
      case StatusTone.progress:
        color = palette.muted;
        icon = AppIcons.sync;
      case StatusTone.warning:
        color = palette.accentText;
        icon = AppIcons.warning;
      case StatusTone.error:
        color = palette.error;
        icon = AppIcons.warning;
    }
    final action = actionLabel;
    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(DfxRadius.inner),
          border: Border.all(color: tone == StatusTone.error ? palette.error : palette.hairline),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(DfxSpace.l, DfxSpace.s, DfxSpace.s, DfxSpace.s),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: color),
              const SizedBox(width: DfxSpace.m),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: DfxSpace.xs),
                  child: Text(message, style: theme.textTheme.bodyMedium!.copyWith(color: palette.text)),
                ),
              ),
              if (action != null && onAction != null)
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    foregroundColor: palette.accentText,
                    minimumSize: const Size(DfxTarget.min, DfxTarget.min),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(action),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small pill label (sector, "Text only", "Signing").
class TagChip extends StatelessWidget {
  const TagChip({super.key, required this.label, this.icon, this.strong = false});

  final String label;
  final IconData? icon;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    final color = strong ? palette.accentText : palette.muted;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: StadiumBorder(side: BorderSide(color: strong ? palette.accentText : palette.hairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DfxSpace.s + 2, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 14, color: color),
              const SizedBox(width: DfxSpace.xs),
            ],
            Text(label, style: Theme.of(context).textTheme.labelSmall!.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}

/// Section heading used across screens.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium!.copyWith(color: DfxPalette.of(context).muted),
      ),
    );
  }
}
