import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

enum MascotPersona {
  vian,
  marshella;

  /// Resolves persona cleanly from active user/lens key ('vian' | 'marshella' | 'shella').
  static MascotPersona fromUserKey(String? key) {
    final norm = (key ?? '').trim().toLowerCase();
    if (norm.contains('marshella') || norm.contains('shella') || norm == 'partner') {
      return MascotPersona.marshella;
    }
    return MascotPersona.vian;
  }
}

enum MascotMood {
  appIcon('app_icon'),
  overviewCalm('overview_calm'),
  cashAlert('cash_alert'),
  portfolioGrow('portfolio_grow'),
  importDetective('import_detective'),
  vaultZen('vault_zen'),
  quickLog('quick_log');

  const MascotMood(this.slug);
  final String slug;
}

/// Unified dual-persona LINE-sticker mascot widget (Vian + Marshella).
/// 100% backwards-compatible: defaults to [MascotPersona.vian].
class NaivesMascot extends StatefulWidget {
  const NaivesMascot({
    super.key,
    required this.mood,
    this.persona = MascotPersona.vian,
    this.size = 64,
    this.enableFloat = false,
    this.preferLineSticker = true,
  });

  final MascotMood mood;
  final MascotPersona persona;
  final double size;
  final bool enableFloat;
  final bool preferLineSticker;

  String get _baseDir => persona == MascotPersona.marshella
      ? 'assets/mascot/marshella'
      : 'assets/mascot';

  String? get _stickerWebpPath => mood == MascotMood.appIcon
      ? null
      : '$_baseDir/stickers/${mood.slug}.webp';

  String get _svgPath => '$_baseDir/mascot_${mood.slug}.svg';

  @override
  State<NaivesMascot> createState() => _NaivesMascotState();
}

class _NaivesMascotState extends State<NaivesMascot>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  void _syncFloatTicker() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!widget.enableFloat || reduceMotion) {
      _ctrl?.stop();
      return;
    }
    _ctrl ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    if (!_ctrl!.isAnimating) {
      _ctrl!.repeat(reverse: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFloatTicker();
  }

  @override
  void didUpdateWidget(covariant NaivesMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enableFloat != widget.enableFloat) {
      _syncFloatTicker();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  Widget _buildGraphic() {
    final svgFallback = SvgPicture.asset(
      widget._svgPath,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
      semanticsLabel: 'Naives Accountant ${widget.persona.name} - ${widget.mood.slug}',
    );

    final webpPath = widget._stickerWebpPath;
    if (widget.preferLineSticker && webpPath != null) {
      return Image.asset(
        webpPath,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => svgFallback,
      );
    }
    return svgFallback;
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final graphic = _buildGraphic();
    if (_ctrl == null || !widget.enableFloat || reduceMotion) {
      return RepaintBoundary(child: graphic);
    }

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

/// Animated 3D floating Splash Hero for Vian or Marshella (GPU-composited 120Hz safe).
class NaivesSplashHero extends StatefulWidget {
  const NaivesSplashHero({
    super.key,
    this.persona = MascotPersona.vian,
    this.size = 224,
  });

  final MascotPersona persona;
  final double size;

  String get _assetPath => persona == MascotPersona.marshella
      ? 'assets/mascot/marshella/marshella_3d_floating.webp'
      : 'assets/mascot/naives_3d_floating.webp';

  @override
  State<NaivesSplashHero> createState() => _NaivesSplashHeroState();
}

class _NaivesSplashHeroState extends State<NaivesSplashHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _ctrl.stop();
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String get _svgFallbackPath => widget.persona == MascotPersona.marshella
      ? 'assets/mascot/marshella/mascot_overview_calm.svg'
      : 'assets/mascot/mascot_overview_calm.svg';

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final img = Image.asset(
      widget._assetPath,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => SvgPicture.asset(
        _svgFallbackPath,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        semanticsLabel: 'Naives Accountant ${widget.persona.name} hero',
      ),
    );
    if (reduceMotion) return RepaintBoundary(child: img);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        child: img,
        builder: (context, child) {
          final t = Curves.easeInOutSine.transform(_ctrl.value);
          return Transform.translate(
            offset: Offset(0, -6.0 * t),
            child: child,
          );
        },
      ),
    );
  }
}
