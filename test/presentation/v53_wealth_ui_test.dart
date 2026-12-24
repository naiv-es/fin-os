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

  group('v5.3 Wealth 3-Sub-Tab UI, Neraca Keluarga & Fixed Assets 3-Mode CRUD', () {
    testWidgets('Switches cleanly between Balance Sheet, Investments, and Fixed Assets and creates an asset via + Fixed Asset sheet', (tester) async {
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

      // Default sub-tab = Investments (keeps v5.2 tests green!)
      expect(find.text('+ Trade'), findsOneWidget);

      // Switch to Balance Sheet (Neraca Keluarga)
      await tester.tap(find.text('Balance Sheet'));
      await tester.pumpAndSettle();
      expect(find.text('INVESTABLE NET WORTH (FIRE)'), findsOneWidget);
      expect(find.text('FIRE Safe Withdrawal Rate (SWR)'), findsOneWidget);
      expect(find.text('IPS Rebalance Hint (Next Inflow)'), findsOneWidget);

      // Toggle Full Family (SPT)
      await tester.tap(find.text('🏡 Full Family (SPT)'));
      await tester.pumpAndSettle();
      expect(find.text('TOTAL FAMILY NET WORTH (NERACA)'), findsOneWidget);

      // Switch to Fixed Assets and add an Owned asset
      await tester.tap(find.text('Fixed Assets'));
      await tester.pumpAndSettle();
      expect(find.text('NET FIXED ASSET EQUITY (SPT HARTA)'), findsOneWidget);
      await tester.tap(find.text('+ Fixed Asset'));
      await tester.pumpAndSettle();

      expect(find.text('Add Fixed Asset'), findsOneWidget);
      expect(find.text('Loan + DP'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Asset Name'),
        'MacBook Pro M4',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Purchase Price (SPT)'),
        '32000000',
      );
      await tester.tap(find.text('Create Asset'));
      await tester.pumpAndSettle();

      expect(
        store.visibleFixedAssets.any((a) => a.name == 'MacBook Pro M4'),
        isTrue,
      );
      expect(find.text('MacBook Pro M4'), findsOneWidget);
    });

    testWidgets('Gate 5 Responsive QA: Wealth Balance Sheet & Fixed Assets 0 overflows at 390x844 & 412x915 @ 1.15x', (tester) async {
      final store = await buildStore();
      await store.saveFixedAsset(
        FixedAsset(
          id: 'fa_qa_car',
          name: 'Toyota Innova Zenix Hybrid',
          assetCategory: FixedAssetCategory.vehicle,
          purchaseDate: '2025-02-01',
          purchasePriceIdr: 450000000,
          currentValueIdr: 390000000,
          depreciationRateBps: 1200,
          createdAt: fixedClock.nowIsoTimestamp(),
          updatedAt: fixedClock.nowIsoTimestamp(),
        ),
      );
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
        for (final subIdx in [0, 2]) {
          store.setWealthSub(subIdx);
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
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow on ${cfg.label} wealthSub=$subIdx',
          );
        }
      }
    });
  });
}
