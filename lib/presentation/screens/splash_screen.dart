import 'package:material_ui/material_ui.dart';

import '../motion/naives_motion.dart';
import '../theme/naives_theme.dart';

/// Animated Splash Screen featuring `assets/mascot/naives_3d_floating.webp`
/// with gentle ±6dp GPU-composited sine float.
class NaivesSplashScreen extends StatelessWidget {
  const NaivesSplashScreen({super.key, required this.onEnter});

  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Scaffold(
      backgroundColor: c.canvas,
      body: WashiPaperGrain(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 230,
                    height: 230,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 184,
                          height: 184,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                c.sage.withValues(alpha: 0.24),
                                c.indigo.withValues(alpha: 0.08),
                                Colors.transparent,
                              ],
                              stops: const [0.0, 0.55, 1.0],
                            ),
                          ),
                        ),
                        NaivesFloatHero(
                          amplitude: 6.0,
                          child: Image.asset(
                            'assets/mascot/naives_3d_floating.webp',
                            width: 218,
                            height: 218,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, _, _) => Icon(
                              Icons.account_balance_wallet_rounded,
                              size: 96,
                              color: c.sage,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'naives accountant',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 270),
                    child: Text(
                      '"We are all naive about money, so we trace it."',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontStyle: FontStyle.italic,
                        color: c.ink2,
                        height: 1.45,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: 240,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: onEnter,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.sage,
                        foregroundColor: const Color(0xFF101412),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      child: const Text(
                        'Open My Books',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'v3.0 Verified Local-First • Zero Double-Counting • WIB',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 10.5, color: c.ink3),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
