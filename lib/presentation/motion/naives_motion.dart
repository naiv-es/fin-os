import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';

/// 120Hz GPU-only motion primitives (`Transform`, `Opacity` & `CustomPainter` ONLY,
/// isolated in `RepaintBoundary`, gated by `MediaQuery.maybeDisableAnimationsOf(context)`).
class NaivesMotion {
  static const Duration press = Duration(milliseconds: 80);
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration tabEnter = Duration(milliseconds: 180);
  static const Duration sheet = Duration(milliseconds: 220);
  static const Curve curve = Curves.easeOutCubic;
}

/// Tactile `80ms` subtle scale press feedback (`0.97` default, `0.95` for numpad keys)
/// paired with `HapticFeedback.selectionClick()`. Respects `disableAnimations`.
class KakeiboPressScale extends StatefulWidget {
  const KakeiboPressScale({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.scale = 0.97,
    this.enableHaptics = true,
    this.borderRadius,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool enableHaptics;
  final BorderRadius? borderRadius;

  @override
  State<KakeiboPressScale> createState() => _KakeiboPressScaleState();
}

class _KakeiboPressScaleState extends State<KakeiboPressScale> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed == v || !mounted) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null && widget.onLongPress == null) return widget.child;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final scaled = reduceMotion
        ? widget.child
        : AnimatedScale(
            scale: _pressed ? widget.scale : 1.0,
            duration: NaivesMotion.press,
            curve: NaivesMotion.curve,
            child: widget.child,
          );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _setPressed(true),
      onTapCancel: () => _setPressed(false),
      onTapUp: (_) => _setPressed(false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.enableHaptics) {
                HapticFeedback.selectionClick();
              }
              widget.onTap?.call();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _setPressed(false);
              if (widget.enableHaptics) {
                HapticFeedback.mediumImpact();
              }
              widget.onLongPress?.call();
            },
      child: scaled,
    );
  }
}

/// Smooth `180ms` tabular-nums currency tween for hero Net Worth transitions on
/// Lens (`Me | Partner | Household`) or Basis (`FIRE | Family`) switches.
/// Immediately renders plain `Text` when `masked` or `disableAnimations` is true.
class KakeiboRollingMoney extends StatelessWidget {
  const KakeiboRollingMoney({
    super.key,
    required this.valueIdr,
    required this.style,
    this.masked = false,
    this.duration = const Duration(milliseconds: 180),
  });

  final int valueIdr;
  final TextStyle style;
  final bool masked;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (masked || reduceMotion) {
      return Text(
        IdrFormatters.formatRp(valueIdr, masked: masked),
        style: style,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: valueIdr.toDouble()),
      duration: duration,
      curve: NaivesMotion.curve,
      builder: (context, animated, _) => Text(
        IdrFormatters.formatRp(animated.round()),
        style: style,
      ),
    );
  }
}

/// GPU-composited tab stage entrance (`6dp` subtle slide + fade in `180ms`).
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
              offset: Offset(0, (1.0 - t) * 6.0),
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

/// Crafted *Gofun* / *Urushi* paper card with subtle shadow (Washi),
/// top inner highlight bevel (Sumi), optional `3px` semantic strip,
/// and `80ms` tactile press scale when [onTap] is provided.
class NaivesSemanticCard extends StatelessWidget {
  const NaivesSemanticCard({
    super.key,
    required this.child,
    this.stripColor,
    this.padding = const EdgeInsets.all(15),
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
    final radius = BorderRadius.circular(borderRadius);
    final content = Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: c.subtleShadow,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: radius,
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
            if (c.isDark)
              Positioned(
                left: borderRadius * 0.7,
                right: borderRadius * 0.7,
                top: 0.75,
                child: IgnorePointer(
                  child: Container(height: 1, color: c.innerHighlight),
                ),
              ),
            if (stripColor != null)
              Positioned(
                left: 0,
                top: 12,
                bottom: 12,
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
      ),
    );

    if (onTap == null) return content;
    return KakeiboPressScale(
      onTap: onTap,
      borderRadius: radius,
      child: content,
    );
  }
}

/// Clean single paper sheet holding hairline-separated rows (eliminates card fatigue on Ledger & Holdings).
class KakeiboPaperSheet extends StatelessWidget {
  const KakeiboPaperSheet({
    super.key,
    required this.children,
    this.borderRadius = 18,
  });

  final List<Widget> children;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final radius = BorderRadius.circular(borderRadius);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: radius,
        border: Border.all(color: c.border),
        boxShadow: c.subtleShadow,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  children[i],
                  if (i < children.length - 1)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: c.border,
                      indent: 14,
                      endIndent: 14,
                    ),
                ],
              ],
            ),
            if (c.isDark)
              Positioned(
                left: borderRadius * 0.7,
                right: borderRadius * 0.7,
                top: 0.75,
                child: IgnorePointer(
                  child: Container(height: 1, color: c.innerHighlight),
                ),
              ),
          ],
        ),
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
            top: 9,
            bottom: 9,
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
                  style: NaivesTypography.uiText(
                    context,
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
                    style: NaivesTypography.money(
                      context,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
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

/// Fixed equal-width sliding segmented control (GPU-composited sliding indicator pill).
class NaivesSegmentBar extends StatelessWidget {
  const NaivesSegmentBar({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.accentColor,
    this.height = 38,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final Color? accentColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final count = labels.length;
    final clamped = selectedIndex.clamp(0, math.max(0, count - 1));
    final alignX = count <= 1 ? 0.0 : -1.0 + (2.0 * clamped / (count - 1));

    return Container(
      height: height + 6,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
        boxShadow: c.subtleShadow,
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: Alignment(alignX, 0),
            duration: reduceMotion ? Duration.zero : NaivesMotion.fast,
            curve: NaivesMotion.curve,
            child: FractionallySizedBox(
              widthFactor: count == 0 ? 1.0 : 1.0 / count,
              heightFactor: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  color: c.elevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: (accentColor ?? c.borderStrong)
                        .withValues(alpha: accentColor != null ? 0.45 : 1.0),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: List.generate(count, (i) {
              final active = i == clamped;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (active) return;
                    HapticFeedback.selectionClick();
                    onChanged(i);
                  },
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        labels[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 11.5,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? (accentColor ?? c.ink) : c.ink2,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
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
        style: NaivesTypography.uiText(
          context,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color ?? c.ink2,
        ),
      ),
    );
  }
}

/// Tactile *Hanko* ink-stamp animation fired strictly when [stamped] flips
/// from `false` to `true` (zero idle overhead, respects `disableAnimations`).
class KakeiboHankoStamp extends StatefulWidget {
  const KakeiboHankoStamp({
    super.key,
    required this.stamped,
    required this.child,
    this.duration = const Duration(milliseconds: 260),
  });

  final bool stamped;
  final Widget child;
  final Duration duration;

  @override
  State<KakeiboHankoStamp> createState() => _KakeiboHankoStampState();
}

class _KakeiboHankoStampState extends State<KakeiboHankoStamp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant KakeiboHankoStamp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.stamped && widget.stamped) {
      final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (!reduceMotion) {
        _ctrl.forward(from: 0.0);
      } else {
        _ctrl.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        child: widget.child,
        builder: (context, child) {
          if (!_ctrl.isAnimating) return child!;
          final t = _ctrl.value;
          final scaleT = Curves.easeOutBack.transform(t);
          final scale = 1.36 - (0.36 * scaleT);
          final angle = -0.08 * (1.0 - t);
          final opacity = (0.35 + 0.65 * t).clamp(0.0, 1.0);
          return Opacity(
            opacity: opacity,
            child: Transform.rotate(
              angle: angle,
              child: Transform.scale(scale: scale, child: child),
            ),
          );
        },
      ),
    );
  }
}

