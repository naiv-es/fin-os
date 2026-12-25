import 'dart:ui' as ui;

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'naives_theme.dart';

/// Strict 3-role Tokyo Kakeibo typographic hierarchy with cached base [TextStyle]s
/// so every widget build calls lightweight `.copyWith(...)` instead of hitting
/// the `GoogleFonts` registry per frame.
/// 1. Editorial Serif (`Shippori Mincho` 600/700): brand wordmark, screen titles, hero greeting, grade stamps.
/// 2. UI Sans (`Plus Jakarta Sans` 400/500/600/700): labels, buttons, dropdowns, body copy.
/// 3. Financial Metrics (`Plus Jakarta Sans` + mandatory `FontFeature.tabularFigures()`).
class NaivesTypography {
  NaivesTypography._();

  static final Map<int, TextStyle> _serifCache = {};
  static final Map<int, TextStyle> _sansCache = {};
  static final Map<int, TextStyle> _moneyCache = {};

  static TextStyle _baseSerif(FontWeight weight) =>
      _serifCache[weight.value] ??= GoogleFonts.shipporiMincho(
        fontWeight: weight,
      );

  static TextStyle _baseSans(FontWeight weight) =>
      _sansCache[weight.value] ??= GoogleFonts.plusJakartaSans(
        fontWeight: weight,
      );

  static TextStyle _baseMoney(FontWeight weight) =>
      _moneyCache[weight.value] ??= _baseSans(weight).copyWith(
        fontFeatures: const [ui.FontFeature.tabularFigures()],
      );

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
    return _baseSerif(fontWeight).copyWith(
      fontSize: fontSize,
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
    return _baseSans(fontWeight).copyWith(
      fontSize: fontSize,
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
    return _baseMoney(fontWeight).copyWith(
      fontSize: fontSize,
      color: color ?? c.ink,
      letterSpacing: letterSpacing ?? (fontSize >= 24 ? -0.03 * fontSize : null),
    );
  }

  static TextTheme buildTextTheme(NaivesColors c) {
    final base = GoogleFonts.plusJakartaSansTextTheme();
    return base.copyWith(
      displaySmall: _baseSerif(FontWeight.w700).copyWith(
        color: c.ink,
        fontSize: 22,
        letterSpacing: -0.44,
      ),
      titleLarge: _baseSerif(FontWeight.w700).copyWith(
        color: c.ink,
        fontSize: 18,
        letterSpacing: -0.36,
      ),
      titleMedium: _baseSans(FontWeight.w700).copyWith(
        color: c.ink,
        fontSize: 14.5,
      ),
      // >= 16px default TextField / TextFormField font prevents iOS Safari auto-zoom.
      bodyLarge: _baseSans(FontWeight.w400).copyWith(
        color: c.ink,
        fontSize: 16,
      ),
      bodyMedium: _baseSans(FontWeight.w400).copyWith(
        color: c.ink,
        fontSize: 13,
      ),
      bodySmall: _baseSans(FontWeight.w400).copyWith(
        color: c.ink2,
        fontSize: 11.5,
      ),
      labelLarge: _baseSans(FontWeight.w700).copyWith(
        color: c.ink,
        fontSize: 12.5,
      ),
    );
  }
}
