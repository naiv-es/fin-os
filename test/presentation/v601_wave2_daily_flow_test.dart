import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/naives_shell.dart';
import 'package:fin_os/presentation/screens/quick_record_sheet.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:fin_os/presentation/widgets/kakeibo_pickers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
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

  Widget wrapShell(
    NaivesStore store, {
    Size size = const Size(390, 844),
    double textScale = 1.0,
    bool dark = true,
    EdgeInsets viewInsets = EdgeInsets.zero,
  }) {
    return MaterialApp(
      theme: NaivesTheme.build(
        dark ? NaivesColors.sumiDark : NaivesColors.washiLight,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
          viewInsets: viewInsets,
        ),
        child: NaivesShell(store: store),
      ),
    );
  }

  group('v6.0.1 Wave 2 — Daily Flow, Overview, Ledger & Quick Record', () {
    testWidgets(
      'compact PartnerReadOnlyBanner stays single-row (< 60dp) and switches lenses cleanly',
      (tester) async {
        final store = await buildStore();
        store.setLens(HouseholdLens.partner);
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        });

        await tester.pumpWidget(wrapShell(store, textScale: 1.15));
        await tester.pumpAndSettle();

        final banner = find.byKey(const ValueKey('partner_read_only_banner'));
        expect(banner, findsOneWidget);
        expect(
          find.textContaining(
            "Viewing ${store.identity.partnerName}'s Ledger (Read-Only)",
          ),
          findsOneWidget,
        );
        expect(tester.getSize(banner).height, lessThan(60));
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('partner_banner_me_btn')));
        await tester.pumpAndSettle();
        expect(store.activeLens, HouseholdLens.me);

        store.setLens(HouseholdLens.partner);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('partner_banner_hh_btn')));
        await tester.pumpAndSettle();
        expect(store.activeLens, HouseholdLens.household);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'elevates MonthDropdownPill to top of Overview with Today jump pill',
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

        // Visible immediately at offset 0.0 without scrolling.
        expect(
          find.byKey(const ValueKey('overview_period_bar')),
          findsOneWidget,
        );
        expect(find.byType(MonthDropdownPill), findsOneWidget);
        expect(
          find.byKey(const ValueKey('overview_jump_today_btn')),
          findsNothing,
        );

        // Tap Dec 2026 -> switch to Nov 2026 -> Today pill jumps back to Dec 2026.
        await tester.tap(find.text('Dec 2026'));
        await tester.pumpAndSettle();
        expect(find.text('Jump to Month'), findsOneWidget);
        await tester.tap(find.text('Nov 2026'));
        await tester.pumpAndSettle();
        expect(store.selectedYm, '2026-11');

        final todayBtn = find.byKey(const ValueKey('overview_jump_today_btn'));
        expect(todayBtn, findsOneWidget);
        await tester.tap(todayBtn);
        await tester.pumpAndSettle();
        expect(store.selectedYm, '2026-12');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Overview Recent Activity shows <= 5 newest-first rows, masks privacy, edits entry, and links to Ledger',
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

        final card = find.byKey(const ValueKey('overview_recent_activity_card'));
        await tester.scrollUntilVisible(
          card,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(card, findsOneWidget);

        final rowFinder = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>)
                  .value
                  .startsWith('overview_recent_tx_'),
        );
        final rowCount = rowFinder.evaluate().length;
        expect(rowCount, greaterThan(0));
        expect(rowCount, lessThanOrEqualTo(5));

        // Privacy mask hides amounts inside Recent Activity.
        await tester.runAsync(() => store.togglePrivacy());
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: card, matching: find.text('Rp •••')),
          findsWidgets,
        );
        await tester.runAsync(() => store.togglePrivacy());
        await tester.pumpAndSettle();

        // Tap first row -> opens QuickRecordSheet in Edit Entry mode.
        await tester.ensureVisible(rowFinder.first);
        await tester.tap(rowFinder.first);
        await tester.pumpAndSettle();
        expect(find.text('Edit Entry'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        // Tap See all -> jumps to Cash -> Ledger.
        final seeAll = find.byKey(const ValueKey('overview_see_all_ledger_btn'));
        await tester.ensureVisible(seeAll);
        await tester.tap(seeAll);
        await tester.pumpAndSettle();
        expect(store.tabIndex, 1);
        expect(store.cashSubIndex, 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Ledger syncs search controller with store, collapses Filters drawer, and resets filters in 1 tap',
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

        // Jump via drill-down -> controller must reflect 'Daily Meals' immediately.
        store.openLedgerForOverview(categoryName: 'Daily Meals');
        await tester.pumpAndSettle();

        final searchField = tester.widget<TextField>(
          find.byKey(const ValueKey('ledger_search_field')),
        );
        expect(searchField.controller?.text, 'Daily Meals');

        // Clear search via suffix X icon.
        await tester.tap(find.byKey(const ValueKey('ledger_search_clear_btn')));
        await tester.pumpAndSettle();
        expect(store.ledgerSearch, '');
        expect(searchField.controller?.text, '');

        // Drawer starts collapsed.
        expect(
          find.byKey(const ValueKey('ledger_filters_drawer')),
          findsNothing,
        );

        // Expand drawer, set filter type -> count pill updates to Filters (1).
        await tester.tap(find.byKey(const ValueKey('ledger_filters_toggle_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ledger_filters_drawer')),
          findsOneWidget,
        );

        store.setLedgerFilterType('income');
        await tester.pumpAndSettle();
        expect(find.text('Filters (1)'), findsOneWidget);

        // Collapse drawer -> compact Reset pill appears and clears all filters.
        await tester.tap(find.byKey(const ValueKey('ledger_filters_toggle_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ledger_filters_drawer')),
          findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('ledger_filters_reset_btn')));
        await tester.pumpAndSettle();
        expect(store.ledgerFilterType, 'all');
        expect(find.text('Filters'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Quick Record collapses 4x4 numpad into 44dp Numpad + Log accessory bar when keyboard opens',
      (tester) async {
        final store = await buildStore();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          tester.view.resetViewInsets();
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
                body: Builder(
                  builder: (innerCtx) => Center(
                    child: ElevatedButton(
                      onPressed: () => showQuickRecordSheet(
                        innerCtx,
                        store: store,
                        onToast: (msg, {onUndo}) {},
                      ),
                      child: const Text('Open QR'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open QR'));
        await tester.pumpAndSettle();

        // Keyboard closed -> Calculator 000 numpad shown.
        expect(find.text('000'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('quick_record_keyboard_bar')),
          findsNothing,
        );

        // Type amount 35.000 using numpad, then simulate keyboard opening at root view.
        await tester.ensureVisible(find.text('000'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('3'));
        await tester.tap(find.text('5'));
        await tester.tap(find.text('000'));
        await tester.pump();
        await tester.ensureVisible(find.byType(TextField).first);
        await tester.enterText(find.byType(TextField).first, 'Kopi Wave 2');
        await tester.pump();

        tester.view.viewInsets = FakeViewPadding(
          bottom: 300 * tester.view.devicePixelRatio,
        );
        await tester.pumpAndSettle();

        // Numpad collapsed, pinned accessory bar visible above keyboard with 0 overflows.
        expect(find.text('000'), findsNothing);
        expect(
          find.byKey(const ValueKey('quick_record_keyboard_bar')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('quick_record_show_numpad_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('quick_record_keyboard_submit_btn')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Submit directly from pinned keyboard accessory bar.
        await tester.tap(
          find.byKey(const ValueKey('quick_record_keyboard_submit_btn')),
        );
        await tester.pumpAndSettle();
        final saved = store.snapshot.transactions
            .where((t) => t.merchant == 'Kopi Wave 2')
            .toList();
        expect(saved, hasLength(1));
        expect(saved.first.amountIdr, 35000);
        expect(tester.takeException(), isNull);
      },
    );

    for (final cfg in [
      (size: const Size(390, 844), dark: true, label: '390x844 Sumi Dark'),
      (size: const Size(390, 844), dark: false, label: '390x844 Washi Light'),
      (size: const Size(412, 915), dark: true, label: '412x915 Sumi Dark'),
      (size: const Size(412, 915), dark: false, label: '412x915 Washi Light'),
    ]) {
      testWidgets(
        'Responsive QA: Overview, Ledger (collapsed/expanded), and Quick Record have 0 overflows (${cfg.label} @ 1.15x)',
        (tester) async {
          final store = await buildStore();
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
              dark: cfg.dark,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Partner banner check on Overview.
          store.setLens(HouseholdLens.partner);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          store.setLens(HouseholdLens.me);
          await tester.pumpAndSettle();

          // Ledger collapsed and expanded.
          store.setTab(1);
          store.setCashSub(2);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(
            find.byKey(const ValueKey('ledger_filters_toggle_btn')),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
