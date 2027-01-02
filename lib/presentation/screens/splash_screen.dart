import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../mascot/naives_mascot.dart';
import '../theme/kakeibo_canvas.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/naives_wordmark.dart';

/// Tokyo Kakeibo Splash Screen — floating dual-persona `NaivesSplashHero`,
/// `Shippori Mincho` wordmark + *Hanko* chop seal, italic slogan, and `52dp` Evergreen CTA.
/// Auto-dismisses gently after [autoDismissDelay] unless reduced motion is active or delay is `null`.
class NaivesSplashScreen extends StatefulWidget {
  const NaivesSplashScreen({
    super.key,
    required this.onEnter,
    this.persona = MascotPersona.vian,
    this.autoDismissDelay = const Duration(milliseconds: 800),
  });

  final VoidCallback onEnter;
  final MascotPersona persona;
  final Duration? autoDismissDelay;

  @override
  State<NaivesSplashScreen> createState() => _NaivesSplashScreenState();
}

class _NaivesSplashScreenState extends State<NaivesSplashScreen> {
  Timer? _autoTimer;
  bool _scheduled = false;
  bool _dismissed = false;

  void _enterOnce() {
    _autoTimer?.cancel();
    if (_dismissed || !mounted) return;
    _dismissed = true;
    widget.onEnter();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_scheduled && widget.autoDismissDelay != null && !reduceMotion) {
      _scheduled = true;
      _autoTimer = Timer(widget.autoDismissDelay!, _enterOnce);
    }
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final ambient =
        widget.persona == MascotPersona.marshella ? c.sakura : c.sage;
    return Scaffold(
      backgroundColor: c.canvas,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _enterOnce,
        child: KakeiboCanvas(
          ambientTint: ambient,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 236,
                      height: 236,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 192,
                            height: 192,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  ambient.withValues(alpha: 0.22),
                                  c.indigo.withValues(alpha: 0.06),
                                  Colors.transparent,
                                ],
                                stops: const [0.0, 0.56, 1.0],
                              ),
                            ),
                          ),
                          NaivesSplashHero(
                            persona: widget.persona,
                            size: 224,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    const NaivesWordmark(
                      fontSize: 27,
                      showSeal: true,
                      sealGlyph: '印',
                      centered: true,
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 276),
                      child: Text(
                        '"We are all naive about money, so we trace it."',
                        textAlign: TextAlign.center,
                        style: NaivesTypography.display(
                          context,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          fontStyle: FontStyle.italic,
                          color: c.ink2,
                          letterSpacing: 0,
                          height: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: 244,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _enterOnce,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: c.sage,
                          foregroundColor: c.onPrimary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          'Open My Books',
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: c.onPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'v6.1.0 Tokyo Kakeibo • Local-First • Zero Double-Counting • WIB',
                      textAlign: TextAlign.center,
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 10.5,
                        color: c.ink3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
