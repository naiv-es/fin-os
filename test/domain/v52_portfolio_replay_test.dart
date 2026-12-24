import 'dart:math' as math;

import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/portfolio_engine.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 24, 5, 0, 0),
  );

  group('v5.2 PortfolioReplayEngine — Pure-Dart Math & Laws', () {
    test('Total Return Attribution Law holds exactly across BUY/SELL/DIVIDEND/FEE/TAX/SPLIT (IDR & USD)', () {
      const hUsd = PortfolioHolding(
        id: 'h_voo',
        symbol: 'VOO',
        name: 'Vanguard S&P 500',
        assetClass: PortfolioAssetClass.usGlobal,
        broker: 'IBKR',
        currency: Currency.usd,
        quantity: 0,
        avgCostNative: 0,
        currentPriceNative: 520,
        tradeFxRate: 15000,
        updatedAt: '2026-12-24T00:00:00+07:00',
        lastPriceUpdatedAt: '2026-12-20',
      );

      final acts = <PortfolioActivity>[
        const PortfolioActivity(
          id: 'a1',
          holdingId: 'h_voo',
          activityDate: '2025-01-10',
          activityType: PortfolioActivityType.buy,
          quantity: 10,
          unitPriceNative: 400,
          feeNative: 2,
          taxNative: 0,
          fxRate: 15000,
          createdAt: '2025-01-10T10:00:00+07:00',
        ),
        const PortfolioActivity(
          id: 'a2',
          holdingId: 'h_voo',
          activityDate: '2025-06-15',
          activityType: PortfolioActivityType.buy,
          quantity: 10,
          unitPriceNative: 450,
          feeNative: 2,
          taxNative: 0,
          fxRate: 16000,
          createdAt: '2025-06-15T10:00:00+07:00',
        ),
        // 2-for-1 split -> 40 shares @ avg 212.50, frozen FX unchanged
        const PortfolioActivity(
          id: 'a3',
          holdingId: 'h_voo',
          activityDate: '2025-09-01',
          activityType: PortfolioActivityType.split,
          quantity: 2,
          createdAt: '2025-09-01T10:00:00+07:00',
        ),
        // Sell 10 shares @ 500 USD at FX 16200
        const PortfolioActivity(
          id: 'a4',
          holdingId: 'h_voo',
          activityDate: '2026-03-10',
          activityType: PortfolioActivityType.sell,
          quantity: 10,
          unitPriceNative: 500,
          feeNative: 1,
          taxNative: 0.5,
          fxRate: 16200,
          createdAt: '2026-03-10T10:00:00+07:00',
        ),
        // Dividend 30 shares * $2 = $60 gross, $9 tax
        const PortfolioActivity(
          id: 'a5',
          holdingId: 'h_voo',
          activityDate: '2026-09-15',
          activityType: PortfolioActivityType.dividend,
          quantity: 30,
          unitPriceNative: 2,
          taxNative: 9,
          fxRate: 16100,
          createdAt: '2026-09-15T10:00:00+07:00',
        ),
      ];

      final res = PortfolioReplayEngine.replayHolding(
        holding: hUsd,
        allActivities: acts,
        liveUsdIdr: 16200,
        asOfDateIso: '2026-12-24',
      );

      expect(res.isEventSourced, isTrue);
      expect(res.quantity, closeTo(30.0, 1e-6));
      expect(res.avgCostNative, closeTo(212.5, 1e-6));
      // Total Return Attribution Law: exact Rp 0 check
      expect(
        res.totalReturnIdr,
        res.unrealizedMarketPnlIdr +
            res.unrealizedFxPnlIdr +
            res.realizedPnlIdr +
            res.dividendsIdr -
            res.feesIdr -
            res.taxesIdr,
      );
      expect(res.realizedPnlIdr, greaterThan(0));
      expect(res.dividendsIdr, (60 * 16100));
      expect(res.xirrPct, isNotNull);
      expect(res.xirrPct!, greaterThan(20.0));
      expect(res.priceStaleness, PriceStaleness.fresh);
      expect(res.daysSincePriceUpdate, 4);
    });

    test('synthesizeOpeningBuy preserves legacy holding exact quantity, avgCost, tradeFx & Rp 0 diff', () {
      const legacy = PortfolioHolding(
        id: 'h_legacy',
        symbol: 'BBCA.JK',
        name: 'Bank Central Asia',
        assetClass: PortfolioAssetClass.idxStocks,
        broker: 'Stockbit',
        currency: Currency.idr,
        quantity: 1000,
        avgCostNative: 9000,
        currentPriceNative: 9900,
        tradeFxRate: 1,
        updatedAt: '2026-05-01T10:00:00+07:00',
      );
      final opening = PortfolioReplayEngine.synthesizeOpeningBuy(
        legacy,
        createdAtIso: '2026-05-01T10:00:00+07:00',
      );
      final before = PortfolioReplayEngine.replayHolding(
        holding: legacy,
        allActivities: const [],
        liveUsdIdr: 16200,
        asOfDateIso: '2026-12-24',
      );
      final after = PortfolioReplayEngine.replayHolding(
        holding: legacy,
        allActivities: [opening],
        liveUsdIdr: 16200,
        asOfDateIso: '2026-12-24',
      );
      expect(after.quantity, before.quantity);
      expect(after.avgCostNative, before.avgCostNative);
      expect(after.tradeFxRate, before.tradeFxRate);
      expect(after.marketValueIdr, before.marketValueIdr);
      expect(after.costBasisFrozenIdr, before.costBasisFrozenIdr);
      expect(after.unrealizedMarketPnlIdr, before.unrealizedMarketPnlIdr);
    });

    test('XIRR solver matches exact analytical annual return and handles edge cases cleanly', () {
      // Exact +10% in 365 days
      final x10 = PortfolioReplayEngine.computeXirr(const [
        XirrCashFlow(dateIso: '2025-01-01', amountIdr: -10000000),
        XirrCashFlow(dateIso: '2026-01-01', amountIdr: 11000000),
      ]);
      expect(x10, isNotNull);
      expect(x10!, closeTo(10.0, 0.05));

      // Exact -50% in 365 days
      final xNeg = PortfolioReplayEngine.computeXirr(const [
        XirrCashFlow(dateIso: '2025-01-01', amountIdr: -10000000),
        XirrCashFlow(dateIso: '2026-01-01', amountIdr: 5000000),
      ]);
      expect(xNeg, isNotNull);
      expect(xNeg!, closeTo(-50.0, 0.05));

      // Same-day / single-sign returns null cleanly (no NaN/Infinity)
      expect(
        PortfolioReplayEngine.computeXirr(const [
          XirrCashFlow(dateIso: '2026-01-01', amountIdr: -1000000),
          XirrCashFlow(dateIso: '2026-01-01', amountIdr: 1100000),
        ]),
        isNull,
      );
      expect(
        PortfolioReplayEngine.computeXirr(const [
          XirrCashFlow(dateIso: '2025-01-01', amountIdr: -1000000),
          XirrCashFlow(dateIso: '2026-01-01', amountIdr: -500000),
        ]),
        isNull,
      );
    });

    test('50-operation randomized event-sourced fuzz test preserves Total Return Attribution Law', () {
      final rng = math.Random(42);
      const holding = PortfolioHolding(
        id: 'h_fuzz',
        symbol: 'BBRI.JK',
        name: 'Bank Rakyat Indonesia',
        assetClass: PortfolioAssetClass.idxStocks,
        broker: 'Stockbit',
        currency: Currency.idr,
        quantity: 0,
        avgCostNative: 0,
        currentPriceNative: 5200,
        tradeFxRate: 1,
        updatedAt: '2026-12-24T00:00:00+07:00',
      );
      final acts = <PortfolioActivity>[
        const PortfolioActivity(
          id: 'seed_buy',
          holdingId: 'h_fuzz',
          activityDate: '2025-01-01',
          activityType: PortfolioActivityType.buy,
          quantity: 1000,
          unitPriceNative: 4500,
          createdAt: '2025-01-01T00:00:00+07:00',
        ),
      ];
      for (var i = 0; i < 50; i++) {
        final pick = rng.nextInt(5);
        final m = (1 + (i % 12)).toString().padLeft(2, '0');
        final d = (1 + (i % 27)).toString().padLeft(2, '0');
        final date = '${i < 25 ? 2025 : 2026}-$m-$d';
        final type = switch (pick) {
          0 => PortfolioActivityType.buy,
          1 => PortfolioActivityType.sell,
          2 => PortfolioActivityType.dividend,
          3 => PortfolioActivityType.fee,
          _ => PortfolioActivityType.tax,
        };
        acts.add(
          PortfolioActivity(
            id: 'fz_$i',
            holdingId: 'h_fuzz',
            activityDate: date,
            activityType: type,
            quantity: type == PortfolioActivityType.buy
                ? (100 + rng.nextInt(300)).toDouble()
                : type == PortfolioActivityType.sell
                    ? (50 + rng.nextInt(200)).toDouble()
                    : 0,
            unitPriceNative: (4000 + rng.nextInt(2000)).toDouble(),
            feeNative: (1000 + rng.nextInt(5000)).toDouble(),
            taxNative: (500 + rng.nextInt(3000)).toDouble(),
            createdAt: '${date}T12:00:00+07:00',
          ),
        );
      }

      final res = PortfolioReplayEngine.replayHolding(
        holding: holding,
        allActivities: acts,
        liveUsdIdr: 16200,
        asOfDateIso: '2026-12-24',
      );
      expect(res.quantity, greaterThanOrEqualTo(0));
      expect(
        res.totalReturnIdr,
        res.unrealizedMarketPnlIdr +
            res.unrealizedFxPnlIdr +
            res.realizedPnlIdr +
            res.dividendsIdr -
            res.feesIdr -
            res.taxesIdr,
      );
    });

    test('Indonesian tax/fee presets compute accurate PMK 50/2025 & IDX fees', () {
      final pDom = TradeTaxPreset.cryptoDomestic.compute(10000000);
      expect(pDom.taxNative, closeTo(21000, 1e-6));
      final pFor = TradeTaxPreset.cryptoForeign.compute(10000000);
      expect(pFor.taxNative, closeTo(100000, 1e-6));
      final pSell = TradeTaxPreset.idxSell.compute(10000000);
      expect(pSell.feeNative, closeTo(25000, 1e-6));
      expect(pSell.taxNative, closeTo(10000, 1e-6));
      final pSbn = TradeTaxPreset.sbnCoupon.compute(1000000);
      expect(pSbn.taxNative, closeTo(100000, 1e-6));
    });
  });

  group('v5.2 Repository Atomic Replay, Opening-Buy Guardrail & RDN Sync', () {
    test('First trade on legacy holding auto-synthesizes opening buy, syncs RDN cash atomically, and delete restores exact balance', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      try {
        final nowTs = fixedClock.nowIsoTimestamp();
        await repo.upsertCategory(
          const CategoryItem(
            id: 'transfer',
            name: 'Transfer',
            emoticon: '⇄',
            categoryGroup: CategoryGroup.transfer,
            isCoreLiving: false,
          ),
        );
        await repo.upsertCategory(
          const CategoryItem(
            id: 'income',
            name: 'Income',
            emoticon: '💰',
            categoryGroup: CategoryGroup.income,
            isCoreLiving: false,
          ),
        );
        await repo.upsertAccount(
          Account(
            id: 'rdn_sb',
            name: 'RDN Stockbit',
            institution: 'BCA',
            accountType: AccountType.rdn,
            openingBalanceIdr: 10000000,
            openingBalanceDate: '2020-01-01',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        );
        await repo.upsertHolding(
          PortfolioHolding(
            id: 'h_bbca',
            symbol: 'BBCA.JK',
            name: 'BCA',
            assetClass: PortfolioAssetClass.idxStocks,
            broker: 'Stockbit',
            currency: Currency.idr,
            quantity: 1000,
            avgCostNative: 9000,
            currentPriceNative: 10000,
            tradeFxRate: 1,
            rdnAccountId: 'rdn_sb',
            updatedAt: '2026-01-10T10:00:00+07:00',
          ),
        );

        // 1. BUY 500 @ 9500 (fee 7125) with RDN sync ON -> total qty MUST be 1500 (not 500!)
        final buyAct = await repo.recordPortfolioActivityAndUpdateHolding(
          activity: PortfolioActivity(
            id: 'act_buy_1',
            holdingId: 'h_bbca',
            activityDate: '2026-06-01',
            activityType: PortfolioActivityType.buy,
            quantity: 500,
            unitPriceNative: 9500,
            feeNative: 7125,
            createdAt: nowTs,
          ),
          liveUsdIdr: 16200,
          syncRdnCash: true,
          rdnAccountId: 'rdn_sb',
        );
        expect(buyAct.linkedTxId, isNotNull);

        var hRow = await repo.getRawEntityRow('portfolio_holdings', 'h_bbca');
        expect((hRow!['quantity'] as num).toDouble(), closeTo(1500.0, 1e-6));

        var txRow = await repo.getRawEntityRow('transactions', buyAct.linkedTxId!);
        expect(txRow!['tx_type'], TxType.assetPurchase.dbValue);
        expect((txRow['amount_idr'] as num).toInt(), 4750000);
        expect((txRow['fee_idr'] as num).toInt(), 7125);

        // 2. SELL 200 @ 10000 (fee 5000, tax 2000) with RDN sync ON -> positive RECON_POS delta!
        final sellAct = await repo.recordPortfolioActivityAndUpdateHolding(
          activity: PortfolioActivity(
            id: 'act_sell_1',
            holdingId: 'h_bbca',
            activityDate: '2026-10-01',
            activityType: PortfolioActivityType.sell,
            quantity: 200,
            unitPriceNative: 10000,
            feeNative: 5000,
            taxNative: 2000,
            createdAt: nowTs,
          ),
          liveUsdIdr: 16200,
          syncRdnCash: true,
          rdnAccountId: 'rdn_sb',
        );
        final sellTx = LedgerTransaction.fromMap(
          (await repo.getRawEntityRow('transactions', sellAct.linkedTxId!))!,
        );
        expect(sellTx.reconciliationSignedDeltaIdr, 1993000); // +2.000.000 - 7.000

        // 3. Delete SELL -> replays qty back to 1500 AND tombstones linked sellTx!
        await repo.deletePortfolioActivityAndReplay(
          activityId: sellAct.id,
          liveUsdIdr: 16200,
        );
        hRow = await repo.getRawEntityRow('portfolio_holdings', 'h_bbca');
        expect((hRow!['quantity'] as num).toDouble(), closeTo(1500.0, 1e-6));
        txRow = await repo.getRawEntityRow('transactions', sellAct.linkedTxId!);
        expect(txRow!['deleted_at_ms'], isNotNull);

        // 4. Batch price update stamps last_price_updated_at & live price cleanly.
        final updated = await repo.batchUpdateHoldingPrices(
          pricesByHoldingId: {'h_bbca': 10250},
          asOfDateIso: '2026-12-24',
        );
        expect(updated, 1);
        hRow = await repo.getRawEntityRow('portfolio_holdings', 'h_bbca');
        expect((hRow!['current_price_native'] as num).toDouble(), 10250);
        expect(hRow['last_price_updated_at'], '2026-12-24');
      } finally {
        await repo.close();
      }
    });
  });
}
