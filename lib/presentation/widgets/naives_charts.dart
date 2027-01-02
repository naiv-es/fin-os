import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../theme/naives_theme.dart';

class SparklinePoint {
  const SparklinePoint({required this.label, required this.valueIdr});

  final String label;
  final int valueIdr;
}

/// 1. Net Worth Trend Sparkline with interactive touch-scrub tooltip.
class NetWorthSparklineChart extends StatefulWidget {
  const NetWorthSparklineChart({
    super.key,
    required this.points,
    required this.masked,
  });

  final List<SparklinePoint> points;
  final bool masked;

  @override
  State<NetWorthSparklineChart> createState() => _NetWorthSparklineChartState();
}

class _NetWorthSparklineChartState extends State<NetWorthSparklineChart> {
  int? _scrubIdx;

  void _updateScrub(double localX, double width) {
    if (widget.points.isEmpty || width <= 0) return;
    final ratio = (localX / width).clamp(0.0, 1.0);
    final idx = (ratio * (widget.points.length - 1)).round();
    if (idx != _scrubIdx) setState(() => _scrubIdx = idx);
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    if (widget.points.isEmpty) {
      return const SizedBox(height: 68);
    }
    final active = _scrubIdx != null && _scrubIdx! < widget.points.length
        ? widget.points[_scrubIdx!]
        : null;

    final allZero = widget.points.every((p) => p.valueIdr == 0);
    if (widget.points.length <= 1 && allZero) {
      return Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 2),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxLabelW = math.max(0.0, constraints.maxWidth - 48.0);
            return Row(
              children: [
                Expanded(child: Divider(color: c.border, height: 1)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxLabelW),
                    child: Text(
                      'Add balances or save snapshots to chart trend',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: c.ink3),
                    ),
                  ),
                ),
                Expanded(child: Divider(color: c.border, height: 1)),
              ],
            );
          },
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '${active.label}: ${IdrFormatters.formatRp(active.valueIdr, masked: widget.masked)}',
              style: NaivesTheme.tabular(
                context,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: c.sage,
              ),
            ),
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            return GestureDetector(
              onHorizontalDragStart: (d) =>
                  _updateScrub(d.localPosition.dx, constraints.maxWidth),
              onHorizontalDragUpdate: (d) =>
                  _updateScrub(d.localPosition.dx, constraints.maxWidth),
              onTapDown: (d) =>
                  _updateScrub(d.localPosition.dx, constraints.maxWidth),
              onHorizontalDragEnd: (_) => setState(() => _scrubIdx = null),
              child: RepaintBoundary(
                child: SizedBox(
                  height: 70,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _SparklinePainter(
                      points: widget.points,
                      lineColor: c.sage,
                      surfaceColor: c.surface,
                      activeIdx: _scrubIdx,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({
    required this.points,
    required this.lineColor,
    required this.surfaceColor,
    required this.activeIdx,
  });

  final List<SparklinePoint> points;
  final Color lineColor;
  final Color surfaceColor;
  final int? activeIdx;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    const padX = 8.0;
    const padY = 10.0;

    final values = points.map((p) => p.valueIdr.toDouble()).toList();
    final minVal = values.reduce(math.min) * 0.96;
    final maxVal = values.reduce(math.max) * 1.02;
    final span = math.max(1.0, maxVal - minVal);

    final coords = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final fracX = points.length == 1 ? 0.5 : i / (points.length - 1);
      final x = padX + fracX * (size.width - padX * 2);
      final normY = (values[i] - minVal) / span;
      final y = size.height - padY - normY * (size.height - padY * 2);
      coords.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(coords.first.dx, coords.first.dy);
    for (var i = 1; i < coords.length; i++) {
      linePath.lineTo(coords[i].dx, coords[i].dy);
    }

    final areaPath = Path.from(linePath)
      ..lineTo(coords.last.dx, size.height)
      ..lineTo(coords.first.dx, size.height)
      ..close();

    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.28),
          lineColor.withValues(alpha: 0.0),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(areaPath, areaPaint);

    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);

    for (var i = 0; i < coords.length; i++) {
      final isFocus = activeIdx == i || (activeIdx == null && i == coords.length - 1);
      final r = isFocus ? 4.3 : 2.6;
      canvas.drawCircle(coords[i], r, Paint()..color = surfaceColor);
      canvas.drawCircle(
        coords[i],
        r,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.activeIdx != activeIdx ||
      oldDelegate.lineColor != lineColor;
}

/// 2. Safe-to-Spend Daily Pace Bar (`% Month Elapsed` marker vs `% Core Budget Spent`).
class SafeToSpendPaceBar extends StatelessWidget {
  const SafeToSpendPaceBar({
    super.key,
    required this.spentFraction,
    required this.monthElapsedFraction,
    required this.isOnPace,
  });

  final double spentFraction;
  final double monthElapsedFraction;
  final bool isOnPace;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final fill = spentFraction.clamp(0.0, 1.0);
    final marker = monthElapsedFraction.clamp(0.02, 0.98);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 8,
            width: w,
            child: Stack(
              children: [
                Container(color: c.elevated),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  width: w * fill,
                  color: isOnPace ? c.sage : c.vermilion,
                ),
                Positioned(
                  left: (w * marker) - 1,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 2,
                    color: c.ink.withValues(alpha: 0.78),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class CashflowMonthBarData {
  const CashflowMonthBarData({
    required this.label,
    required this.incomeIdr,
    required this.expenseIdr,
    required this.investedIdr,
    this.periodYm,
    this.isCurrent = false,
  });

  final String label;
  final int incomeIdr;
  final int expenseIdr;
  final int investedIdr;
  final String? periodYm;
  final bool isCurrent;
}

/// 3. 6-Month Grouped Cashflow Bars (Income = Sage, Spending = Vermilion, Invested = Indigo)
/// with always-visible legend, column highlight, tap-to-inspect readout, and 1-tap month jump.
class CashflowSixMonthBars extends StatefulWidget {
  const CashflowSixMonthBars({
    super.key,
    required this.months,
    this.masked = false,
    this.onJumpToMonth,
  });

  final List<CashflowMonthBarData> months;
  final bool masked;
  final ValueChanged<String>? onJumpToMonth;

  @override
  State<CashflowSixMonthBars> createState() => _CashflowSixMonthBarsState();
}

class _CashflowSixMonthBarsState extends State<CashflowSixMonthBars> {
  int? _selectedIdx;

  void _handleTap(double localX, double width) {
    if (widget.months.isEmpty || width <= 0) return;
    HapticFeedback.selectionClick();
    final colW = width / widget.months.length;
    final idx = (localX / colW).floor().clamp(0, widget.months.length - 1);
    setState(() {
      _selectedIdx = _selectedIdx == idx ? null : idx;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final months = widget.months;
    final allZero = months.every(
      (m) => m.incomeIdr == 0 && m.expenseIdr == 0 && m.investedIdr == 0,
    );
    final selected = (_selectedIdx != null && _selectedIdx! < months.length)
        ? months[_selectedIdx!]
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!allZero)
          LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) =>
                    _handleTap(d.localPosition.dx, constraints.maxWidth),
                child: RepaintBoundary(
                  child: SizedBox(
                    height: 92,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _CashflowBarsPainter(
                        months: months,
                        selectedIndex: _selectedIdx,
                        sage: c.sage,
                        vermilion: c.vermilion,
                        indigo: c.indigo,
                        labelColor: c.ink2,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        if (selected != null) ...[
          const SizedBox(height: 5),
          Container(
            key: const ValueKey('cashflow_bar_readout'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: c.elevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.border),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  selected.label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: c.ink,
                  ),
                ),
                Text(
                  'In ${IdrFormatters.formatCompactRp(selected.incomeIdr, masked: widget.masked)}',
                  style: NaivesTheme.tabular(
                    context,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: c.sage,
                  ),
                ),
                Text(
                  'Out ${IdrFormatters.formatCompactRp(selected.expenseIdr, masked: widget.masked)}',
                  style: NaivesTheme.tabular(
                    context,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: c.vermilion,
                  ),
                ),
                Text(
                  'Inv ${IdrFormatters.formatCompactRp(selected.investedIdr, masked: widget.masked)}',
                  style: NaivesTheme.tabular(
                    context,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: c.indigo,
                  ),
                ),
                if (selected.periodYm != null &&
                    !selected.isCurrent &&
                    widget.onJumpToMonth != null)
                  InkWell(
                    key: const ValueKey('cashflow_bar_jump_btn'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.onJumpToMonth!(selected.periodYm!);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.sageBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: c.sage.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        'View ${selected.label} →',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: c.sage,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _BarLegendDot(color: c.sage, label: 'Income'),
              const SizedBox(width: 12),
              _BarLegendDot(color: c.vermilion, label: 'Spend'),
              const SizedBox(width: 12),
              _BarLegendDot(color: c.indigo, label: 'Invest'),
            ],
          ),
        ),
      ],
    );
  }
}

class _BarLegendDot extends StatelessWidget {
  const _BarLegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(fontSize: 10, color: c.ink3, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _CashflowBarsPainter extends CustomPainter {
  _CashflowBarsPainter({
    required this.months,
    required this.selectedIndex,
    required this.sage,
    required this.vermilion,
    required this.indigo,
    required this.labelColor,
  });

  final List<CashflowMonthBarData> months;
  final int? selectedIndex;
  final Color sage;
  final Color vermilion;
  final Color indigo;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty) return;
    var maxVal = 1.0;
    for (final m in months) {
      maxVal = math.max(maxVal, m.incomeIdr.toDouble());
      maxVal = math.max(maxVal, m.expenseIdr.toDouble());
      maxVal = math.max(maxVal, m.investedIdr.toDouble());
    }

    final colW = size.width / months.length;
    const barW = 9.0;
    const gap = 3.0;
    final chartH = size.height - 22.0;

    for (var i = 0; i < months.length; i++) {
      final m = months[i];
      final cx = i * colW + colW / 2;
      final x0 = cx - (barW * 3 + gap * 2) / 2;
      final isSelected = selectedIndex == i;
      if (isSelected) {
        final colRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(i * colW + 3, 2, math.max(0, colW - 6), size.height - 4),
          const Radius.circular(8),
        );
        canvas.drawRRect(
          colRect,
          Paint()..color = labelColor.withValues(alpha: 0.09),
        );
      }
      final alpha = selectedIndex != null
          ? (isSelected ? 1.0 : 0.50)
          : (m.isCurrent ? 1.0 : 0.72);

      void drawBar(double x, int val, Color color) {
        final h = math.max(3.0, (val / maxVal) * (chartH - 6));
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, chartH - h, barW, h),
          const Radius.circular(3),
        );
        canvas.drawRRect(rect, Paint()..color = color.withValues(alpha: alpha));
      }

      drawBar(x0, m.incomeIdr, sage);
      drawBar(x0 + barW + gap, m.expenseIdr, vermilion);
      drawBar(x0 + (barW + gap) * 2, m.investedIdr, indigo);

      final tp = TextPainter(
        text: TextSpan(
          text: m.label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: (m.isCurrent || isSelected)
                ? FontWeight.w800
                : FontWeight.w600,
            color: labelColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, size.height - 15));
    }
  }

  @override
  bool shouldRepaint(covariant _CashflowBarsPainter oldDelegate) =>
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.months != months ||
      oldDelegate.sage != sage;
}

class DonutSlice {
  const DonutSlice({
    required this.key,
    required this.label,
    required this.valueIdr,
    required this.color,
  });

  final String key;
  final String label;
  final int valueIdr;
  final Color color;
}

/// 4 & 5. Interactive Donut Chart (Category Spending & Portfolio Allocation Ring).
class InteractiveDonutChart extends StatelessWidget {
  const InteractiveDonutChart({
    super.key,
    required this.slices,
    required this.totalIdr,
    required this.masked,
    this.selectedKey,
    this.onSelect,
    this.showCompactValue = true,
  });

  final List<DonutSlice> slices;
  final int totalIdr;
  final bool masked;
  final String? selectedKey;
  final ValueChanged<String?>? onSelect;
  final bool showCompactValue;

  static const List<Color> palette = [
    Color(0xFF24594C), // Tokiwa Evergreen
    Color(0xFF294A78), // Aiiro Indigo
    Color(0xFFB68635), // Kinpaku Gold
    Color(0xFFC84A32), // Hanko Vermilion
    Color(0xFFC97B8E), // Sakura
    Color(0xFF646A76), // Sumi Slate
  ];

  static const List<Color> darkPalette = [
    Color(0xFF4DA889), // Luminous Matcha Jade
    Color(0xFF6F9EE0), // Indigo Mist
    Color(0xFFE2B25C), // Kinpaku Gold
    Color(0xFFE56B57), // Vermilion Coral
    Color(0xFFE2A3B0), // Sakura Dust
    Color(0xFF8B9099), // Nezumi
  ];

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    if (slices.isEmpty || totalIdr <= 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: Text(
            'No data for this period.',
            style: TextStyle(fontSize: 12, color: c.ink2),
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        RepaintBoundary(
          child: SizedBox(
            width: 86,
            height: 86,
            child: CustomPaint(
              painter: _DonutPainter(
                slices: slices,
                total: totalIdr,
                trackColor: c.elevated,
                selectedKey: selectedKey,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: slices.take(5).map((s) {
              final pct = ((s.valueIdr / totalIdr) * 100).round();
              final active = selectedKey == s.key;
              return InkWell(
                onTap: onSelect == null
                    ? null
                    : () => onSelect!(active ? null : s.key),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                  decoration: BoxDecoration(
                    color: active ? c.elevated : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: s.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 3,
                        child: Text(
                          s.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight:
                                active ? FontWeight.w800 : FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        flex: 4,
                        fit: FlexFit.loose,
                        child: Text(
                          showCompactValue
                              ? '${IdrFormatters.formatCompactRp(s.valueIdr, masked: masked)} ($pct%)'
                              : '$pct%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                          textAlign: TextAlign.right,
                          style: NaivesTheme.tabular(
                            context,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.slices,
    required this.total,
    required this.trackColor,
    required this.selectedKey,
  });

  final List<DonutSlice> slices;
  final int total;
  final Color trackColor;
  final String? selectedKey;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 8;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9,
    );

    var startAngle = -math.pi / 2;
    for (final s in slices) {
      final frac = s.valueIdr / total;
      final sweep = math.max(0.0, frac * math.pi * 2 - 0.035);
      final active = selectedKey == s.key;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweep,
        false,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = active ? 12 : 9
          ..strokeCap = StrokeCap.butt,
      );
      startAngle += frac * math.pi * 2;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.slices != slices || oldDelegate.selectedKey != selectedKey;
}
