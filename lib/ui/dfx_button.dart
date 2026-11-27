import 'package:flutter/material.dart';

import '../core/theme/tokens.dart';

enum DfxButtonVariant { primary, secondary, quiet }

/// Pill button. Primary is the Signal fill with Ink text (8.8:1); secondary is outlined; quiet is
/// text only. A [trailingIcon] sits in its own circle flush with the end of the pill. Pressing
/// scales to 0.98 (instant when motion is reduced). Never smaller than 48 dp, 56 dp when [large].
class DfxButton extends StatefulWidget {
  const DfxButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = DfxButtonVariant.primary,
    this.icon,
    this.trailingIcon,
    this.loading = false,
    this.large = false,
    this.expand = false,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final DfxButtonVariant variant;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool loading;
  final bool large;
  final bool expand;
  final String? semanticLabel;

  @override
  State<DfxButton> createState() => _DfxButtonState();
}

class _DfxButtonState extends State<DfxButton> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null && !widget.loading;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DfxPalette.of(context);
    final theme = Theme.of(context);
    final Color fill;
    final Color foreground;
    final BorderSide side;
    switch (widget.variant) {
      case DfxButtonVariant.primary:
        fill = _enabled ? DfxColors.signal : palette.hairline;
        foreground = _enabled ? DfxColors.ink : palette.muted;
        side = BorderSide.none;
      case DfxButtonVariant.secondary:
        fill = Colors.transparent;
        foreground = _enabled ? palette.text : palette.muted;
        side = BorderSide(color: _enabled ? palette.quiet : palette.hairline);
      case DfxButtonVariant.quiet:
        fill = Colors.transparent;
        foreground = _enabled ? palette.accentText : palette.muted;
        side = BorderSide.none;
    }
    final height = widget.large ? DfxTarget.primary : DfxTarget.min;
    final textStyle = theme.textTheme.labelLarge!.copyWith(color: foreground);
    final trailing = widget.trailingIcon;

    Widget content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (widget.loading)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: DfxSpace.s),
            child: SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: foreground),
            ),
          )
        else if (widget.icon != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: DfxSpace.s),
            child: Icon(widget.icon, size: 20, color: foreground),
          ),
        Flexible(
          child: Text(widget.label, style: textStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        if (trailing != null) ...<Widget>[
          const SizedBox(width: DfxSpace.m),
          Container(
            width: height - 16,
            height: height - 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.variant == DfxButtonVariant.primary ? DfxColors.ink.withValues(alpha: 0.08) : palette.shell,
            ),
            child: Icon(trailing, size: 18, color: foreground),
          ),
        ],
      ],
    );

    content = Padding(
      padding: EdgeInsetsDirectional.only(
        start: widget.variant == DfxButtonVariant.quiet ? DfxSpace.m : DfxSpace.xl,
        end: trailing != null ? DfxSpace.s : (widget.variant == DfxButtonVariant.quiet ? DfxSpace.m : DfxSpace.xl),
      ),
      child: content,
    );

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.semanticLabel,
      excludeSemantics: widget.semanticLabel != null,
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1,
        duration: DfxMotion.of(context, DfxMotion.fast),
        curve: DfxMotion.curve,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height, minWidth: height),
          child: Material(
            color: fill,
            shape: StadiumBorder(side: side),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _enabled ? widget.onPressed : null,
              onHighlightChanged: _enabled ? _setPressed : null,
              customBorder: const StadiumBorder(),
              child: Center(widthFactor: widget.expand ? null : 1, child: content),
            ),
          ),
        ),
      ),
    );
  }
}
