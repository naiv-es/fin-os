import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/csv_dedupe_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/main.dart';
import 'package:fin_os/presentation/screens/naives_shell.dart';
import 'package:fin_os/presentation/screens/overview_tab.dart';
import 'package:fin_os/presentation/screens/splash_screen.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:fin_os/presentation/widgets/household_lens_switcher.dart';
import 'package:fin_os/presentation/widgets/kakeibo_pickers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );

  Future<NaivesStore> buildStore({
    bool demo = true,
    bool startWithSplash = false,
  }) async {
    final repo = NaivesRepository.inMemory(clock: fixedClock);
    final store = NaivesStore(
      repository: repo,
      notifications: NaivesNotificationService(
        clock: fixedClock,
        enabledForPlatform: false,
      ),
      clock: fixedClock,
    );
    await store.init(
      includeDemoData: demo,
      startWithSplash: startWithSplash,
    );
    return store;
  }

  Widget wrapShell(
    NaivesStore store, {
    Size size = const Size(390, 844),
    double textScale = 1.0,
    bool disableAnimations = true,
    bool dark = true,
  }) {
    return MaterialApp(
      theme: NaivesTheme.build(
        dark ? NaivesColors.sumiDark : NaivesColors.washiLight,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: NaivesShell(store: store),
      ),
    );
  }

  group('v6.0.0 Wave 1 — 2B Splash Auto-Dismiss', () {
    testWidgets(
      'auto-dismisses once after 800ms when animations are enabled',
      (tester) async {
        var calls = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: NaivesTheme.build(NaivesColors.sumiDark),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                disableAnimations: false,
              ),
              child: NaivesSplashScreen(
                onEnter: () => calls++,
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 400));
        expect(calls, 0);

        await tester.pump(const Duration(milliseconds: 450));
        expect(calls, 1);

        await tester.pump(const Duration(seconds: 2));
        expect(calls, 1);
      },
    );

    testWidgets(
      'tap anywhere dismisses immediately without double-firing on timer',
      (tester) async {
        var calls = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: NaivesTheme.build(NaivesColors.sumiDark),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                disableAnimations: false,
              ),
              child: NaivesSplashScreen(
                onEnter: () => calls++,
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 200));
        expect(calls, 0);

        await tester.tapAt(const Offset(24, 24));
        await tester.pump();
        expect(calls, 1);

        await tester.pump(const Duration(milliseconds: 1000));
        expect(calls, 1);
      },
    );

    testWidgets(
      'skips auto-dismiss when disableAnimations is true or autoDismissDelay is null',
      (tester) async {
        var reducedMotionCalls = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: NaivesTheme.build(NaivesColors.sumiDark),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                disableAnimations: true,
              ),
              child: NaivesSplashScreen(
                onEnter: () => reducedMotionCalls++,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 1500));
        expect(reducedMotionCalls, 0);

        var manualPreviewCalls = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: NaivesTheme.build(NaivesColors.sumiDark),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                disableAnimations: false,
              ),
              child: NaivesSplashScreen(
                autoDismissDelay: null,
                onEnter: () => manualPreviewCalls++,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 1500));
        expect(manualPreviewCalls, 0);
      },
    );
  });

  group('v6.0.0 Wave 1 — 1A Single Lens, Profile Hub & Global Search', () {
    testWidgets(
      'removes duplicate HouseholdLensSwitcher from Overview/Cash/Wealth while LensDropdownPill switches lenses',
      (tester) async {
        final store = await buildStore();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        });

        await tester.pumpWidget(wrapShell(store));
        await tester.pumpAndSettle();

        expect(find.byType(LensDropdownPill), findsOneWidget);
        expect(find.byType(HouseholdLensSwitcher), findsNothing);

        // Cash tab
        await tester.tap(find.text('Cash'));
        await tester.pumpAndSettle();
        expect(find.byType(HouseholdLensSwitcher), findsNothing);

        // Wealth tab
        await tester.tap(find.text('Wealth'));
        await tester.pumpAndSettle();
        expect(find.byType(HouseholdLensSwitcher), findsNothing);

        // Switch Me -> Household -> Partner -> Me via header LensDropdownPill
        await tester.tap(find.byType(LensDropdownPill));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Household').last);
        await tester.pumpAndSettle();
        expect(store.activeLens, HouseholdLens.household);

        await tester.tap(find.byType(LensDropdownPill));
        await tester.pumpAndSettle();
        await tester.tap(find.text(store.identity.partnerName).last);
        await tester.pumpAndSettle();
        expect(store.activeLens, HouseholdLens.partner);

        await tester.tap(find.byType(LensDropdownPill));
        await tester.pumpAndSettle();
        await tester.tap(find.text(store.identity.selfName).last);
        await tester.pumpAndSettle();
        expect(store.activeLens, HouseholdLens.me);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'de-clutters header into Profile Hub sheet and wires global Search button',
      (tester) async {
        final store = await buildStore();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        });

        await tester.pumpWidget(wrapShell(store));
        await tester.pumpAndSettle();

        // FX pill and theme toggle are gone from top header; Privacy & Search remain.
        expect(find.textContaining('USD '), findsNothing);
        expect(
          find.byTooltip('Toggle Sumi Dark / Washi Light'),
          findsNothing,
        );
        expect(find.byTooltip('Toggle Privacy Mask'), findsOneWidget);
        expect(find.byKey(const ValueKey('header_search_btn')), findsOneWidget);

        // Tap avatar -> opens Profile Hub sheet.
        await tester.tap(find.byKey(const ValueKey('header_avatar_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('profile_hub_sheet')), findsOneWidget);
        expect(find.text('Sync Now'), findsOneWidget);
        expect(find.text('Sync Settings'), findsOneWidget);
        expect(find.text('USD / IDR Rate'), findsOneWidget);
        expect(find.text('Appearance'), findsOneWidget);
        expect(find.text('Mascot Pack'), findsOneWidget);
        expect(find.text('Welcome Splash'), findsOneWidget);

        // Appearance toggles theme back and forth.
        expect(store.settings.isSumiDark, isTrue);
        await tester.tap(find.text('Appearance'));
        await tester.pumpAndSettle();
        expect(store.settings.isSumiDark, isFalse);
        await tester.tap(find.text('Appearance'));
        await tester.pumpAndSettle();
        expect(store.settings.isSumiDark, isTrue);

        // Welcome Splash closes hub and opens splash with auto-dismiss disabled.
        await tester.tap(find.text('Welcome Splash'));
        await tester.pumpAndSettle();
        expect(store.showSplash, isTrue);
        expect(store.splashAutoDismiss, isFalse);
        expect(find.byType(NaivesSplashScreen), findsOneWidget);

        // Dismiss splash, then verify header search jumps to Cash -> Ledger (all months).
        store.dismissSplash();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('header_search_btn')));
        await tester.pumpAndSettle();
        expect(store.tabIndex, 1);
        expect(store.cashSubIndex, 2);
        expect(store.ledgerMonthOnly, isFalse);

        expect(tester.takeException(), isNull);
      },
    );
  });

  group('v6.0.0 Wave 1 — Bottom Dock, Refresh, OCR & Rebuild Isolation', () {
    testWidgets(
      'shows Wealth label, overdue CC badge, pending capture badge, and active-tab scroll-to-top',
      (tester) async {
        final store = await buildStore();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        });

        await tester.pumpWidget(wrapShell(store));
        await tester.pumpAndSettle();

        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Cash'), findsOneWidget);
        expect(find.text('Wealth'), findsOneWidget);
        expect(find.text('Tools'), findsOneWidget);
        final dockRow =
            find.ancestor(of: find.text('Wealth'), matching: find.byType(Row));
        expect(
          find.descendant(of: dockRow.first, matching: find.text('Portfolio')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('nav_badge_cash')), findsNothing);
        // Demo seed includes pending bank captures, so ochre Tools badge starts visible.
        expect(find.byKey(const ValueKey('nav_badge_tools')), findsOneWidget);
        await tester.runAsync(() async {
          for (final p in List.of(store.activePendingCaptures)) {
            await store.dismissPendingCapture(p.id);
          }
        });
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('nav_badge_tools')), findsNothing);

        // Scroll Overview down, then tap active Overview dock slot to scroll back to 0.
        final overviewList = find.byType(ListView).first;
        await tester.drag(overviewList, const Offset(0, -400));
        await tester.pumpAndSettle();
        final scrollable = tester.state<ScrollableState>(
          find.descendant(of: overviewList, matching: find.byType(Scrollable)),
        );
        expect(scrollable.position.pixels, greaterThan(0));

        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();
        expect(scrollable.position.pixels, 0.0);

        // Update cc_bri to statementDay 5, dueDay 20 so statement closed 2026-12-05
        // and fell due 2026-12-20 (< fixedClock 2026-12-22) inside unlocked 2026-12.
        final ccBri = store.snapshot.accounts.firstWhere((a) => a.id == 'cc_bri');
        final nowTs = fixedClock.nowIsoTimestamp();
        await tester.runAsync(() async {
          await store.saveAccount(
            ccBri.copyWith(statementDay: 5, dueDay: 20, updatedAt: nowTs),
          );
          await store.saveTransaction(
            LedgerTransaction(
              id: 'tx_overdue_cc_test',
              txDate: '2026-12-03',
              txType: TxType.expense,
              accountId: 'cc_bri',
              amountIdr: 500000,
              categoryId: store.snapshot.categories.first.id,
              merchant: 'Overdue Statement Test',
              createdAt: nowTs,
              updatedAt: nowTs,
            ),
          );
        });
        await tester.pumpAndSettle();
        expect(store.computed.hasOverdueCc, isTrue);
        expect(find.byKey(const ValueKey('nav_badge_cash')), findsOneWidget);

        // Ingest a pending bank notification capture -> Tools badge appears.
        await tester.runAsync(() async {
          await store.repository.ingestNotificationAlert(
            ParsedNotificationAlert(
              sourcePackage: 'id.co.bri.brimo',
              rawTitle: 'Pembayaran QRIS Berhasil',
              rawBody: 'Rp 35.000 di Fore Coffee',
              parsedDate: '2026-12-22',
              parsedAmountIdr: 35000,
              parsedMerchant: 'Fore Coffee',
              suggestedAccountId: 'cc_bri',
              suggestedCategoryId: store.snapshot.categories.first.id,
              extractedRefNo: 'REF-V60-001',
              dedupeKey: 'v60-badge-test-001',
              isBrimoPrimaryTitle: true,
            ),
          );
          await store.reload();
        });
        await tester.pumpAndSettle();
        expect(store.activePendingCaptures, isNotEmpty);
        expect(find.byKey(const ValueKey('nav_badge_tools')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'attaches RefreshIndicator on all 4 tabs and fixes Overview OCR routing + partner guard',
      (tester) async {
        final store = await buildStore();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        });

        await tester.pumpWidget(wrapShell(store));
        await tester.pumpAndSettle();

        // RefreshIndicator present on all 4 tabs inside NaivesShell.
        expect(find.byType(RefreshIndicator), findsOneWidget);
        await tester.tap(find.text('Cash'));
        await tester.pumpAndSettle();
        expect(find.byType(RefreshIndicator), findsOneWidget);
        await tester.tap(find.text('Wealth'));
        await tester.pumpAndSettle();
        expect(find.byType(RefreshIndicator), findsOneWidget);
        await tester.tap(find.text('Tools'));
        await tester.pumpAndSettle();
        expect(find.byType(RefreshIndicator), findsOneWidget);

        // Return to Overview and verify OCR pill does NOT jump to Tools.
        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OCR'));
        await tester.pumpAndSettle();
        expect(store.tabIndex, 0);
        // Close QuickRecordSheet modal cleanly.
        await tester.runAsync(() async {
          Navigator.of(tester.element(find.byType(NaivesShell))).pop();
        });
        await tester.pumpAndSettle();

        // Direct OverviewTab check for callback invocation & read-only guard.
        var ocrCalls = 0;
        String? lastToast;
        await tester.pumpWidget(
          MaterialApp(
            theme: NaivesTheme.build(NaivesColors.sumiDark),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: OverviewTab(
                  store: store,
                  onToast: (m, {VoidCallback? onUndo}) => lastToast = m,
                  onOpenQuickRecord: ({
                    TxType presetType = TxType.expense,
                    String? targetCcId,
                  }) {},
                  onLaunchOcr: () => ocrCalls++,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('OCR'));
        await tester.pump();
        expect(ocrCalls, 1);

        store.setLens(HouseholdLens.partner);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OCR'));
        await tester.pump();
        expect(ocrCalls, 1);
        expect(lastToast, store.partnerReadOnlyMessage);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'isolates MaterialApp theme rebuilds and freezes inactive OverviewTab on ledger search',
      (tester) async {
        final store = await buildStore();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        });

        var themeNotifyCount = 0;
        void onTheme() => themeNotifyCount++;
        store.isSumiDarkNotifier.addListener(onTheme);
        addTearDown(() => store.isSumiDarkNotifier.removeListener(onTheme));

        await tester.pumpWidget(
          NaivesAccountantApp(
            storeOverride: store,
            startWithSplash: false,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(themeNotifyCount, 0);

        // Move to Cash -> Ledger so OverviewTab is mounted but inactive.
        store.setTab(1);
        store.setCashSub(2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final overviewBefore = tester.widget<OverviewTab>(
          find.byType(OverviewTab, skipOffstage: false),
        );

        // Updating ledger search (and repeating same string) must NOT fire theme notifier
        // and must NOT rebuild inactive OverviewTab.
        store.setLedgerSearch('Kopi');
        store.setLedgerSearch('Kopi');
        await tester.pump();
        expect(themeNotifyCount, 0);

        final overviewAfter = tester.widget<OverviewTab>(
          find.byType(OverviewTab, skipOffstage: false),
        );
        expect(identical(overviewBefore, overviewAfter), isTrue);

        // Switching back to Overview refreshes its widget instance.
        store.setTab(0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        final overviewReturned = tester.widget<OverviewTab>(
          find.byType(OverviewTab, skipOffstage: false),
        );
        expect(identical(overviewBefore, overviewReturned), isFalse);

        // Toggling theme DOES notify the granular theme notifier exactly once.
        await tester.runAsync(() => store.toggleTheme());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(themeNotifyCount, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('v6.0.0 Wave 1 — Responsive Multi-Viewport QA', () {
    for (final cfg in [
      (size: const Size(390, 844), dark: true, label: '390x844 Sumi Dark'),
      (size: const Size(390, 844), dark: false, label: '390x844 Washi Light'),
      (size: const Size(412, 915), dark: true, label: '412x915 Sumi Dark'),
      (size: const Size(412, 915), dark: false, label: '412x915 Washi Light'),
    ]) {
      testWidgets(
        'renders all 4 tabs and Profile Hub with 0 overflows at ${cfg.label} @ 1.15x',
        (tester) async {
          final store = await buildStore();
          if (!cfg.dark) {
            await tester.runAsync(() => store.toggleTheme());
          }
          await tester.binding.setSurfaceSize(cfg.size);
          addTearDown(() async {
            await tester.binding.setSurfaceSize(null);
            await store.repository.close();
            store.dispose();
          });

          await tester.pumpWidget(
            wrapShell(
              store,
              size: cfg.size,
              textScale: 1.15,
              disableAnimations: true,
              dark: cfg.dark,
            ),
          );
          await tester.pumpAndSettle();

          for (final label in ['Overview', 'Cash', 'Wealth', 'Tools']) {
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Overflow on $label at ${cfg.label}',
            );
          }

          await tester.tap(find.byKey(const ValueKey('header_avatar_btn')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('profile_hub_sheet')), findsOneWidget);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow on Profile Hub at ${cfg.label}',
          );
        },
      );
    }
  });
}
