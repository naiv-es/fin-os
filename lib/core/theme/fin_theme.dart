import 'package:material_ui/material_ui.dart';

class FinColors {
  static const Color oledBg = Color(0xFF0B0F14);
  static const Color cardDark = Color(0xFF121821);
  static const Color cardRaised = Color(0xFF18202D);
  static const Color borderDark = Color(0xFF232E40);

  static const Color emerald = Color(0xFF22C55E);
  static const Color cyan = Color(0xFF38BDF8);
  static const Color amber = Color(0xFFF59E0B);
  static const Color coral = Color(0xFFFB7185);
  static const Color violet = Color(0xFFA78BFA);
  static const Color muted = Color(0xFF94A3B8);
}

class FinTextStyles {
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static TextStyle monoAmount(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color? color,
  }) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color,
        fontFeatures: tabular,
      );
}

class FinTheme {
  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: FinColors.cyan,
      secondary: FinColors.emerald,
      tertiary: FinColors.violet,
      error: FinColors.coral,
      surface: FinColors.cardDark,
      onSurface: Color(0xFFF1F5F9),
      outline: FinColors.borderDark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: FinColors.oledBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: FinColors.oledBg,
        foregroundColor: Color(0xFFF8FAFC),
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: FinColors.cardDark,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: FinColors.borderDark, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF0E131B),
        indicatorColor: FinColors.cyan.withValues(alpha: 0.16),
        height: 68,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: FinColors.cyan,
        foregroundColor: Color(0xFF05131E),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: FinColors.cardRaised,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: FinColors.borderDark),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: FinColors.borderDark),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: FinColors.cyan, width: 1.5),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: FinColors.borderDark,
        thickness: 1,
      ),
    );
  }

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: Color(0xFF0284C7),
      secondary: Color(0xFF16A34A),
      tertiary: Color(0xFF7C3AED),
      error: Color(0xFFE11D48),
      surface: Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF3F6FA),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
    );
  }
}
