import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/naives_theme.dart';

/// 120Hz GPU-only motion primitives (`Transform` & `Opacity` ONLY, 140–240ms `Curves.easeOutCubic`,
/// isolated in `RepaintBoundary`, gated by `MediaQuery.maybeDisableAnimationsOf(context)`).
class NaivesMotion {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration tabEnter = Duration(milliseconds: 190);
  static const Duration sheet = Duration(milliseconds: 220);
  static const Curve curve = Curves.easeOutCubic;
}

/// GPU-composited tab stage entrance (translateY 7dp + fade in 190ms).
class NaivesTabStage extends StatefulWidget {
  const NaivesTabStage({super.key, required this.child});

  final Widget child;

  @override
  State<NaivesTabStage> createState() => _NaivesTabStageState();
}

class _NaivesTabStageState extends State<NaivesTabStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: NaivesMotion.tabEnter)
      ..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) return widget.child;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        child: widget.child,
        builder: (context, child) {
          final t = NaivesMotion.curve.transform(_ctrl.value);
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, (1.0 - t) * 7.0),
              child: child,
            ),
          );
        },
      ),
    );
  }
}

/// Gentle ±6dp sine float for the 3D diagonal Splash Hero WebP.
class NaivesFloatHero extends StatefulWidget {
  const NaivesFloatHero({
    super.key,
    required this.child,
    this.amplitude = 6.0,
  });

  final Widget child;
  final double amplitude;

  @override
  State<NaivesFloatHero> createState() => _NaivesFloatHeroState();
}

class _NaivesFloatHeroState extends State<NaivesFloatHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      if (_ctrl.isAnimating) _ctrl.stop();
    } else {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) return widget.child;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        child: widget.child,
        builder: (context, child) {
          final rad = _ctrl.value * math.pi * 2;
          final dy = math.sin(rad) * -widget.amplitude;
          final rot = math.sin(rad) * 0.014;
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.rotate(angle: rot, child: child),
          );
        },
      ),
    );
  }
}

/// Surface card with optional 3px left-edge semantic strip (Sage / Vermilion / Indigo / Ochre / Neutral).
class NaivesSemanticCard extends StatelessWidget {
  const NaivesSemanticCard({
    super.key,
    required this.child,
    this.stripColor,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.borderRadius = 18,
  });

  final Widget child;
  final Color? stripColor;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final content = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Stack(
        children: [
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(color: c.border),
            ),
            padding: stripColor != null
                ? padding.add(const EdgeInsets.only(left: 4))
                : padding,
            child: Material(
              type: MaterialType.transparency,
              child: child,
            ),
          ),
          if (stripColor != null)
            Positioned(
              left: 0,
              top: 10,
              bottom: 10,
              child: Container(
                width: 3,
                decoration: BoxDecoration(
                  color: stripColor,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(3),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: content,
      ),
    );
  }
}

/// Compact KPI tile with 3px left semantic bar and tabular numeric value.
class NaivesKpiBox extends StatelessWidget {
  const NaivesKpiBox({
    super.key,
    required this.label,
    required this.value,
    required this.stripColor,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color stripColor;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: c.border),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 8,
            bottom: 8,
            child: Container(
              width: 3,
              decoration: BoxDecoration(
                color: stripColor,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: c.ink2,
                  ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: NaivesTheme.tabular(
                      context,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: valueColor ?? c.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Smooth segmented switcher matching the prototype's 3-col and 4-col controls.
class NaivesSegmentBar extends StatelessWidget {
  const NaivesSegmentBar({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: List.generate(labels.length, (i) {
          final active = i == selectedIndex;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: NaivesMotion.fast,
                curve: NaivesMotion.curve,
                height: 36,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: active ? c.elevated : Colors.transparent,
                  borderRadius: BorderRadius.circular(11),
                  border: active ? Border.all(color: c.borderStrong) : null,
                ),
                child: Text(
                  labels[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: active ? c.ink : c.ink2,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Compact pill badge used across rows and status headers.
class NaivesPill extends StatelessWidget {
  const NaivesPill({
    super.key,
    required this.text,
    this.color,
    this.background,
  });

  final String text;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
      decoration: BoxDecoration(
        color: background ?? c.elevated,
        borderRadius: BorderRadius.circular(6),
        border: background == null ? Border.all(color: c.border) : null,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color ?? c.ink2,
        ),
      ),
    );
  }
}
