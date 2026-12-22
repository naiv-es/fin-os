import 'dart:io';
import 'dart:math';

import 'package:fin_os/domain/csv_dedupe_engine.dart';
import 'package:fin_os/domain/idr_formatters.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/seed_data.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0), // 12:00 WIB
  );

  group('Gate 1 — Architecture Isolation & Accounting Invariants', () {
    test('lib/domain/ has ZERO Flutter or Material UI imports', () {
      final domainDir = Directory('lib/domain');
      expect(domainDir.existsSync(), isTrue);
      final dartFiles = domainDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      expect(dartFiles, isNotEmpty);
      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        expect(
          content.contains('package:flutter/'),
          isFalse,
          reason: '${file.path} must not import package:flutter/',
        );
        expect(
          content.contains('package:material_ui/'),
          isFalse,
          reason: '${file.path} must not import package:material_ui/',
        );
      }
    });

    test('50-operation randomized accounting invariance proof', () {
      var snap = NaivesSeedData.buildInitialSnapshot(
        clock: fixedClock,
        includeDemoData: true,
      );
      final ym = fixedClock.currentYm();
      final rng = Random(20261222);

      var accounts = List<Account>.from(snap.accounts);
      var txs = List<LedgerTransaction>.from(snap.transactions);
      var cicilans = List<CicilanPlan>.from(snap.cicilanPlans);
      final nowTs = fixedClock.nowIsoTimestamp();

      NaivesLedgerSnapshot currentSnap() => NaivesLedgerSnapshot(
            settings: snap.settings,
            accounts: accounts,
            categories: snap.categories,
            cicilanPlans: cicilans,
            transactions: txs,
            recurringRules: snap.recurringRules,
            holdings: snap.holdings,
            activities: snap.activities,
            pendingCaptures: snap.pendingCaptures,
            reconciliationLogs: snap.reconciliationLogs,
            monthlyClosings: snap.monthlyClosings,
          );

      for (var step = 0; step < 50; step++) {
        final before = NaivesLedgerEngine.compute(
          snapshot: currentSnap(),
          periodYm: ym,
        );
        expect(
          before.totalInvestableAssetsIdr - before.totalInvestableLiabilitiesIdr,
          before.investableNetWorthIdr,
        );

        final op = step % 8;
        final amount = (rng.nextInt(500) + 10) * 1000;
        final day = (rng.nextInt(20) + 1);
        final txDate = WibClock.dateInYm(ym, day);
        final id = 'rand_op_$step';

        if (op == 0) {
          // Regular expense from bank/CC -> NW decreases by exact amount.
          final acc = rng.nextBool() ? 'krom' : 'cc_bri';
          txs.add(LedgerTransaction(
            id: id,
            txDate: txDate,
            txType: TxType.expense,
            accountId: acc,
            amountIdr: amount,
            categoryId: 'meals',
            merchant: 'Random Meal $step',
            createdAt: nowTs,
            updatedAt: nowTs,
          ));
          final after = NaivesLedgerEngine.compute(
            snapshot: currentSnap(),
            periodYm: ym,
          );
          expect(after.investableNetWorthIdr, before.investableNetWorthIdr - amount);
        } else if (op == 1) {
          // Transfer with separate fee -> NW decreases strictly by feeIdr.
          const fee = 6500;
          txs.add(LedgerTransaction(
            id: id,
            txDate: txDate,
            txType: TxType.transfer,
            accountId: 'krom',
            toAccountId: 'bca',
            amountIdr: amount,
            feeIdr: fee,
            categoryId: 'transfer',
            merchant: 'Transfer $step',
            createdAt: nowTs,
            updatedAt: nowTs,
          ));
          final after = NaivesLedgerEngine.compute(
            snapshot: currentSnap(),
            periodYm: ym,
          );
          expect(after.investableNetWorthIdr, before.investableNetWorthIdr - fee);
        } else if (op == 2) {
          // Split-tender expense across gplay + shopeepay -> NW decreases by exact amount.
          final leg1 = amount ~/ 3;
          final leg2 = amount - leg1;
          txs.add(LedgerTransaction(
            id: id,
            txDate: txDate,
            txType: TxType.expense,
            accountId: 'shopeepay',
            amountIdr: amount,
            categoryId: 'ai_sub',
            merchant: 'Split Sub $step',
            splits: [
              TransactionSplit(
                id: '${id}_s1',
                transactionId: id,
                accountId: 'gplay',
                amountIdr: leg1,
              ),
              TransactionSplit(
                id: '${id}_s2',
                transactionId: id,
                accountId: 'shopeepay',
                amountIdr: leg2,
              ),
            ],
            createdAt: nowTs,
            updatedAt: nowTs,
          ));
          final after = NaivesLedgerEngine.compute(
            snapshot: currentSnap(),
            periodYm: ym,
          );
          expect(after.investableNetWorthIdr, before.investableNetWorthIdr - amount);
        } else if (op == 3) {
          // CC payment -> balance-sheet neutral (NW delta == 0).
          final ccTarget = rng.nextBool() ? 'cc_bri' : 'cc_bca';
          final funding = ccTarget == 'cc_bri' ? 'bri' : 'bca';
          txs.add(LedgerTransaction(
            id: id,
            txDate: txDate,
            txType: TxType.ccPayment,
            accountId: funding,
            toAccountId: ccTarget,
            amountIdr: amount,
            categoryId: 'transfer',
            merchant: 'Pay $ccTarget',
            createdAt: nowTs,
            updatedAt: nowTs,
          ));
          final after = NaivesLedgerEngine.compute(
            snapshot: currentSnap(),
            periodYm: ym,
          );
          expect(after.investableNetWorthIdr, before.investableNetWorthIdr);
        } else if (op == 4) {
          // Investment funding bank -> RDN -> balance-sheet neutral (NW delta == 0).
          txs.add(LedgerTransaction(
            id: id,
            txDate: txDate,
            txType: TxType.investmentFunding,
            accountId: 'krom',
            toAccountId: 'rdn_bca',
            amountIdr: amount,
            categoryId: 'transfer',
            merchant: 'RDN Topup $step',
            createdAt: nowTs,
            updatedAt: nowTs,
          ));
          final after = NaivesLedgerEngine.compute(
            snapshot: currentSnap(),
            periodYm: ym,
          );
          expect(after.investableNetWorthIdr, before.investableNetWorthIdr);
        } else if (op == 5) {
          // Cicilan post + immediate verify: unpaid principal shrinks by monthlyIdr,
          // statement debt grows by monthlyIdr -> total CC debt & NW unchanged!
          final ciIdx = cicilans.indexWhere((c) => !c.isPaidOff && c.paidMonths < c.totalMonths);
          if (ciIdx >= 0) {
            final ci = cicilans[ciIdx];
            final nextNo = ci.paidMonths + 1;
            final billAmt = ci.amountForInstallment(nextNo);
            cicilans[ciIdx] = ci.copyWith(
              paidMonths: nextNo,
              isPaidOff: nextNo >= ci.totalMonths,
            );
            final billTx = LedgerTransaction(
              id: id,
              txDate: txDate,
              txType: TxType.installmentBill,
              accountId: ci.ccAccountId,
              amountIdr: billAmt,
              categoryId: ci.categoryId,
              merchant: '${ci.title} ($nextNo/${ci.totalMonths})',
              source: TxSource.cicilan,
              linkedCicilanId: ci.id,
              installmentNo: nextNo,
              createdAt: nowTs,
              updatedAt: nowTs,
            );
            txs.add(billTx);
            final afterPost = NaivesLedgerEngine.compute(
              snapshot: currentSnap(),
              periodYm: ym,
            );
            expect(afterPost.investableNetWorthIdr, before.investableNetWorthIdr);

            // Atomic undo restores exact prior state.
            txs.removeWhere((t) =>
                t.linkedCicilanId == ci.id && t.installmentNo == nextNo);
            cicilans[ciIdx] = ci;
            final afterUndo = NaivesLedgerEngine.compute(
              snapshot: currentSnap(),
              periodYm: ym,
            );
            expect(afterUndo.investableNetWorthIdr, before.investableNetWorthIdr);
            expect(
              afterUndo.positions[ci.ccAccountId]!.statementDebtIdr,
              before.positions[ci.ccAccountId]!.statementDebtIdr,
            );
          }
        } else if (op == 6) {
          // Income / dividend -> NW increases by exact amount.
          txs.add(LedgerTransaction(
            id: id,
            txDate: txDate,
            txType: TxType.income,
            accountId: 'mandiri',
            amountIdr: amount,
            categoryId: 'income',
            merchant: 'Bonus $step',
            createdAt: nowTs,
            updatedAt: nowTs,
          ));
          final after = NaivesLedgerEngine.compute(
            snapshot: currentSnap(),
            periodYm: ym,
          );
          expect(after.investableNetWorthIdr, before.investableNetWorthIdr + amount);
        } else {
          // Reconciliation adjustment (negative drift -> untraced, NW decreases by amount).
          txs.add(LedgerTransaction(
            id: id,
            txDate: txDate,
            txType: TxType.reconciliationAdj,
            accountId: 'cash',
            amountIdr: 15000,
            categoryId: 'reconcile',
            merchant: 'Cash Drift',
            note: '[-] Missing cash parking',
            refNo: 'RECON_NEG',
            source: TxSource.reconciliation,
            isUntraced: true,
            createdAt: nowTs,
            updatedAt: nowTs,
          ));
          final after = NaivesLedgerEngine.compute(
            snapshot: currentSnap(),
            periodYm: ym,
          );
          expect(after.investableNetWorthIdr, before.investableNetWorthIdr - 15000);
          expect(after.untracedAbsIdr, before.untracedAbsIdr + 15000);
        }

        final finalCheck = NaivesLedgerEngine.compute(
          snapshot: currentSnap(),
          periodYm: ym,
        );
        expect(
          finalCheck.totalInvestableAssetsIdr -
              finalCheck.totalInvestableLiabilitiesIdr,
          finalCheck.investableNetWorthIdr,
        );
      }
    });

    test('Editing live usd_idr mutates FX P&L cleanly while costBasisFrozenIdr stays invariant', () {
      final snap = NaivesSeedData.buildInitialSnapshot(clock: fixedClock);
      final ym = fixedClock.currentYm();

      final c1 = NaivesLedgerEngine.compute(snapshot: snap, periodYm: ym);

      final snapHigherFx = NaivesLedgerSnapshot(
        settings: snap.settings.copyWith(usdIdr: 17500),
        accounts: snap.accounts,
        categories: snap.categories,
        cicilanPlans: snap.cicilanPlans,
        transactions: snap.transactions,
        recurringRules: snap.recurringRules,
        holdings: snap.holdings,
        activities: snap.activities,
        pendingCaptures: snap.pendingCaptures,
        reconciliationLogs: snap.reconciliationLogs,
        monthlyClosings: snap.monthlyClosings,
      );
      final c2 = NaivesLedgerEngine.compute(snapshot: snapHigherFx, periodYm: ym);

      // Historical IDR cost basis MUST NEVER mutate when live FX changes.
      expect(c2.costBasisFrozenIdr, c1.costBasisFrozenIdr);
      // FX P&L strictly increases as USD strengthens against IDR.
      expect(c2.fxPnlIdr, greaterThan(c1.fxPnlIdr));
      expect(c2.holdingsMarketValueIdr, greaterThan(c1.holdingsMarketValueIdr));
    });

    test('opening_balance_date anchor ignores strictly earlier transactions on balance', () {
      final snap = NaivesSeedData.buildInitialSnapshot(
        clock: fixedClock,
        includeDemoData: false,
      );
      final ym = fixedClock.currentYm();
      final nowTs = fixedClock.nowIsoTimestamp();

      // Anchor Krom at Rp 10.000.000 as of 2026-12-10.
      final accounts = snap.accounts.map((a) {
        if (a.id == 'krom') {
          return a.copyWith(
            openingBalanceIdr: 10000000,
            openingBalanceDate: '2026-12-10',
          );
        }
        return a;
      }).toList();

      final txs = [
        // Earlier than 2026-12-10 -> MUST NOT mutate balance!
        LedgerTransaction(
          id: 'old_tx',
          txDate: '2026-12-05',
          txType: TxType.expense,
          accountId: 'krom',
          amountIdr: 2500000,
          categoryId: 'meals',
          merchant: 'Historical Pre-Anchor Expense',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
        // On or after 2026-12-10 -> MUST mutate balance!
        LedgerTransaction(
          id: 'new_tx',
          txDate: '2026-12-10',
          txType: TxType.expense,
          accountId: 'krom',
          amountIdr: 500000,
          categoryId: 'meals',
          merchant: 'Post-Anchor Expense',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      ];

      final c = NaivesLedgerEngine.compute(
        snapshot: NaivesLedgerSnapshot(
          settings: snap.settings,
          accounts: accounts,
          categories: snap.categories,
          cicilanPlans: const [],
          transactions: txs,
          recurringRules: const [],
          holdings: const [],
          activities: const [],
          pendingCaptures: const [],
          reconciliationLogs: const [],
          monthlyClosings: const [],
        ),
        periodYm: ym,
      );

      expect(c.positions['krom']!.balanceIdr, 9500000);
    });

    test('Credit card overpayment/refund renders negative credit balance without clamping', () {
      final snap = NaivesSeedData.buildInitialSnapshot(
        clock: fixedClock,
        includeDemoData: false,
      );
      final ym = fixedClock.currentYm();
      final nowTs = fixedClock.nowIsoTimestamp();

      final accounts = snap.accounts.map((a) {
        if (a.id == 'cc_bri') {
          return a.copyWith(openingBalanceIdr: 100000);
        }
        return a;
      }).toList();

      final txs = [
        LedgerTransaction(
          id: 'overpay',
          txDate: '2026-12-15',
          txType: TxType.ccPayment,
          accountId: 'bri',
          toAccountId: 'cc_bri',
          amountIdr: 250000,
          categoryId: 'transfer',
          merchant: 'Overpayment KK BRI',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      ];

      final c = NaivesLedgerEngine.compute(
        snapshot: NaivesLedgerSnapshot(
          settings: snap.settings,
          accounts: accounts,
          categories: snap.categories,
          cicilanPlans: const [],
          transactions: txs,
          recurringRules: const [],
          holdings: const [],
          activities: const [],
          pendingCaptures: const [],
          reconciliationLogs: const [],
          monthlyClosings: const [],
        ),
        periodYm: ym,
      );

      expect(c.positions['cc_bri']!.statementDebtIdr, -150000);
    });

    test('Reconciliation Trace Gap Detector flags BI-FAST fee, recurring, pending, and Flip', () {
      final snap = NaivesSeedData.buildInitialSnapshot(clock: fixedClock);
      final ym = fixedClock.currentYm();
      final c = NaivesLedgerEngine.compute(snapshot: snap, periodYm: ym);

      final kromBook = c.positions['krom']!.balanceIdr;
      final diagFee = NaivesLedgerEngine.diagnoseReconciliation(
        snapshot: snap,
        computed: c,
        accountId: 'krom',
        actualBalanceIdr: kromBook - 2500,
      );

      expect(diagFee.driftIdr, -2500);
      expect(diagFee.clues.any((cl) => cl.kind == 'transfer_fee'), isTrue);
      expect(diagFee.clues.any((cl) => cl.kind == 'recurring'), isTrue);

      final ccBriBook = c.positions['cc_bri']!.statementDebtIdr;
      final diagCc = NaivesLedgerEngine.diagnoseReconciliation(
        snapshot: snap,
        computed: c,
        accountId: 'cc_bri',
        actualBalanceIdr: ccBriBook + 19000,
      );
      expect(diagCc.clues.any((cl) => cl.kind == 'pending'), isTrue);
    });

    test('Fixed assets stay strictly outside Investable FIRE Net Worth but appear in SPT Export', () {
      final snap = NaivesSeedData.buildInitialSnapshot(clock: fixedClock);
      final ym = fixedClock.currentYm();
      final c = NaivesLedgerEngine.compute(snapshot: snap, periodYm: ym);

      expect(c.fixedAssetsIdr, 349500000);
      expect(
        c.investableNetWorthIdr,
        (c.liquidCashIdr - c.shortTermDebtIdr - c.longTermDebtIdr) +
            c.portfolioTotalIdr,
      );

      final spt = NaivesLedgerEngine.generateSptExport(
        snapshot: snap,
        computed: c,
        asOfDate: '2026-12-31',
      );
      expect(spt.hartaFixedAssetsIdr, 349500000);
      expect(spt.csvContent, contains('Hyundai Stargazer Prime 2025'));
      expect(spt.markdownContent, contains('Excluded from FIRE'));
    });
  });

  group('Gate 3 — Indonesian Parser, RFC-4180 CSV & Twin-Alert Dedupe', () {
    test('Decimal-safe Indonesian money parser handles all Rp/IDR variants', () {
      expect(IdrFormatters.parseIndonesianMoney('Rp 41.062,00'), 41062);
      expect(IdrFormatters.parseIndonesianMoney('IDR 400,000.00'), 400000);
      expect(IdrFormatters.parseIndonesianMoney('-Rp 54.500'), -54500);
      expect(IdrFormatters.parseIndonesianMoney('(Rp 125.000,00)'), -125000);
      expect(IdrFormatters.parseIndonesianMoney('Rp 1.250.000'), 1250000);

      expect(IdrFormatters.formatRp(185732270), 'Rp 185.732.270');
      expect(IdrFormatters.formatCompactRp(53500000), 'Rp 53,5 Jt');
      expect(IdrFormatters.formatCompactRp(3000000000), 'Rp 3,00 M');
      expect(IdrFormatters.formatRp(185732270, masked: true), 'Rp •••••••');
      expect(IdrFormatters.evalCalculatorExpression('25000+15000-5000'), 35000);
    });

    test('RFC-4180 CSV parser handles quoted commas and re-import inserts 0 duplicates', () {
      const sampleCsv = '''Date,Description,Amount,Ref
22/12/2026,"PLANET BAN, Ceger","-Rp 35.000,00",REF276482
22/12/2026,"Fore Coffee, Bintaro","IDR -41,062.00",REF998877
22/12/2026,"Gaji Bulanan","IDR 400,000.00",PAY999''';

      final row1 = CsvDedupeEngine.parseCsvRow(
        '22/12/2026,"PLANET BAN, Ceger","-Rp 35.000,00",REF276482',
      );
      expect(row1, [
        '22/12/2026',
        'PLANET BAN, Ceger',
        '-Rp 35.000,00',
        'REF276482',
      ]);

      final cats = NaivesSeedData.defaultCategories();
      final firstPass = CsvDedupeEngine.parseAndDedupeBankCsv(
        rawCsv: sampleCsv,
        accountId: 'cc_bri',
        categories: cats,
        existingTransactions: const [],
        clock: fixedClock,
      );
      expect(firstPass.toInsert.length, 3);
      expect(firstPass.toInsert[0].merchant, 'PLANET BAN, Ceger');
      expect(firstPass.toInsert[0].amountIdr, 35000);
      expect(firstPass.toInsert[0].categoryId, 'mobility');
      expect(firstPass.toInsert[1].amountIdr, 41062);
      expect(firstPass.toInsert[1].categoryId, 'coffee');
      expect(firstPass.toInsert[2].amountIdr, 400000);
      expect(firstPass.toInsert[2].txType, TxType.income);

      // Re-importing identical CSV MUST insert 0 rows!
      final secondPass = CsvDedupeEngine.parseAndDedupeBankCsv(
        rawCsv: sampleCsv,
        accountId: 'cc_bri',
        categories: cats,
        existingTransactions: firstPass.toInsert,
        clock: fixedClock,
      );
      expect(secondPass.toInsert.length, 0);
      expect(secondPass.skippedDuplicates, 3);
    });

    test('BRImo QRIS + Notification BRI twin alerts merge into 1 cc_bri entry with clean merchant', () {
      final cats = NaivesSeedData.defaultCategories();

      // Alert 1 arrives from Notification BRI (generic merchant).
      final alert1 = CsvDedupeEngine.parseNotificationAlert(
        sourcePackage: 'com.bri.creditcard',
        rawTitle: 'Notification BRI',
        rawBody:
            'Transaksi Kartu Kredit BRI sebesar Rp 20.250 pada 22/12/2026 Ref #668940',
        categories: cats,
        clock: fixedClock,
      );
      expect(alert1, isNotNull);

      // Alert 2 arrives from BRImo QRIS with full ref and clean merchant title.
      final alert2 = CsvDedupeEngine.parseNotificationAlert(
        sourcePackage: 'id.co.bri.brimo',
        rawTitle: 'Transaksi QRIS BRImo',
        rawBody:
            'Pembayaran QRIS Rp 20.250 di Fore Coffee Bintaro pada 22/12/2026 Ref 276578668940',
        categories: cats,
        clock: fixedClock,
      );
      expect(alert2, isNotNull);
      expect(alert1!.dedupeKey, alert2!.dedupeKey);

      final existing = PendingCapture(
        id: 'pc_1',
        capturedAt: fixedClock.nowIsoTimestamp(),
        sourcePackage: alert1.sourcePackage,
        rawTitle: alert1.rawTitle,
        rawBody: alert1.rawBody,
        parsedDate: alert1.parsedDate,
        parsedAmountIdr: alert1.parsedAmountIdr,
        parsedMerchant: alert1.parsedMerchant,
        suggestedAccountId: alert1.suggestedAccountId,
        suggestedCategoryId: alert1.suggestedCategoryId,
        extractedRefNo: alert1.extractedRefNo,
        dedupeKey: alert1.dedupeKey,
      );

      final merged = CsvDedupeEngine.mergeTwinPendingCapture(
        existing: existing,
        incoming: alert2,
      );
      expect(merged.suggestedAccountId, 'cc_bri');
      expect(merged.parsedMerchant, 'Fore Coffee Bintaro');
      expect(merged.suggestedCategoryId, 'coffee');
      expect(merged.extractedRefNo, '276578668940');
    });
  });
}
