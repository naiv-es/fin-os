import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/csv_dedupe_engine.dart';
import 'package:fin_os/domain/merchant_suggester.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/quick_record_sheet.dart';
import 'package:fin_os/presentation/screens/tools_tab.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

LedgerTransaction _tx({
  required String id,
  required String merchant,
  String txDate = '2026-12-20',
  TxType txType = TxType.expense,
  String categoryId = 'meals',
  int amountIdr = 25000,
  String? sourceTag,
  OwnerScope scope = OwnerScope.personal,
  String? ownerUserId = 'user-vian',
  RecordVisibility visibility = RecordVisibility.shared,
  bool isUntraced = false,
  int? deletedAtMs,
}) {
  return LedgerTransaction(
    id: id,
    txDate: txDate,
    txType: txType,
    accountId: 'cash_pool_main',
    amountIdr: amountIdr,
    categoryId: categoryId,
    merchant: merchant,
    paymentSourceTag: sourceTag,
    ownerScope: scope,
    ownerUserId: ownerUserId,
    visibility: visibility,
    isUntraced: isUntraced,
    deletedAtMs: deletedAtMs,
    createdAt: '2026-12-20T09:00:00+07:00',
    updatedAt: '2026-12-20T09:00:00+07:00',
  );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 25, 5, 0, 0),
  );

  Future<NaivesStore> buildStore({bool demo = false}) async {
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

  Widget wrapThemed(
    Widget child, {
    required bool dark,
    double textScale = 1.15,
    Size size = const Size(390, 844),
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
        ),
        child: Scaffold(body: child),
      ),
    );
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    final sheetScroll = find.byType(SingleChildScrollView);
    if (sheetScroll.evaluate().isNotEmpty) {
      for (var i = 0; i < 6; i++) {
        final box = tester.renderObject(finder) as RenderBox;
        final center = box.localToGlobal(box.size.center(Offset.zero));
        if (center.dy >= 80 && center.dy <= 780) break;
        final dy = center.dy > 780 ? -180.0 : 180.0;
        await tester.drag(sheetScroll.last, Offset(0, dy));
        await tester.pumpAndSettle();
      }
    } else {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }
    await tester.tap(finder);
  }

  group('MerchantSuggester (pure Dart)', () {
    test('deduplicates casing variants, picks mixed-case canonical, and learns prefs', () {
      final index = MerchantSuggester.buildIndex(
        transactions: [
          _tx(
            id: '1',
            merchant: 'fore coffee',
            txDate: '2026-12-01',
            categoryId: 'meals',
            sourceTag: 'BCA',
            scope: OwnerScope.personal,
          ),
          _tx(
            id: '2',
            merchant: 'Fore Coffee',
            txDate: '2026-12-10',
            categoryId: 'coffee',
            sourceTag: 'GoPay',
            scope: OwnerScope.household,
          ),
          _tx(
            id: '3',
            merchant: 'FORE COFFEE',
            txDate: '2026-12-15',
            categoryId: 'coffee',
            sourceTag: 'GoPay',
            scope: OwnerScope.household,
          ),
          _tx(
            id: '4',
            merchant: '  Fore   Coffee  ',
            txDate: '2026-12-18',
            categoryId: 'coffee',
            sourceTag: 'GoPay',
            scope: OwnerScope.household,
            amountIdr: 32000,
          ),
        ],
        txType: TxType.expense,
        currentUserId: 'user-vian',
      );

      expect(index, hasLength(1));
      final s = index.single;
      expect(s.canonicalName, 'Fore Coffee');
      expect(s.usageCount, 4);
      expect(s.ownUsageCount, 4);
      expect(s.preferredCategoryId, 'coffee');
      expect(s.preferredSourceTag, 'GoPay');
      expect(s.preferredScope, OwnerScope.household);
      expect(s.lastAmountIdr, 32000);
    });

    test('ranks tiers accurately, ties by own usage/count/recency, and hides exact canonical', () {
      final index = MerchantSuggester.buildIndex(
        transactions: [
          _tx(id: 't0', merchant: 'Kopi', txDate: '2026-12-01', ownerUserId: 'user-shella'),
          _tx(id: 't1a', merchant: 'Kopi Kenangan', txDate: '2026-12-05', ownerUserId: 'user-shella'),
          _tx(id: 't1b', merchant: 'Kopi Tuku', txDate: '2026-12-02', ownerUserId: 'user-vian'),
          _tx(id: 't2', merchant: 'Warung Kopi Jaya', txDate: '2026-12-12', ownerUserId: 'user-vian'),
          _tx(id: 't3', merchant: 'Bakopiraja', txDate: '2026-12-15', ownerUserId: 'user-vian'),
          _tx(id: 't4', merchant: 'Toko Bintaro Kopi House', txDate: '2026-12-01', ownerUserId: 'user-vian'),
        ],
        txType: TxType.expense,
        currentUserId: 'user-vian',
      );

      // Exact normalized casing mismatch beats prefix, word-start, substring.
      final lower = MerchantSuggester.suggest(query: 'kopi', index: index, limit: 6);
      expect(lower.first.canonicalName, 'Kopi');
      expect(lower[1].canonicalName, 'Kopi Tuku'); // own usage beats partner prefix
      expect(lower[2].canonicalName, 'Kopi Kenangan');
      expect(lower[3].canonicalName, 'Warung Kopi Jaya'); // newer word-start
      expect(lower[4].canonicalName, 'Toko Bintaro Kopi House'); // older word-start
      expect(lower[5].canonicalName, 'Bakopiraja'); // substring

      // Exact canonical match omitted from suggest() tray.
      final exact = MerchantSuggester.suggest(query: 'Kopi', index: index, limit: 6);
      expect(exact.any((s) => s.canonicalName == 'Kopi'), isFalse);

      // Multi-token match reaches tier 4.
      final multi = MerchantSuggester.suggest(query: 'toko house', index: index, limit: 4);
      expect(multi.map((s) => s.canonicalName), contains('Toko Bintaro Kopi House'));
    });

    test('filters by mode, skips deleted/untraced/reconcile, enforces privacy, includes active recurring', () {
      final index = MerchantSuggester.buildIndex(
        transactions: [
          _tx(id: '1', merchant: 'Salary Corp', txType: TxType.income, categoryId: 'income'),
          _tx(id: '2', merchant: 'Deleted Cafe', deletedAtMs: 12345),
          _tx(id: '3', merchant: 'Untraced Mystery', isUntraced: true),
          _tx(id: '4', merchant: 'Pool Reconcile', txType: TxType.reconciliationAdj),
          _tx(
            id: '5',
            merchant: 'Shella Secret Gift',
            ownerUserId: 'user-shella',
            visibility: RecordVisibility.private,
          ),
          _tx(
            id: '6',
            merchant: 'Shella Shared Market',
            ownerUserId: 'user-shella',
            visibility: RecordVisibility.shared,
          ),
        ],
        recurringRules: const [
          RecurringRule(
            id: 'r1',
            title: 'Biznet Home',
            accountId: 'cash_pool_main',
            amountIdr: 350000,
            categoryId: 'bills',
            dayOfMonth: 10,
            isActive: true,
            ownerUserId: 'user-vian',
          ),
          RecurringRule(
            id: 'r2',
            title: 'Paused Sub',
            accountId: 'cash_pool_main',
            amountIdr: 99000,
            categoryId: 'bills',
            dayOfMonth: 15,
            isActive: false,
            ownerUserId: 'user-vian',
          ),
          RecurringRule(
            id: 'r3',
            title: 'Partner Private Sub',
            accountId: 'cash_pool_main',
            amountIdr: 50000,
            categoryId: 'bills',
            dayOfMonth: 20,
            isActive: true,
            ownerUserId: 'user-shella',
            visibility: RecordVisibility.private,
          ),
        ],
        txType: TxType.expense,
        currentUserId: 'user-vian',
      );

      final names = index.map((s) => s.canonicalName).toSet();
      expect(names, equals({'Shella Shared Market', 'Biznet Home'}));
    });
  });

  group('CsvDedupeEngine expanded Indonesian bank/e-wallet packages', () {
    final cats = const [
      CategoryItem(
        id: 'meals',
        name: 'Meals',
        emoticon: '🍽️',
        categoryGroup: CategoryGroup.expense,
      ),
      CategoryItem(
        id: 'coffee',
        name: 'Coffee',
        emoticon: '☕',
        categoryGroup: CategoryGroup.expense,
        regexPattern: 'fore|kopi',
      ),
    ];

    test('parses Jago, SeaBank, OVO, and DANA notification alerts', () {
      final cases = <(String, String, String, String)>[
        ('com.jago.digitalBanking', 'Jago', 'Pembayaran QRIS Rp 29.000 di Fore Coffee Ref JG123456', 'jago'),
        ('id.co.bankbkemobile.digitalbank', 'SeaBank', 'Transfer keluar Rp 150.000 ke Toko Buku Ref SB654321', 'seabank'),
        ('ovo.id', 'OVO', 'Transaksi berhasil Rp 45.000 di Warung Padang Ref OVO112233', 'ovo'),
        ('id.dana', 'DANA', 'Pembayaran Rp 18.000 di Alfamart Ref DN998877', 'dana'),
      ];

      for (final (pkg, title, body, expectedAcc) in cases) {
        final parsed = CsvDedupeEngine.parseNotificationAlert(
          sourcePackage: pkg,
          rawTitle: title,
          rawBody: body,
          categories: cats,
          clock: fixedClock,
        );
        expect(parsed, isNotNull, reason: 'Expected alert parsed for $pkg');
        expect(parsed!.suggestedAccountId, expectedAcc);
        expect(parsed.parsedAmountIdr, greaterThan(0));
      }
    });
  });

  group('QuickRecordSheet inline merchant auto-recommendation & auto-fill', () {
    for (final dark in [true, false]) {
      testWidgets(
        'inline tray auto-fills untouched fields without dropdown or overwriting amount (${dark ? 'Sumi' : 'Washi'})',
        (tester) async {
          final store = await buildStore(demo: false);
          await store.ensureMainCashPoolAccount();
          final pool = store.ownPoolMaster!;
          final nowTs = fixedClock.nowIsoTimestamp();

          await store.saveTransaction(
            LedgerTransaction(
              id: 'hist-fore-1',
              txDate: '2026-12-20',
              txType: TxType.expense,
              accountId: pool.id,
              amountIdr: 29000,
              categoryId: 'coffee',
              merchant: 'Fore Coffee',
              paymentSourceTag: 'GoPay',
              ownerScope: OwnerScope.household,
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
            wrapThemed(
              Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showQuickRecordSheet(
                    ctx,
                    store: store,
                    onToast: (msg, {onUndo}) {},
                  ),
                  child: const Text('Open QR'),
                ),
              ),
              dark: dark,
              textScale: 1.15,
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Open QR'));
          await tester.pumpAndSettle();

          // Enter amount first via numpad: 5 + 0 + 000 = 50000.
          await tapVisible(tester, find.text('5'));
          await tapVisible(tester, find.text('0'));
          await tapVisible(tester, find.text('000'));
          await tester.pumpAndSettle();

          // First TextField is Merchant; type prefix 'for'.
          final merchField = find.byType(TextField).first;
          await tester.ensureVisible(merchField);
          await tester.enterText(merchField, 'for');
          await tester.pumpAndSettle();

          expect(find.byKey(const ValueKey('merchant_suggestions_tray')), findsOneWidget);
          expect(find.byType(DropdownButton<String>), findsNothing);
          expect(find.textContaining('Previously used'), findsOneWidget);

          // Tap the suggestion row.
          await tapVisible(
            tester,
            find.descendant(
              of: find.byKey(const ValueKey('merchant_suggestions_tray')),
              matching: find.byType(InkWell),
            ).first,
          );
          await tester.pumpAndSettle();

          // Tray dismisses, source tag auto-filled to GoPay, amount kept at Rp 50.000.
          expect(find.byKey(const ValueKey('merchant_suggestions_tray')), findsNothing);
          expect(find.textContaining('GoPay'), findsOneWidget);
          expect(find.textContaining('50.000'), findsWidgets);

          await tapVisible(tester, find.text('Log'));
          await tester.pumpAndSettle();

          final saved = store.snapshot.transactions
              .firstWhere((t) => t.id != 'hist-fore-1');
          expect(saved.merchant, 'Fore Coffee');
          expect(saved.amountIdr, 50000);
          expect(saved.categoryId, 'coffee');
          expect(saved.paymentSourceTag, 'GoPay');
          expect(saved.ownerScope, OwnerScope.household);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('direct Log normalizes casing on create; editing preserves explicit rename', (tester) async {
      final store = await buildStore(demo: false);
      await store.ensureMainCashPoolAccount();
      final pool = store.ownPoolMaster!;
      final nowTs = fixedClock.nowIsoTimestamp();

      await store.saveTransaction(
        LedgerTransaction(
          id: 'hist-seed',
          txDate: '2026-12-19',
          txType: TxType.expense,
          accountId: pool.id,
          amountIdr: 25000,
          categoryId: 'coffee',
          merchant: 'Fore Coffee',
          paymentSourceTag: 'GoPay',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );

      LedgerTransaction? editingTarget;
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await store.repository.close();
        store.dispose();
      });

      await tester.pumpWidget(
        wrapThemed(
          Builder(
            builder: (ctx) => Column(
              children: [
                ElevatedButton(
                  onPressed: () => showQuickRecordSheet(
                    ctx,
                    store: store,
                    onToast: (msg, {onUndo}) {},
                  ),
                  child: const Text('New Entry'),
                ),
                ElevatedButton(
                  onPressed: () => showQuickRecordSheet(
                    ctx,
                    store: store,
                    editing: editingTarget,
                    onToast: (msg, {onUndo}) {},
                  ),
                  child: const Text('Edit Entry'),
                ),
              ],
            ),
          ),
          dark: true,
          textScale: 1.15,
        ),
      );
      await tester.pumpAndSettle();

      // Create: type lowercase 'fore coffee' and hit Log directly.
      await tester.tap(find.text('New Entry'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'fore coffee');
      await tapVisible(tester, find.text('2'));
      await tapVisible(tester, find.text('0'));
      await tapVisible(tester, find.text('000'));
      await tapVisible(tester, find.text('Log'));
      await tester.pumpAndSettle();

      final created = store.snapshot.transactions
          .firstWhere((t) => t.id != 'hist-seed');
      expect(created.merchant, 'Fore Coffee');
      expect(created.amountIdr, 20000);

      // Edit: explicitly rename to 'fore coffee alt' and verify it is NOT overwritten.
      editingTarget = created;
      await tester.tap(find.text('Edit Entry'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'fore coffee alt');
      await tapVisible(tester, find.text('Save'));
      await tester.pumpAndSettle();

      final updated = store.snapshot.transactions
          .firstWhere((t) => t.id == created.id);
      expect(updated.merchant, 'fore coffee alt');
      expect(tester.takeException(), isNull);
    });
  });

  group('ToolsTab Vault Auto-Capture card', () {
    testWidgets('renders status pill, expanded banks, and 2-step Android 16 controls with 0 overflows', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel('com.naives.accountant/auto_capture');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getListenerStatus':
            return {
              'declared': true,
              'granted': false,
              'captureEnabled': false,
              'queuedCount': 0,
            };
          case 'isListenerEnabled':
            return false;
          case 'drainQueuedAlerts':
            return <Map<String, dynamic>>[];
          case 'setCaptureEnabled':
            return null;
          default:
            return null;
        }
      });

      final store = await buildStore(demo: false);
      store.setToolsSub(2);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
        await tester.binding.setSurfaceSize(null);
        await store.repository.close();
        store.dispose();
      });

      await tester.pumpWidget(
        wrapThemed(
          ListenableBuilder(
            listenable: store,
            builder: (ctx, _) => ToolsTab(
              store: store,
              onToast: (msg, {onUndo}) {},
              onOpenQuickRecord: ({TxType presetType = TxType.expense}) {},
            ),
          ),
          dark: true,
          textScale: 1.15,
        ),
      );
      await tester.pumpAndSettle();

      final pill = find.byKey(const ValueKey('auto_capture_status_pill'));
      await tester.scrollUntilVisible(
        pill,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(pill, findsOneWidget);
      expect(find.text('Permission Needed'), findsOneWidget);
      expect(find.textContaining('Jago, SeaBank'), findsOneWidget);
      expect(find.textContaining('OVO, DANA'), findsOneWidget);

      await tapVisible(tester, find.text('Opt-In Bank Notification Listener'));
      await tester.pumpAndSettle();

      expect(find.text('1. Allow Restricted (A16)'), findsOneWidget);
      expect(find.text('2. Notification Access'), findsOneWidget);
      expect(find.text('Check Status'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
