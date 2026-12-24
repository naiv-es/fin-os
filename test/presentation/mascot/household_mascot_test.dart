import 'dart:io';

import 'package:fin_os/presentation/mascot/naives_mascot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('MascotPersona.fromUserKey (tri-persona)', () {
    test('maps household / family / consolidated keys to household persona', () {
      expect(MascotPersona.fromUserKey('household'), MascotPersona.household);
      expect(MascotPersona.fromUserKey('Household'), MascotPersona.household);
      expect(MascotPersona.fromUserKey('family'), MascotPersona.household);
      expect(
        MascotPersona.fromUserKey('consolidated'),
        MascotPersona.household,
      );
    });

    test('preserves backwards compatibility for vian and marshella keys', () {
      expect(MascotPersona.fromUserKey('vian'), MascotPersona.vian);
      expect(MascotPersona.fromUserKey('me'), MascotPersona.vian);
      expect(MascotPersona.fromUserKey(''), MascotPersona.vian);
      expect(MascotPersona.fromUserKey(null), MascotPersona.vian);
      expect(MascotPersona.fromUserKey('marshella'), MascotPersona.marshella);
      expect(MascotPersona.fromUserKey('shella'), MascotPersona.marshella);
      expect(MascotPersona.fromUserKey('partner'), MascotPersona.marshella);
    });
  });

  group('Household Mascot Pack assets & runtime budget', () {
    test('all 6 WebP stickers, 7 SVGs, 3D hero, and header avatar exist', () {
      const base = 'assets/mascot/household';
      expect(File('$base/household_3d_floating.webp').existsSync(), isTrue);
      expect(File('$base/icons/household_avatar_128.png').existsSync(), isTrue);
      for (final mood in MascotMood.values) {
        expect(File('$base/mascot_${mood.slug}.svg').existsSync(), isTrue);
        if (mood != MascotMood.appIcon) {
          expect(File('$base/stickers/${mood.slug}.webp').existsSync(), isTrue);
        }
      }
      final dir = Directory(base);
      var webpBytes = 0;
      var runtimeBytes = 0;
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is! File) continue;
        final path = entity.path.replaceAll('\\', '/');
        final len = entity.lengthSync();
        if (path.endsWith('.webp')) {
          webpBytes += len;
          runtimeBytes += len;
        } else if (path.endsWith('.svg')) {
          runtimeBytes += len;
        }
      }
      expect(webpBytes, lessThan(220 * 1024));
      expect(runtimeBytes, lessThan(280 * 1024));
    });
  });

  group('Household Mascot Widgets', () {
    for (final disableAnimations in [false, true]) {
      testWidgets(
        'renders all moods, splash hero, and lens avatar (disableAnimations=$disableAnimations)',
        (tester) async {
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(disableAnimations: disableAnimations),
              child: MaterialApp(
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: Column(
                      children: [
                        const NaivesSplashHero(
                          persona: MascotPersona.household,
                          size: 160,
                        ),
                        const NaivesLensAvatar(
                          persona: MascotPersona.household,
                          size: 34,
                        ),
                        for (final mood in MascotMood.values)
                          NaivesMascot(
                            mood: mood,
                            persona: MascotPersona.household,
                            size: 48,
                            enableFloat: mood == MascotMood.overviewCalm,
                            preferLineSticker: false,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.byType(NaivesSplashHero), findsOneWidget);
          expect(find.byType(NaivesLensAvatar), findsOneWidget);
          expect(
            find.byType(NaivesMascot),
            findsNWidgets(MascotMood.values.length),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
