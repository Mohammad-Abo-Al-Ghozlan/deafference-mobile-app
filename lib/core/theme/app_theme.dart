import 'package:flutter/material.dart';

import 'tokens.dart';

const String kLatinFamily = 'Geist';
const String kArabicFamily = 'IBMPlexSansArabic';

/// Type scale: display 34/40, title 22/28, body 17/24, label 15/20, caption 13/18, and visitor
/// captions 40/48. Arabic text never gets letter spacing: it breaks the joining of letters.
abstract final class DfxType {
  static TextStyle _style(double size, double line, FontWeight weight, Color color, bool arabic, {double tracking = 0}) {
    return TextStyle(
      fontFamily: arabic ? kArabicFamily : kLatinFamily,
      fontFamilyFallback: arabic ? const <String>[kLatinFamily] : const <String>[kArabicFamily],
      fontSize: size,
      height: line / size,
      fontWeight: weight,
      letterSpacing: arabic ? 0 : tracking,
      color: color,
    );
  }

  static TextTheme textTheme(Color text, {required bool arabic}) {
    return TextTheme(
      displayMedium: _style(40, 48, FontWeight.w600, text, arabic, tracking: -0.6),
      headlineMedium: _style(34, 40, FontWeight.w600, text, arabic, tracking: -0.5),
      titleLarge: _style(22, 28, FontWeight.w600, text, arabic, tracking: -0.2),
      titleMedium: _style(17, 24, FontWeight.w600, text, arabic),
      bodyLarge: _style(17, 24, FontWeight.w400, text, arabic),
      bodyMedium: _style(15, 20, FontWeight.w400, text, arabic),
      bodySmall: _style(13, 18, FontWeight.w400, text, arabic),
      labelLarge: _style(15, 20, FontWeight.w500, text, arabic),
      labelMedium: _style(13, 18, FontWeight.w500, text, arabic, tracking: 0.1),
      labelSmall: _style(12, 16, FontWeight.w500, text, arabic, tracking: 0.2),
    );
  }
}

ThemeData buildTheme({required Brightness brightness, required bool arabic}) {
  final dark = brightness == Brightness.dark;
  final palette = dark ? DfxPalette.dark : DfxPalette.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: DfxColors.signal,
    onPrimary: DfxColors.ink,
    primaryContainer: DfxColors.signal,
    onPrimaryContainer: DfxColors.ink,
    secondary: palette.accentText,
    onSecondary: dark ? DfxColors.ink : DfxColors.surface,
    secondaryContainer: DfxColors.signal,
    onSecondaryContainer: DfxColors.ink,
    error: palette.error,
    onError: dark ? DfxColors.ink : DfxColors.surface,
    surface: palette.surface,
    onSurface: palette.text,
    onSurfaceVariant: palette.muted,
    surfaceContainerLowest: palette.surface,
    surfaceContainerLow: palette.surface,
    surfaceContainer: palette.surface,
    surfaceContainerHigh: palette.surface,
    surfaceContainerHighest: palette.page,
    outline: palette.quiet,
    outlineVariant: palette.hairline,
    inverseSurface: palette.text,
    onInverseSurface: palette.page,
  );
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.page,
    canvasColor: palette.page,
    fontFamily: arabic ? kArabicFamily : kLatinFamily,
    textTheme: DfxType.textTheme(palette.text, arabic: arabic),
    splashFactory: InkRipple.splashFactory,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    extensions: <ThemeExtension<dynamic>>[palette],
  );
}
