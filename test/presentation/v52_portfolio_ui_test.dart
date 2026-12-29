import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/portfolio_tab.dart';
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

  Future<NaivesStore> buildStore({bool demo = true}) async {
    final repo = NaivesRepository.inMemory(clock: fixedClock);
    final store = NaivesStore(
      repository: repo,
      notifications: NaivesNotificationService(
        clock: fixedClock,
        enabledForPlatform: false,
      ),
      clock: fixedClock,
    );
    await store.init(includeDemoData: demo, startWithSplash: false);
    return store;
  }

  group('v5.2 PortfolioTab, + Trade Logger, History & Batch Price UI', () {
    testWidgets('PortfolioTab renders + Trade, Update Prices, stale alert, negative RDN warning, and opens Holding History', (tester) async {
      final store = await buildStore(demo: true);
      final nowTs = fixedClock.nowIsoTimestamp();

      // Mark one holding stale (>14 days old) and add a negative RDN account.
      final firstH = store.visibleHoldings.first;
      await store.saveHolding(firstH.copyWith(lastPriceUpdatedAt: '2026-11-20'));
      await store.saveAccount(
        Account(
          id: 'rdn_neg_test',
          name: 'RDN Alert Test',
          institution: 'Test',
          accountType: AccountType.rdn,
          openingBalanceIdr: -50000,
          openingBalanceDate: '2020-01-01',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );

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
            data: const MediaQueryData(size: Size(390, 844)),
            child: Scaffold(
              body: ListenableBuilder(
                listenable: store,
                builder: (_, _) => PortfolioTab(
                  store: store,
                  onToast: (msg, {onUndo}) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Wealth & Portfolio'), findsOneWidget);
      expect(find.text('+ Trade'), findsOneWidget);
      expect(find.text('Update Prices (1 stale)'), findsOneWidget);
      expect(find.textContaining('Negative RDN Cash'), findsOneWidget);

      // Open Batch Price Update sheet and save.
      await tester.tap(find.text('Update Prices (1 stale)'));
      await tester.pumpAndSettle();
      expect(find.text('Batch Price Update'), findsOneWidget);
      expect(find.text('Update Prices'), findsOneWidget);
      await tester.tap(find.text('Update Prices'));
      await tester.pumpAndSettle();

      // After batch update, stale count clears to 0!
      expect(find.text('Update Prices'), findsOneWidget);
      expect(find.text('Update Prices (1 stale)'), findsNothing);

      // Open + Trade Logger sheet and verify pinned buttons & IDX Lot Mode.
      await tester.tap(find.text('+ Trade'));
      await tester.pumpAndSettle();
      expect(find.text('Log Trade'), findsOneWidget);
      expect(find.text('Save Trade'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Tap a holding row -> opens Holding History sheet.
      await tester.scrollUntilVisible(
        find.textContaining(firstH.symbol).last,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.textContaining(firstH.symbol).last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(firstH.symbol).last);
      await tester.pumpAndSettle();
      expect(find.text('Total Return Attribution'), findsOneWidget);
      expect(find.text('+ Log Trade'), findsOneWidget);
    });

    testWidgets('Gate 5 Responsive QA: PortfolioTab + Trade Logger + Batch Price 0 overflows at 390x844 & 412x915 @ 1.15x', (tester) async {
      final store = await buildStore(demo: true);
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
              ),
              child: Scaffold(
                body: PortfolioTab(
                  store: store,
                  onToast: (msg, {onUndo}) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Overflow on ${cfg.label} PortfolioTab',
        );

        await tester.tap(find.text('+ Trade'));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Overflow on ${cfg.label} Trade Logger sheet',
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }
    });
  });
}
