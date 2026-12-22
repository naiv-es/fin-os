import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

enum MascotMood {
  appIcon('assets/mascot/mascot_app_icon.svg', null),
  overviewCalm('assets/mascot/mascot_overview_calm.svg', 'assets/mascot/stickers/overview_calm.webp'),
  cashAlert('assets/mascot/mascot_cash_alert.svg', 'assets/mascot/stickers/cash_alert.webp'),
  portfolioGrow('assets/mascot/mascot_portfolio_grow.svg', 'assets/mascot/stickers/portfolio_grow.webp'),
  importDetective('assets/mascot/mascot_import_detective.svg', 'assets/mascot/stickers/import_detective.webp'),
  vaultZen('assets/mascot/mascot_vault_zen.svg', 'assets/mascot/stickers/vault_zen.webp'),
  quickLog('assets/mascot/mascot_quick_log.svg', 'assets/mascot/stickers/quick_log.webp');

  const MascotMood(this.svgPath, this.stickerWebpPath);
  final String svgPath;
  final String? stickerWebpPath;
}

/// Tactile LINE-sticker mascot widget with optional GPU-composited floating bob (120Hz safe).
/// Uses sliced WebP LINE stickers when [preferLineSticker] is true and asset exists, falling back cleanly to SVG.
class NaivesMascot extends StatefulWidget {
  const NaivesMascot({
    super.key,
    required this.mood,
    this.size = 64,
    this.enableFloat = false,
    this.preferLineSticker = true,
  });

  final MascotMood mood;
  final double size;
  final bool enableFloat;
  final bool preferLineSticker;

  @override
  State<NaivesMascot> createState() => _NaivesMascotState();
}

class _NaivesMascotState extends State<NaivesMascot>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void initState() {
    super.initState();
    if (widget.enableFloat) {
      _ctrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2400),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_ctrl != null) {
      if (reduceMotion) {
        if (_ctrl!.isAnimating) _ctrl!.stop();
      } else {
        if (!_ctrl!.isAnimating) _ctrl!.repeat(reverse: true);
      }
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  Widget _buildGraphic() {
    final svgFallback = SvgPicture.asset(
      widget.mood.svgPath,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
      semanticsLabel: 'Naives Accountant Mascot - ${widget.mood.name}',
    );

    if (widget.preferLineSticker && widget.mood.stickerWebpPath != null) {
      return Image.asset(
        widget.mood.stickerWebpPath!,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => svgFallback,
      );
    }
    return svgFallback;
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final graphic = _buildGraphic();
    if (_ctrl == null || reduceMotion) return graphic;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl!,
        child: graphic,
        builder: (context, child) {
          final dy = Curves.easeInOutSine.transform(_ctrl!.value) * -4.0;
          return Transform.translate(offset: Offset(0, dy), child: child);
        },
      ),
    );
  }
}
