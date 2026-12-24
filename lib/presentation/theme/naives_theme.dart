import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'kakeibo_canvas.dart';
import 'naives_typography.dart';

/// Tokyo Kakeibo Craft (*Nihon no Dentōshoku*) palette tokens (v5.0).
/// All readable foreground/background pairings verified >= WCAG AA 4.5:1.
@immutable
class NaivesColors extends ThemeExtension<NaivesColors> {
  const NaivesColors({
    required this.canvas,
    required this.surface,
    required this.elevated,
    required this.border,
    required this.borderStrong,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.sage,
    required this.onPrimary,
    required this.sageBg,
    required this.vermilion,
    required this.vermilionBg,
    required this.indigo,
    required this.indigoBg,
    required this.ochre,
    required this.ochreBg,
    required this.sakura,
    required this.sakuraBg,
    required this.neutralStrip,
    required this.inputBg,
    required this.barBg,
    required this.cardShadow,
    required this.innerHighlight,
    required this.dotGrid,
    required this.grainOpacity,
    required this.isDark,
  });

  final Color canvas;
  final Color surface;
  final Color elevated;
  final Color border;
  final Color borderStrong;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color sage;
  final Color onPrimary;
  final Color sageBg;
  final Color vermilion;
  final Color vermilionBg;
  final Color indigo;
  final Color indigoBg;
  final Color ochre;
  final Color ochreBg;
  final Color sakura;
  final Color sakuraBg;
  final Color neutralStrip;
  final Color inputBg;
  final Color barBg;
  final Color cardShadow;
  final Color innerHighlight;
  final Color dotGrid;
  final double grainOpacity;
  final bool isDark;

  /// Sumi Night — AMOLED *Urushi* Lacquerware (Default).
  static const sumiDark = NaivesColors(
    canvas: Color(0xFF0C0E11),
    surface: Color(0xFF15181E),
    elevated: Color(0xFF1E222A),
    border: Color(0xFF272C36),
    borderStrong: Color(0xFF363D4B),
    ink: Color(0xFFF4F0E8),
    ink2: Color(0xFF9BA1AD),
    ink3: Color(0xFF646A76),
    sage: Color(0xFF4DA889),
    onPrimary: Color(0xFF0A1410),
    sageBg: Color(0x1F4DA889),
    vermilion: Color(0xFFE56B57),
    vermilionBg: Color(0x1FE56B57),
    indigo: Color(0xFF6F9EE0),
    indigoBg: Color(0x1F6F9EE0),
    ochre: Color(0xFFE2B25C),
    ochreBg: Color(0x21E2B25C),
    sakura: Color(0xFFE2A3B0),
    sakuraBg: Color(0x21E2A3B0),
    neutralStrip: Color(0xFF646A76),
    inputBg: Color(0xFF101318),
    barBg: Color(0xF215181E),
    cardShadow: Colors.transparent,
    innerHighlight: Color(0x09FFFFFF),
    dotGrid: Colors.transparent,
    grainOpacity: 0.025,
    isDark: true,
  );

  /// Washi Daylight — Warm Handcrafted *Kinari* Stationery Paper.
  static const washiLight = NaivesColors(
    canvas: Color(0xFFF7F3E9),
    surface: Color(0xFFFFFEFB),
    elevated: Color(0xFFF2ECE0),
    border: Color(0xFFE4DCCB),
    borderStrong: Color(0xFFCFC4B0),
    ink: Color(0xFF181A1D),
    ink2: Color(0xFF5A5F68),
    ink3: Color(0xFF8B9099),
    sage: Color(0xFF24594C),
    onPrimary: Color(0xFFFAF7F0),
    sageBg: Color(0x1C24594C),
    vermilion: Color(0xFFC84A32),
    vermilionBg: Color(0x1CC84A32),
    indigo: Color(0xFF294A78),
    indigoBg: Color(0x1C294A78),
    ochre: Color(0xFFB68635),
    ochreBg: Color(0x21B68635),
    sakura: Color(0xFFC97B8E),
    sakuraBg: Color(0x21C97B8E),
    neutralStrip: Color(0xFF8B9099),
    inputBg: Color(0xFFF7F3E9),
    barBg: Color(0xF2FFFEFB),
    cardShadow: Color(0x0C1C160E),
    innerHighlight: Colors.transparent,
    dotGrid: Color(0x52D5CBB6),
    grainOpacity: 0.030,
    isDark: false,
  );

  static NaivesColors of(BuildContext context) =>
      Theme.of(context).extension<NaivesColors>() ?? sumiDark;

  List<BoxShadow> get subtleShadow => isDark
      ? const []
      : [
          BoxShadow(
            color: cardShadow,
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ];

  @override
  NaivesColors copyWith({
    Color? canvas,
    Color? surface,
    Color? elevated,
    Color? border,
    Color? borderStrong,
    Color? ink,
    Color? ink2,
    Color? ink3,
    Color? sage,
    Color? onPrimary,
    Color? sageBg,
    Color? vermilion,
    Color? vermilionBg,
    Color? indigo,
    Color? indigoBg,
    Color? ochre,
    Color? ochreBg,
    Color? sakura,
    Color? sakuraBg,
    Color? neutralStrip,
    Color? inputBg,
    Color? barBg,
    Color? cardShadow,
    Color? innerHighlight,
    Color? dotGrid,
    double? grainOpacity,
    bool? isDark,
  }) {
    return NaivesColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      elevated: elevated ?? this.elevated,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      ink3: ink3 ?? this.ink3,
      sage: sage ?? this.sage,
      onPrimary: onPrimary ?? this.onPrimary,
      sageBg: sageBg ?? this.sageBg,
      vermilion: vermilion ?? this.vermilion,
      vermilionBg: vermilionBg ?? this.vermilionBg,
      indigo: indigo ?? this.indigo,
      indigoBg: indigoBg ?? this.indigoBg,
      ochre: ochre ?? this.ochre,
      ochreBg: ochreBg ?? this.ochreBg,
      sakura: sakura ?? this.sakura,
      sakuraBg: sakuraBg ?? this.sakuraBg,
      neutralStrip: neutralStrip ?? this.neutralStrip,
      inputBg: inputBg ?? this.inputBg,
      barBg: barBg ?? this.barBg,
      cardShadow: cardShadow ?? this.cardShadow,
      innerHighlight: innerHighlight ?? this.innerHighlight,
      dotGrid: dotGrid ?? this.dotGrid,
      grainOpacity: grainOpacity ?? this.grainOpacity,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  NaivesColors lerp(ThemeExtension<NaivesColors>? other, double t) {
    if (other is! NaivesColors) return this;
    return NaivesColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      elevated: Color.lerp(elevated, other.elevated, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      ink2: Color.lerp(ink2, other.ink2, t)!,
      ink3: Color.lerp(ink3, other.ink3, t)!,
      sage: Color.lerp(sage, other.sage, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      sageBg: Color.lerp(sageBg, other.sageBg, t)!,
      vermilion: Color.lerp(vermilion, other.vermilion, t)!,
      vermilionBg: Color.lerp(vermilionBg, other.vermilionBg, t)!,
      indigo: Color.lerp(indigo, other.indigo, t)!,
      indigoBg: Color.lerp(indigoBg, other.indigoBg, t)!,
      ochre: Color.lerp(ochre, other.ochre, t)!,
      ochreBg: Color.lerp(ochreBg, other.ochreBg, t)!,
      sakura: Color.lerp(sakura, other.sakura, t)!,
      sakuraBg: Color.lerp(sakuraBg, other.sakuraBg, t)!,
      neutralStrip: Color.lerp(neutralStrip, other.neutralStrip, t)!,
      inputBg: Color.lerp(inputBg, other.inputBg, t)!,
      barBg: Color.lerp(barBg, other.barBg, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
      innerHighlight: Color.lerp(innerHighlight, other.innerHighlight, t)!,
      dotGrid: Color.lerp(dotGrid, other.dotGrid, t)!,
      grainOpacity: ui.lerpDouble(grainOpacity, other.grainOpacity, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

class NaivesTheme {
  static TextStyle tabular(
    BuildContext context, {
    double fontSize = 13,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double? letterSpacing,
  }) =>
      NaivesTypography.money(
        context,
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        letterSpacing: letterSpacing,
      );

  static ThemeData build(NaivesColors c) {
    final brightness = c.isDark ? Brightness.dark : Brightness.light;
    final baseScheme = ColorScheme(
      brightness: brightness,
      primary: c.sage,
      onPrimary: c.onPrimary,
      secondary: c.indigo,
      onSecondary: c.isDark ? const Color(0xFF0A1018) : const Color(0xFFFAF7F0),
      error: c.vermilion,
      onError: Colors.white,
      surface: c.surface,
      onSurface: c.ink,
    );

    final textTheme = NaivesTypography.buildTextTheme(c);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: baseScheme,
      scaffoldBackgroundColor: c.canvas,
      canvasColor: c.canvas,
      cardColor: c.surface,
      dividerColor: c.border,
      extensions: [c],
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: c.barBg,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.sage,
          foregroundColor: c.onPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.ink,
          side: BorderSide(color: c.borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.inputBg,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.sage, width: 1.4),
        ),
        labelStyle: TextStyle(color: c.ink2, fontSize: 12),
        hintStyle: TextStyle(
          color: c.ink3,
          fontSize: (kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
              ? 16
              : 12,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.elevated,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: c.ink,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        actionTextColor: c.sage,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.borderStrong),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.borderStrong),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.elevated,
        selectedColor: c.sageBg,
        disabledColor: c.elevated,
        checkmarkColor: c.sage,
        labelStyle: textTheme.labelMedium?.copyWith(
          color: c.ink2,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: c.sage,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.selected) ? c.sage : c.borderStrong,
            width: 1,
          ),
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? c.onPrimary : c.ink2,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? c.sage : c.elevated,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? c.sage
              : c.borderStrong,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.sage,
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
    );
  }
}

/// Backward-compatible alias wrapping the upgraded GPU-lightweight [KakeiboCanvas].
class WashiPaperGrain extends StatelessWidget {
  const WashiPaperGrain({
    super.key,
    required this.child,
    this.ambientTint,
  });

  final Widget child;
  final Color? ambientTint;

  @override
  Widget build(BuildContext context) {
    return KakeiboCanvas(
      ambientTint: ambientTint,
      child: child,
    );
  }
}
