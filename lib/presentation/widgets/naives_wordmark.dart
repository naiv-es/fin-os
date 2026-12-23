import 'package:material_ui/material_ui.dart';

import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';

/// Vermilion *Hanko* chop seal badge (`16x16dp` default, customizable for Grade/Lock stamps).
class HankoSeal extends StatelessWidget {
  const HankoSeal({
    super.key,
    this.glyph = 'N',
    this.size = 16,
    this.color,
    this.background,
    this.borderWidth = 1.25,
    this.radius,
  });

  final String glyph;
  final double size;
  final Color? color;
  final Color? background;
  final double borderWidth;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final fg = color ?? c.vermilion;
    final bg = background ?? fg.withValues(alpha: 0.11);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius ?? size * 0.24),
        border: Border.all(color: fg, width: borderWidth),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: EdgeInsets.all(size * 0.08),
          child: Text(
            glyph,
            textAlign: TextAlign.center,
            style: NaivesTypography.display(
              context,
              fontSize: size * 0.62,
              fontWeight: FontWeight.w700,
              color: fg,
              letterSpacing: 0,
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }
}

/// Editorial dual-font brand lockup:
/// `naives` (`Shippori Mincho` 700) + `accountant` (`Plus Jakarta Sans` 400 muted ink) + *Hanko* seal.
class NaivesWordmark extends StatelessWidget {
  const NaivesWordmark({
    super.key,
    this.fontSize = 22,
    this.showSeal = true,
    this.sealGlyph = '印',
    this.centered = false,
  });

  final double fontSize;
  final bool showSeal;
  final String sealGlyph;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment:
          centered ? MainAxisAlignment.center : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'naives',
                  style: NaivesTypography.display(
                    context,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                    letterSpacing: -0.02 * fontSize,
                  ),
                ),
                TextSpan(
                  text: ' accountant',
                  style: NaivesTypography.uiText(
                    context,
                    fontSize: fontSize * 0.84,
                    fontWeight: FontWeight.w400,
                    color: c.ink2,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (showSeal) ...[
          const SizedBox(width: 6),
          HankoSeal(
            glyph: sealGlyph,
            size: (fontSize * 0.72).clamp(16.0, 22.0),
          ),
        ],
      ],
    );
  }
}
