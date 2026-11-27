import 'package:flutter/material.dart';

/// Brand palette (design doc: Design system and UI direction). Contrast ratios were checked
/// against Paper and Surface; the rules beside each value are part of the token.
abstract final class DfxColors {
  /// Text on light, 16.9:1 on Paper. Dark background.
  static const Color ink = Color(0xFF0E1116);

  /// Light page background; text colour in dark mode.
  static const Color paper = Color(0xFFF4F2ED);

  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceDark = Color(0xFF181C23);

  /// Primary fill with Ink text (8.8:1). Never text on light (1.9:1).
  static const Color signal = Color(0xFFE8A33D);

  /// Accent text and icons on light (5.3:1).
  static const Color signalDeep = Color(0xFF8A5A0B);

  static const Color muted = Color(0xFF50555E);
  static const Color mutedDark = Color(0xFFA6ABB3);

  /// Hairlines, disabled and decorative icons. Non-text only.
  static const Color quiet = Color(0xFF767C85);

  static const Color success = Color(0xFF1E6B45);
  static const Color successDark = Color(0xFF6FCF97);
  static const Color error = Color(0xFFB3261E);
  static const Color errorDark = Color(0xFFF2B8B5);
}

abstract final class DfxSpace {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

/// One radius rule: buttons are full pills; containers are [outer] outside and [inner] inside a
/// [bezel] padding; inputs are [input].
abstract final class DfxRadius {
  static const double outer = 22;
  static const double inner = 16;
  static const double bezel = 6;
  static const double input = 14;
}

/// Minimum touch targets: 48 dp, 56 dp for primary actions.
abstract final class DfxTarget {
  static const double min = 48;
  static const double primary = 56;
}

abstract final class DfxMotion {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration medium = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 360);
  static const Curve curve = Cubic(0.32, 0.72, 0, 1);

  /// [duration], or zero when the OS or the app asks for reduced motion (the app folds its own
  /// setting into MediaQuery.disableAnimations at the root).
  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// Semantic colours beyond Material's ColorScheme, resolved per brightness.
@immutable
class DfxPalette extends ThemeExtension<DfxPalette> {
  const DfxPalette({
    required this.page,
    required this.surface,
    required this.text,
    required this.muted,
    required this.quiet,
    required this.accentText,
    required this.success,
    required this.error,
    required this.shell,
    required this.hairline,
  });

  static const DfxPalette light = DfxPalette(
    page: DfxColors.paper,
    surface: DfxColors.surface,
    text: DfxColors.ink,
    muted: DfxColors.muted,
    quiet: DfxColors.quiet,
    accentText: DfxColors.signalDeep,
    success: DfxColors.success,
    error: DfxColors.error,
    shell: Color(0x0D0E1116),
    hairline: Color(0x1A0E1116),
  );

  static const DfxPalette dark = DfxPalette(
    page: DfxColors.ink,
    surface: DfxColors.surfaceDark,
    text: DfxColors.paper,
    muted: DfxColors.mutedDark,
    quiet: DfxColors.quiet,
    accentText: DfxColors.signal,
    success: DfxColors.successDark,
    error: DfxColors.errorDark,
    shell: Color(0x14F4F2ED),
    hairline: Color(0x24F4F2ED),
  );

  final Color page;
  final Color surface;
  final Color text;
  final Color muted;
  final Color quiet;

  /// Signal-family colour that is safe as text on this brightness.
  final Color accentText;
  final Color success;
  final Color error;

  /// Outer bezel shell fill.
  final Color shell;
  final Color hairline;

  static DfxPalette of(BuildContext context) =>
      Theme.of(context).extension<DfxPalette>() ?? DfxPalette.light;

  @override
  DfxPalette copyWith({
    Color? page,
    Color? surface,
    Color? text,
    Color? muted,
    Color? quiet,
    Color? accentText,
    Color? success,
    Color? error,
    Color? shell,
    Color? hairline,
  }) {
    return DfxPalette(
      page: page ?? this.page,
      surface: surface ?? this.surface,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      quiet: quiet ?? this.quiet,
      accentText: accentText ?? this.accentText,
      success: success ?? this.success,
      error: error ?? this.error,
      shell: shell ?? this.shell,
      hairline: hairline ?? this.hairline,
    );
  }

  @override
  DfxPalette lerp(ThemeExtension<DfxPalette>? other, double t) {
    if (other is! DfxPalette) return this;
    return DfxPalette(
      page: Color.lerp(page, other.page, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      quiet: Color.lerp(quiet, other.quiet, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      success: Color.lerp(success, other.success, t)!,
      error: Color.lerp(error, other.error, t)!,
      shell: Color.lerp(shell, other.shell, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
    );
  }
}
