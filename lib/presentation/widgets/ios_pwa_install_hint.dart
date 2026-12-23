import 'package:material_ui/material_ui.dart';

import '../motion/naives_motion.dart';
import '../theme/naives_theme.dart';
import 'ios_safari_detector.dart';

/// Compact dismissible banner shown ONLY when opened in mobile iOS Safari browser
/// mode (outside standalone Home Screen PWA mode), guiding iPhone 16 users to
/// tap Share -> Add to Home Screen.
class IosPwaInstallHint extends StatefulWidget {
  const IosPwaInstallHint({
    super.key,
    this.forceShowForTest = false,
  });

  final bool forceShowForTest;

  @override
  State<IosPwaInstallHint> createState() => _IosPwaInstallHintState();
}

class _IosPwaInstallHintState extends State<IosPwaInstallHint> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();
    final shouldShow = widget.forceShowForTest || isMobileIosSafariBrowserMode();
    if (!shouldShow) return const SizedBox.shrink();

    final c = NaivesColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: NaivesSemanticCard(
        key: const ValueKey('ios_pwa_install_hint'),
        stripColor: c.indigo,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.indigoBg,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: c.indigo.withValues(alpha: 0.3)),
              ),
              child: Icon(
                Icons.ios_share_rounded,
                size: 16,
                color: c.indigo,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Install on iPhone',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    'Tap Share → Add to Home Screen for full-screen app mode.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: c.ink2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              key: const ValueKey('ios_pwa_install_hint_dismiss'),
              tooltip: 'Dismiss',
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _dismissed = true),
              icon: Icon(Icons.close_rounded, size: 16, color: c.ink2),
            ),
          ],
        ),
      ),
    );
  }
}
