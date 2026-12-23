import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Japanese Washi & Sumi palette tokens from `MASTER_SPEC_V3.md` Section 3.1.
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
    required this.sageBg,
    required this.vermilion,
    required this.vermilionBg,
    required this.indigo,
    required this.indigoBg,
    required this.ochre,
    required this.ochreBg,
    required this.neutralStrip,
    required this.inputBg,
    required this.barBg,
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
  final Color sageBg;
  final Color vermilion;
  final Color vermilionBg;
  final Color indigo;
  final Color indigoBg;
  final Color ochre;
  final Color ochreBg;
  final Color neutralStrip;
  final Color inputBg;
  final Color barBg;
  final double grainOpacity;
  final bool isDark;

  static const sumiDark = NaivesColors(
    canvas: Color(0xFF111214),
    surface: Color(0xFF191B1F),
    elevated: Color(0xFF21242A),
    border: Color(0xFF282C34),
    borderStrong: Color(0xFF353B46),
    ink: Color(0xFFF2EFE9),
    ink2: Color(0xFF9A9FA9),
    ink3: Color(0xFF686D78),
    sage: Color(0xFF6EA887),
    sageBg: Color(0x246EA887),
    vermilion: Color(0xFFDF7365),
    vermilionBg: Color(0x24DF7365),
    indigo: Color(0xFF7A9CC6),
    indigoBg: Color(0x247A9CC6),
    ochre: Color(0xFFD9A65B),
    ochreBg: Color(0x26D9A65B),
    neutralStrip: Color(0xFF666B76),
    inputBg: Color(0xFF131518),
    barBg: Color(0xF0191B1F),
    grainOpacity: 0.030,
    isDark: true,
  );

  static const washiLight = NaivesColors(
    canvas: Color(0xFFF6F3EC),
    surface: Color(0xFFFFFEFA),
    elevated: Color(0xFFF1ECE1),
    border: Color(0xFFE5DFD2),
    borderStrong: Color(0xFFD4CCBC),
    ink: Color(0xFF1E2022),
    ink2: Color(0xFF63676E),
    ink3: Color(0xFF8C9098),
    sage: Color(0xFF4B8564),
    sageBg: Color(0x1F4B8564),
    vermilion: Color(0xFFC65548),
    vermilionBg: Color(0x1CC65548),
    indigo: Color(0xFF5278A6),
    indigoBg: Color(0x1F5278A6),
    ochre: Color(0xFFB88332),
    ochreBg: Color(0x21B88332),
    neutralStrip: Color(0xFF8E939B),
    inputBg: Color(0xFFF7F4ED),
    barBg: Color(0xF0FFFEFA),
    grainOpacity: 0.034,
    isDark: false,
  );

  static NaivesColors of(BuildContext context) =>
      Theme.of(context).extension<NaivesColors>() ?? sumiDark;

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
    Color? sageBg,
    Color? vermilion,
    Color? vermilionBg,
    Color? indigo,
    Color? indigoBg,
    Color? ochre,
    Color? ochreBg,
    Color? neutralStrip,
    Color? inputBg,
    Color? barBg,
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
      sageBg: sageBg ?? this.sageBg,
      vermilion: vermilion ?? this.vermilion,
      vermilionBg: vermilionBg ?? this.vermilionBg,
      indigo: indigo ?? this.indigo,
      indigoBg: indigoBg ?? this.indigoBg,
      ochre: ochre ?? this.ochre,
      ochreBg: ochreBg ?? this.ochreBg,
      neutralStrip: neutralStrip ?? this.neutralStrip,
      inputBg: inputBg ?? this.inputBg,
      barBg: barBg ?? this.barBg,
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
      sageBg: Color.lerp(sageBg, other.sageBg, t)!,
      vermilion: Color.lerp(vermilion, other.vermilion, t)!,
      vermilionBg: Color.lerp(vermilionBg, other.vermilionBg, t)!,
      indigo: Color.lerp(indigo, other.indigo, t)!,
      indigoBg: Color.lerp(indigoBg, other.indigoBg, t)!,
      ochre: Color.lerp(ochre, other.ochre, t)!,
      ochreBg: Color.lerp(ochreBg, other.ochreBg, t)!,
      neutralStrip: Color.lerp(neutralStrip, other.neutralStrip, t)!,
      inputBg: Color.lerp(inputBg, other.inputBg, t)!,
      barBg: Color.lerp(barBg, other.barBg, t)!,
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
  }) {
    final c = NaivesColors.of(context);
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? c.ink,
      letterSpacing: letterSpacing,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
  }

  static ThemeData build(NaivesColors c) {
    final brightness = c.isDark ? Brightness.dark : Brightness.light;
    final baseScheme = ColorScheme(
      brightness: brightness,
      primary: c.sage,
      onPrimary: const Color(0xFF101412),
      secondary: c.indigo,
      onSecondary: const Color(0xFF101412),
      error: c.vermilion,
      onError: Colors.white,
      surface: c.surface,
      onSurface: c.ink,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: baseScheme,
      scaffoldBackgroundColor: c.canvas,
      canvasColor: c.canvas,
      cardColor: c.surface,
      dividerColor: c.border,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.barBg,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.inputBg,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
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
        contentTextStyle: TextStyle(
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
      textTheme: TextTheme(
        // >= 16px default TextField / TextFormField font prevents iOS Safari auto-zoom.
        bodyLarge: TextStyle(color: c.ink, fontSize: 16),
        bodyMedium: TextStyle(color: c.ink, fontSize: 13),
        bodySmall: TextStyle(color: c.ink2, fontSize: 11.5),
        titleMedium: TextStyle(
          color: c.ink,
          fontSize: 15,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Cached `128x128` tileable procedural micro-felt Washi paper grain overlay.
/// Generated once per app lifecycle and composited at 2.5%–3.5% opacity inside RepaintBoundary.
class WashiPaperGrain extends StatefulWidget {
  const WashiPaperGrain({super.key, required this.child});

  final Widget child;

  static ui.Image? _cachedTile;
  static Future<ui.Image>? _loadingFuture;

  static Future<ui.Image> _ensureTile() {
    if (_cachedTile != null) return Future.value(_cachedTile!);
    return _loadingFuture ??= _generateTile();
  }

  static Future<ui.Image> _generateTile() async {
    const size = 128;
    final bytes = Uint8List(size * size * 4);
    final rng = math.Random(15122026);
    for (var i = 0; i < size * size; i++) {
      final v = rng.nextInt(256);
      final idx = i * 4;
      bytes[idx] = v;
      bytes[idx + 1] = v;
      bytes[idx + 2] = v;
      bytes[idx + 3] = 255;
    }
    final immutable = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = ui.ImageDescriptor.raw(
      immutable,
      width: size,
      height: size,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    _cachedTile = frame.image;
    immutable.dispose();
    descriptor.dispose();
    codec.dispose();
    return frame.image;
  }

  @override
  State<WashiPaperGrain> createState() => _WashiPaperGrainState();
}

class _WashiPaperGrainState extends State<WashiPaperGrain> {
  ui.Image? _tile;

  @override
  void initState() {
    super.initState();
    _tile = WashiPaperGrain._cachedTile;
    if (_tile == null) {
      WashiPaperGrain._ensureTile().then((img) {
        if (mounted) setState(() => _tile = img);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_tile != null)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _GrainPainter(
                    image: _tile!,
                    opacity: c.grainOpacity,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GrainPainter extends CustomPainter {
  _GrainPainter({required this.image, required this.opacity});

  final ui.Image image;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = ui.ImageShader(
        image,
        TileMode.repeated,
        TileMode.repeated,
        Float64List.fromList(const [
          1, 0, 0, 0,
          0, 1, 0, 0,
          0, 0, 1, 0,
          0, 0, 0, 1,
        ]),
      )
      ..color = Color.fromRGBO(255, 255, 255, opacity);
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _GrainPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.opacity != opacity;
}
