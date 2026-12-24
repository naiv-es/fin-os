import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/overview_tab.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 24, 5, 0, 0),
  );

  Future<NaivesStore> buildStore() async {
    final repo = NaivesRepository.inMemory(clock: fixedClock);
    final store = NaivesStore(
      repository: repo,
      notifications: NaivesNotificationService(
        clock: fixedClock,
        enabledForPlatform: false,
      ),
      clock: fixedClock,
    );
    await store.init(includeDemoData: true, startWithSplash: false);
    return store;
  }

  group('v5.4 Overview Safe-to-Spend, Bills & Goals Managers', () {
    testWidgets('Opens Bills (Recurring Manager) and Goals (Sinking Funds) sheets from Overview and creates records cleanly', (tester) async {
      final store = await buildStore();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await store.repository.close();
        store.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: NaivesTheme.build(NaivesColors.sumiDark),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: ListenableBuilder(
                listenable: store,
                builder: (_, _) => OverviewTab(
                  store: store,
                  onToast: (msg, {onUndo}) {},
                  onOpenQuickRecord: ({
                    presetType = TxType.expense,
                    targetCcId,
                  }) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.textContaining('SAFE TO SPEND TODAY'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('SAFE TO SPEND TODAY'), findsOneWidget);

      // Open Goals manager & create a goal
      await tester.ensureVisible(find.text('Goals'));
      await tester.tap(find.text('Goals'));
      await tester.pumpAndSettle();
      expect(find.text('Sinking Funds & Goals'), findsOneWidget);
      await tester.tap(find.text('+ Goal'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Goal Name'),
        'Pajak Tahunan',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Target (Rp)'),
        '12000000',
      );
      await tester.tap(find.text('Create Goal'));
      await tester.pumpAndSettle();
      expect(
        store.visibleSavingsGoals.any((g) => g.name == 'Pajak Tahunan'),
        isTrue,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Open Bills (Recurring Rules) manager
      await tester.tap(find.text('Bills'));
      await tester.pumpAndSettle();
      expect(find.text('Recurring Rules'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('Gate 5 Responsive QA: Overview Safe-to-Spend card 0 overflows at 390x844 & 412x915 @ 1.15x', (tester) async {
      final store = await buildStore();
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await store.repository.close();
        store.dispose();
      });

      final configs = <({Size size, bool dark, String label})>[
        (size: const Size(390, 844), dark: true, label: 'iPhone 16 Sumi'),
        (size: const Size(390, 844), dark: false, label: 'iPhone 16 Washi'),
        (size: const Size(412, 915), dark: true, label: 'Xiaomi 15T Sumi'),
        (size: const Size(412, 915), dark: false, label: 'Xiaomi 15T Washi'),
      ];

      for (final cfg in configs) {
        await tester.binding.setSurfaceSize(cfg.size);
        await tester.pumpWidget(
          MaterialApp(
            theme: NaivesTheme.build(
              cfg.dark ? NaivesColors.sumiDark : NaivesColors.washiLight,
            ),
            home: MediaQuery(
              data: MediaQueryData(
                size: cfg.size,
                textScaler: const TextScaler.linear(1.15),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: OverviewTab(
                  store: store,
                  onToast: (msg, {onUndo}) {},
                  onOpenQuickRecord: ({
                    presetType = TxType.expense,
                    targetCcId,
                  }) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Overflow on ${cfg.label} OverviewTab',
        );
      }
    });
  });
}
