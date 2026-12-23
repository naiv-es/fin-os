import 'dart:ui' as ui;

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'naives_theme.dart';

/// Strict 3-role Tokyo Kakeibo typographic hierarchy:
/// 1. Editorial Serif (`Shippori Mincho` 600/700): brand wordmark, screen titles, hero greeting, grade stamps.
/// 2. UI Sans (`Plus Jakarta Sans` 400/500/600/700): labels, buttons, dropdowns, body copy.
/// 3. Financial Metrics (`Plus Jakarta Sans` + mandatory `FontFeature.tabularFigures()`).
class NaivesTypography {
  NaivesTypography._();

  static TextStyle display(
    BuildContext context, {
    double fontSize = 18,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
  }) {
    final c = NaivesColors.of(context);
    return GoogleFonts.shipporiMincho(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? c.ink,
      letterSpacing: letterSpacing ?? (-0.02 * fontSize),
      height: height,
      fontStyle: fontStyle,
    );
  }

  static TextStyle uiText(
    BuildContext context, {
    double fontSize = 12.5,
    FontWeight fontWeight = FontWeight.w500,
    Color? color,
    double? letterSpacing,
    double? height,
    FontStyle? fontStyle,
  }) {
    final c = NaivesColors.of(context);
    return GoogleFonts.plusJakartaSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? c.ink,
      letterSpacing: letterSpacing,
      height: height,
      fontStyle: fontStyle,
    );
  }

  static TextStyle money(
    BuildContext context, {
    double fontSize = 13.5,
    FontWeight fontWeight = FontWeight.w600,
    Color? color,
    double? letterSpacing,
  }) {
    final c = NaivesColors.of(context);
    return GoogleFonts.plusJakartaSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? c.ink,
      letterSpacing: letterSpacing ?? (fontSize >= 24 ? -0.03 * fontSize : null),
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
  }

  static TextTheme buildTextTheme(NaivesColors c) {
    final base = GoogleFonts.plusJakartaSansTextTheme();
    return base.copyWith(
      displaySmall: GoogleFonts.shipporiMincho(
        color: c.ink,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.44,
      ),
      titleLarge: GoogleFonts.shipporiMincho(
        color: c.ink,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.36,
      ),
      titleMedium: GoogleFonts.plusJakartaSans(
        color: c.ink,
        fontSize: 14.5,
        fontWeight: FontWeight.w700,
      ),
      // >= 16px default TextField / TextFormField font prevents iOS Safari auto-zoom.
      bodyLarge: GoogleFonts.plusJakartaSans(color: c.ink, fontSize: 16),
      bodyMedium: GoogleFonts.plusJakartaSans(color: c.ink, fontSize: 13),
      bodySmall: GoogleFonts.plusJakartaSans(color: c.ink2, fontSize: 11.5),
      labelLarge: GoogleFonts.plusJakartaSans(
        color: c.ink,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}
