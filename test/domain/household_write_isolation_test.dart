import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/sync_rules.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/naives_shell.dart';
import 'package:fin_os/presentation/screens/overview_tab.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  const vianId = 'user-vian-1';
  const shellaId = 'user-shella-2';
  const hhId = 'hh-family-1';
  const nowTs = '2026-12-25T09:00:00+07:00';
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 25, 2, 0, 0),
  );

  Future<NaivesStore> buildTwoUserStore({
    required String signedInUserId,
    required String selfName,
    required String partnerName,
  }) async {
    final repo = NaivesRepository.inMemory(clock: fixedClock);
    await repo.init();
    await repo.loadOrSeed(includeDemoData: false);

    // Seed two owners inside one shared household directly at repository layer.
    await repo.upsertAccount(
      const Account(
        id: 'vian_bca',
        name: 'BCA Vian',
        institution: 'BCA',
        accountType: AccountType.bank,
        openingBalanceIdr: 10000000,
        openingBalanceDate: '2026-12-01',
        createdAt: nowTs,
        updatedAt: nowTs,
        householdId: hhId,
        ownerUserId: vianId,
        createdByUserId: vianId,
        createdByName: 'Vian',
      ),
    );
    await repo.upsertAccount(
      const Account(
        id: 'shella_mandiri',
        name: 'Mandiri Shella',
        institution: 'Mandiri',
        accountType: AccountType.bank,
        openingBalanceIdr: 8000000,
        openingBalanceDate: '2026-12-01',
        createdAt: nowTs,
        updatedAt: nowTs,
        householdId: hhId,
        ownerUserId: shellaId,
        createdByUserId: shellaId,
        createdByName: 'Shella',
      ),
    );
    await repo.upsertAccount(
      const Account(
        id: 'shella_cc',
        name: 'KK Shella',
        institution: 'BCA',
        accountType: AccountType.cc,
        openingBalanceIdr: 0,
        openingBalanceDate: '2026-12-01',
        creditLimitIdr: 15000000,
        statementDay: 18,
        dueDay: 5,
        createdAt: nowTs,
        updatedAt: nowTs,
        householdId: hhId,
        ownerUserId: shellaId,
        createdByUserId: shellaId,
        createdByName: 'Shella',
      ),
    );
    await repo.upsertTransaction(
      const LedgerTransaction(
        id: 'tx_shella_coffee',
        txDate: '2026-12-10',
        txType: TxType.expense,
        accountId: 'shella_mandiri',
        amountIdr: 35000,
        categoryId: 'meals',
        merchant: 'Shella Coffee',
        createdAt: nowTs,
        updatedAt: nowTs,
        householdId: hhId,
        ownerUserId: shellaId,
        createdByUserId: shellaId,
        createdByName: 'Shella',
      ),
    );
    await repo.upsertTransaction(
      const LedgerTransaction(
        id: 'tx_vian_lunch',
        txDate: '2026-12-11',
        txType: TxType.expense,
        accountId: 'vian_bca',
        amountIdr: 50000,
        categoryId: 'meals',
        merchant: 'Vian Lunch',
        createdAt: nowTs,
        updatedAt: nowTs,
        householdId: hhId,
        ownerUserId: vianId,
        createdByUserId: vianId,
        createdByName: 'Vian',
      ),
    );
    await repo.upsertLoanPayable(
      const LoanPayable(
        id: 'loan_shella_shared',
        name: 'Shared Car KKB',
        lender: 'BCA Finance',
        loanType: LoanType.autoLoan,
        maturityTier: MaturityTier.longTerm,
        initialPrincipalIdr: 100000000,
        monthlyPaymentIdr: 3000000,
        totalMonths: 36,
        dueDay: 10,
        startDate: '2026-01-10',
        createdAt: nowTs,
        updatedAt: nowTs,
        householdId: hhId,
        ownerUserId: shellaId,
        visibility: RecordVisibility.shared,
        createdByUserId: shellaId,
        createdByName: 'Shella',
      ),
    );

    final store = NaivesStore(
      repository: repo,
      notifications: NaivesNotificationService(
        clock: fixedClock,
        enabledForPlatform: false,
      ),
      clock: fixedClock,
      identityOverride: signedInUserId == vianId
          ? HouseholdIdentity.vianAndroid
          : HouseholdIdentity.shellaWeb,
    );
    await store.init(includeDemoData: false, startWithSplash: false);
    // Inject authenticated member identity & household context for testing.
    await store.repository.saveSettings(
      store.settings.copyWith(
        ownerUserId: signedInUserId,
        householdId: hhId,
        actorDisplayName: selfName,
      ),
    );
    await store.reload();
    return store;
  }

  group('v5.5 Strict Household Write Isolation — Domain Policy', () {
    test('HouseholdAccessPolicy enforces symmetric ownership & partner read-only', () {
      expect(HouseholdAccessPolicy.isPartnerReadOnlyLens(HouseholdLens.partner), isTrue);
      expect(HouseholdAccessPolicy.isPartnerReadOnlyLens(HouseholdLens.me), isFalse);
      expect(HouseholdAccessPolicy.isPartnerReadOnlyLens(HouseholdLens.household), isFalse);

      expect(
        HouseholdAccessPolicy.canMutateOwnedRecord(
          currentUserId: vianId,
          recordOwnerUserId: shellaId,
          activeLens: HouseholdLens.household,
        ),
        isFalse,
      );
      expect(
        HouseholdAccessPolicy.canMutateOwnedRecord(
          currentUserId: shellaId,
          recordOwnerUserId: vianId,
          activeLens: HouseholdLens.household,
        ),
        isFalse,
      );
      expect(
        HouseholdAccessPolicy.canMutateOwnedRecord(
          currentUserId: vianId,
          recordOwnerUserId: vianId,
          activeLens: HouseholdLens.household,
        ),
        isTrue,
      );
      expect(
        HouseholdAccessPolicy.canMutateOwnedRecord(
          currentUserId: vianId,
          recordOwnerUserId: vianId,
          activeLens: HouseholdLens.partner,
        ),
        isFalse,
      );
      // Offline single-user & legacy unowned rows remain writable.
      expect(
        HouseholdAccessPolicy.canMutateOwnedRecord(
          currentUserId: null,
          recordOwnerUserId: shellaId,
          activeLens: HouseholdLens.me,
        ),
        isTrue,
      );
      expect(
        HouseholdAccessPolicy.canMutateOwnedRecord(
          currentUserId: vianId,
          recordOwnerUserId: null,
          activeLens: HouseholdLens.me,
        ),
        isTrue,
      );
      // Spouse transfer destination can be partner account; regular transfer cannot.
      const shellaAccount = Account(
        id: 'shella_dest',
        name: 'Mandiri Shella',
        institution: 'Mandiri',
        accountType: AccountType.bank,
        openingBalanceIdr: 0,
        openingBalanceDate: '2026-12-01',
        createdAt: nowTs,
        updatedAt: nowTs,
        householdId: hhId,
        ownerUserId: shellaId,
      );
      expect(
        HouseholdAccessPolicy.canUseAsDestinationAccount(
          account: shellaAccount,
          currentUserId: vianId,
          txType: TxType.spouseTransfer,
        ),
        isTrue,
      );
      expect(
        HouseholdAccessPolicy.canUseAsDestinationAccount(
          account: shellaAccount,
          currentUserId: vianId,
          txType: TxType.transfer,
        ),
        isFalse,
      );
    });
  });

  group('v5.5 Strict Household Write Isolation — Store Guards', () {
    test('Vian cannot write on behalf of Shella, can write own & spouseTransfer & shared loan payment', () async {
      final store = await buildTwoUserStore(
        signedInUserId: vianId,
        selfName: 'Vian',
        partnerName: 'Shella',
      );
      addTearDown(() async {
        await store.repository.close();
        store.dispose();
      });

      // Partner lens blocks creation & closing/snapshot.
      store.setLens(HouseholdLens.partner);
      expect(store.isReadOnlyPartnerView, isTrue);
      expect(store.canCloseOrSnapshotInCurrentLens, isFalse);
      await expectLater(
        store.saveTransaction(
          const LedgerTransaction(
            id: 'tx_bad_partner_lens',
            txDate: '2026-12-25',
            txType: TxType.expense,
            accountId: 'vian_bca',
            amountIdr: 10000,
            categoryId: 'meals',
            merchant: 'Blocked',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        ),
        throwsStateError,
      );
      await expectLater(store.stampSnapshotUnlocked(), throwsStateError);

      // In Household lens, Vian cannot spend from Shella's bank or edit Shella's tx.
      store.setLens(HouseholdLens.household);
      expect(store.writableAccounts.map((a) => a.id), isNot(contains('shella_mandiri')));
      expect(store.writableAccounts.map((a) => a.id), contains('vian_bca'));

      await expectLater(
        store.saveTransaction(
          const LedgerTransaction(
            id: 'tx_spoof_shella',
            txDate: '2026-12-25',
            txType: TxType.expense,
            accountId: 'shella_mandiri',
            amountIdr: 25000,
            categoryId: 'meals',
            merchant: 'Spoofed',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        ),
        throwsStateError,
      );

      final shellaTx = store.snapshot.transactions.firstWhere((t) => t.id == 'tx_shella_coffee');
      await expectLater(store.deleteTransaction(shellaTx), throwsStateError);

      // Vian CAN log his own expense in Household lens.
      await store.saveTransaction(
        const LedgerTransaction(
          id: 'tx_vian_hh_groceries',
          txDate: '2026-12-25',
          txType: TxType.expense,
          accountId: 'vian_bca',
          amountIdr: 200000,
          categoryId: 'groceries',
          merchant: 'Household Groceries',
          ownerScope: OwnerScope.household,
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );
      expect(
        store.snapshot.transactions.any((t) => t.id == 'tx_vian_hh_groceries'),
        isTrue,
      );

      // Vian CAN send a spouseTransfer from his own account to Shella's account.
      await store.saveTransaction(
        const LedgerTransaction(
          id: 'tx_vian_to_shella',
          txDate: '2026-12-25',
          txType: TxType.spouseTransfer,
          accountId: 'vian_bca',
          toAccountId: 'shella_mandiri',
          amountIdr: 1000000,
          categoryId: 'transfer',
          merchant: 'Allowance',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );
      expect(
        store.snapshot.transactions.any((t) => t.id == 'tx_vian_to_shella'),
        isTrue,
      );

      // Vian CAN pay a shared Household loan from his own account (owned by Vian).
      final paymentTx = await store.recordLoanPayment(
        loanId: 'loan_shella_shared',
        fromAccountId: 'vian_bca',
        amountIdr: 3000000,
        principalIdr: 2500000,
        interestIdr: 500000,
        txDate: '2026-12-25',
      );
      expect(paymentTx.ownerUserId, vianId);
      expect(paymentTx.accountId, 'vian_bca');

      // Vian CANNOT edit or delete Shella's loan definition itself.
      await expectLater(
        store.deleteLoanPayable('loan_shella_shared'),
        throwsStateError,
      );
    });

    test('Symmetric: Shella cannot mutate Vian accounts/transactions', () async {
      final store = await buildTwoUserStore(
        signedInUserId: shellaId,
        selfName: 'Shella',
        partnerName: 'Vian',
      );
      addTearDown(() async {
        await store.repository.close();
        store.dispose();
      });

      store.setLens(HouseholdLens.household);
      expect(store.writableAccounts.map((a) => a.id), isNot(contains('vian_bca')));
      expect(store.writableAccounts.map((a) => a.id), contains('shella_mandiri'));

      final vianTx = store.snapshot.transactions.firstWhere((t) => t.id == 'tx_vian_lunch');
      await expectLater(store.deleteTransaction(vianTx), throwsStateError);
      await expectLater(
        store.saveTransaction(
          const LedgerTransaction(
            id: 'tx_shella_spoof_vian',
            txDate: '2026-12-25',
            txType: TxType.expense,
            accountId: 'vian_bca',
            amountIdr: 15000,
            categoryId: 'meals',
            merchant: 'Blocked',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        ),
        throwsStateError,
      );
    });
  });

  group('v5.5 Partner Read-Only UI Guards', () {
    testWidgets('Partner lens renders PartnerReadOnlyBanner and locked Quick Record button', (tester) async {
      final store = await buildTwoUserStore(
        signedInUserId: vianId,
        selfName: 'Vian',
        partnerName: 'Shella',
      );
      store.setLens(HouseholdLens.partner);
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
            child: NaivesShell(store: store),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('partner_read_only_banner')), findsOneWidget);
      expect(find.textContaining("Viewing Shella's Ledger (Read-Only)"), findsOneWidget);
      expect(find.text('+ Snapshot'), findsNothing);
      expect(
        find.bySemanticsLabel('Quick Record locked (read-only partner view)'),
        findsOneWidget,
      );
      expect(find.byType(OverviewTab), findsOneWidget);

      // Tapping locked center button shows toast instead of opening sheet.
      await tester.tap(
        find.bySemanticsLabel('Quick Record locked (read-only partner view)'),
      );
      await tester.pumpAndSettle();
      expect(find.text(store.partnerReadOnlyMessage), findsOneWidget);
    });
  });
}
