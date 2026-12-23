import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'naives_theme.dart';

/// Tactile GPU-lightweight Tokyo Kakeibo background canvas isolated in `RepaintBoundary`.
///
/// - **Washi Daylight:** Cached `128x128` subtle *kozo* paper fiber noise (3.0% opacity)
///   layered over an ultra-fine `16dp` Japanese stationery dot-grid (`#D5CBB6` @ 32%).
/// - **Sumi Night:** Cached `128x128` matte *urushi* micro-grain (2.5% opacity) + one
///   whisper-soft top radial ambient wash (`radius: 0.9`, `8%` opacity tinted by active lens).
class KakeiboCanvas extends StatefulWidget {
  const KakeiboCanvas({
    super.key,
    required this.child,
    this.ambientTint,
  });

  final Widget child;
  final Color? ambientTint;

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
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        // Subtle organic kozo fiber streak bias + fine matte micro-grain.
        final fiber = ((y % 7 == 0 && (x + y) % 5 < 2) ? 14 : 0);
        final v = (rng.nextInt(242) + fiber).clamp(0, 255);
        final idx = (y * size + x) * 4;
        bytes[idx] = v;
        bytes[idx + 1] = v;
        bytes[idx + 2] = v;
        bytes[idx + 3] = 255;
      }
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
  State<KakeiboCanvas> createState() => _KakeiboCanvasState();
}

class _KakeiboCanvasState extends State<KakeiboCanvas> {
  ui.Image? _tile;

  @override
  void initState() {
    super.initState();
    _tile = KakeiboCanvas._cachedTile;
    if (_tile == null) {
      KakeiboCanvas._ensureTile().then((img) {
        if (mounted) setState(() => _tile = img);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final washColor = widget.ambientTint ?? c.sage;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _KakeiboBackdropPainter(
                  isDark: c.isDark,
                  baseColor: c.canvas,
                  dotGridColor: c.dotGrid,
                  ambientWash: washColor,
                  grainTile: _tile,
                  grainOpacity: c.grainOpacity,
                ),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _KakeiboBackdropPainter extends CustomPainter {
  _KakeiboBackdropPainter({
    required this.isDark,
    required this.baseColor,
    required this.dotGridColor,
    required this.ambientWash,
    required this.grainTile,
    required this.grainOpacity,
  });

  final bool isDark;
  final Color baseColor;
  final Color dotGridColor;
  final Color ambientWash;
  final ui.Image? grainTile;
  final double grainOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = baseColor);

    if (isDark) {
      // Single whisper-soft top radial ambient wash (8% opacity, radius 0.9).
      final washPaint = Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, 0),
          math.max(size.width, size.height) * 0.9,
          [
            ambientWash.withValues(alpha: 0.08),
            ambientWash.withValues(alpha: 0.0),
          ],
        );
      canvas.drawRect(rect, washPaint);
    } else if (dotGridColor.a > 0) {
      // Ultra-fine 16dp Hobonichi / Midori stationery dot-grid.
      const step = 16.0;
      final dotPaint = Paint()
        ..color = dotGridColor
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.15;
      final points = <Offset>[];
      for (var y = 8.0; y < size.height; y += step) {
        for (var x = 8.0; x < size.width; x += step) {
          points.add(Offset(x, y));
        }
      }
      if (points.isNotEmpty) {
        canvas.drawPoints(ui.PointMode.points, points, dotPaint);
      }
    }

    if (grainTile != null) {
      final grainPaint = Paint()
        ..shader = ui.ImageShader(
          grainTile!,
          TileMode.repeated,
          TileMode.repeated,
          Float64List.fromList(const [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
          ]),
        )
        ..color = Color.fromRGBO(255, 255, 255, grainOpacity);
      canvas.drawRect(rect, grainPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _KakeiboBackdropPainter old) =>
      old.isDark != isDark ||
      old.baseColor != baseColor ||
      old.dotGridColor != dotGridColor ||
      old.ambientWash != ambientWash ||
      old.grainTile != grainTile ||
      old.grainOpacity != grainOpacity;
}
