import 'dart:math' as math;

import 'idr_formatters.dart';
import 'ledger_engine.dart';
import 'models.dart';
import 'portfolio_engine.dart';

/// Single row of PER-11/PJ/2025 Coretax Lampiran L-1 Bagian A (Daftar Harta).
class CoretaxHartaRow {
  const CoretaxHartaRow({
    required this.kodeHarta,
    required this.kategori,
    required this.namaHarta,
    required this.tahunPerolehan,
    required this.institusiAtauBroker,
    required this.hargaPerolehanIdr,
    required this.nilaiSaatIniIdr,
    this.keterangan = '',
  });

  final String kodeHarta;
  final String kategori;
  final String namaHarta;
  final String tahunPerolehan;
  final String institusiAtauBroker;
  final int hargaPerolehanIdr;
  final int nilaiSaatIniIdr;
  final String keterangan;
}

/// Single row of PER-11/PJ/2025 Coretax Lampiran L-1 Bagian B (Daftar Kewajiban).
class CoretaxKewajibanRow {
  const CoretaxKewajibanRow({
    required this.kodeUtang,
    required this.kategori,
    required this.namaUtang,
    required this.tahunPeminjaman,
    required this.pemberiPinjaman,
    required this.saldoAkhir31DesIdr,
    this.keterangan = '',
  });

  final String kodeUtang;
  final String kategori;
  final String namaUtang;
  final String tahunPeminjaman;
  final String pemberiPinjaman;
  final int saldoAkhir31DesIdr;
  final String keterangan;
}

/// Complete historical 31 December Coretax SPT report bundle.
class CoretaxSptReport {
  const CoretaxSptReport({
    required this.taxYear,
    required this.asOfDate,
    required this.yearEndUsdIdr,
    required this.hartaRows,
    required this.kewajibanRows,
    required this.totalHargaPerolehanIdr,
    required this.totalNilaiSaatIniIdr,
    required this.totalKewajibanIdr,
    required this.netWorth31DesIdr,
    required this.pooledOffsetAppliedIdr,
    required this.csvContent,
    required this.markdownContent,
  });

  final int taxYear;
  final String asOfDate;
  final int yearEndUsdIdr;
  final List<CoretaxHartaRow> hartaRows;
  final List<CoretaxKewajibanRow> kewajibanRows;
  final int totalHargaPerolehanIdr;
  final int totalNilaiSaatIniIdr;
  final int totalKewajibanIdr;
  final int netWorth31DesIdr;
  final int pooledOffsetAppliedIdr;
  final String csvContent;
  final String markdownContent;
}

/// Pure-Dart historical 31 December Coretax SPT engine (PER-11/PJ/2025).
/// Zero Flutter/Material/Supabase imports (Gate 1 compliant).
class CoretaxSptEngine {
  CoretaxSptEngine._();

  static String _esc(String s) => '"${s.replaceAll('"', '""')}"';

  static String _yearOf(String iso, int fallbackYear) {
    if (iso.length >= 4) {
      final y = int.tryParse(iso.substring(0, 4));
      if (y != null && y >= 1970 && y <= 2100) return y.toString();
    }
    return fallbackYear.toString();
  }

  static String _kodeHartaForAccount(Account a) => switch (a.accountType) {
        AccountType.cash => '011',
        AccountType.bank || AccountType.rdn || AccountType.clearing => '012',
        AccountType.ewallet => '013',
        AccountType.fixedAsset => '055',
        _ => '019',
      };

  static String _kodeHartaForHolding(PortfolioHolding h) =>
      switch (h.assetClass) {
        PortfolioAssetClass.deposito => '014',
        PortfolioAssetClass.reksadana => '036',
        PortfolioAssetClass.sbnObligasi => '037',
        PortfolioAssetClass.idxStocks => '031',
        PortfolioAssetClass.usGlobal => '032',
        PortfolioAssetClass.reksadanaSbn => '021',
        PortfolioAssetClass.crypto => '039',
        PortfolioAssetClass.p2pLending => '034',
        PortfolioAssetClass.gold => '052',
      };

  /// Reconstructs exact historical balances, holdings, fixed assets, and loans
  /// strictly as of `YYYY-12-31` (`txDate <= '$taxYear-12-31'`,
  /// `activityDate <= '$taxYear-12-31'`, `purchaseDate <= '$taxYear-12-31'`).
  ///
  /// Also nets any negative `Main Cash Pool` master balance against positive
  /// pooled bank rows so no negative bank Harta row is emitted (Trap T2).
  static CoretaxSptReport generateHistorical31Dec({
    required NaivesLedgerSnapshot snapshot,
    required int taxYear,
    int? yearEndUsdIdr,
    HouseholdLens lens = HouseholdLens.household,
    String? currentUserId,
  }) {
    final asOfDate = '$taxYear-12-31';
    final fxRate = (yearEndUsdIdr != null && yearEndUsdIdr > 0)
        ? yearEndUsdIdr
        : (snapshot.settings.usdIdr > 0 ? snapshot.settings.usdIdr : 16000);
    final resolvedUserId = currentUserId ?? snapshot.settings.ownerUserId;

    // 1. Time-slice snapshot strictly to <= YYYY-12-31.
    final histAccounts = snapshot.accounts
        .where((a) =>
            !a.isDeleted &&
            !a.isArchived &&
            (a.openingBalanceDate.isEmpty ||
                a.openingBalanceDate.compareTo(asOfDate) <= 0))
        .toList();
    final histTxs = snapshot.transactions
        .where((t) => !t.isDeleted && t.txDate.compareTo(asOfDate) <= 0)
        .toList();
    final histActs = snapshot.activities
        .where((a) => !a.isDeleted && a.activityDate.compareTo(asOfDate) <= 0)
        .toList();
    final histAssets = snapshot.fixedAssets
        .where((a) =>
            !a.isDeleted &&
            !a.isArchived &&
            a.purchaseDate.compareTo(asOfDate) <= 0)
        .toList();
    final histLoans = snapshot.loanPayables
        .where((l) => !l.isDeleted && l.startDate.compareTo(asOfDate) <= 0)
        .toList();
    final histCicilanPlans = snapshot.cicilanPlans
        .where((c) => !c.isDeleted && c.startDate.compareTo(asOfDate) <= 0)
        .map((c) {
      final allLinkedBills = snapshot.transactions
          .where((t) =>
              !t.isDeleted &&
              t.linkedCicilanId == c.id &&
              t.txType == TxType.installmentBill)
          .length;
      final histLinkedBills = histTxs
          .where((t) =>
              t.linkedCicilanId == c.id && t.txType == TxType.installmentBill)
          .length;
      final preAppPaid = math.max(0, c.paidMonths - allLinkedBills);
      final paidAsOf = (preAppPaid + histLinkedBills).clamp(0, c.totalMonths);
      return c.copyWith(
        paidMonths: paidAsOf,
        isPaidOff: paidAsOf >= c.totalMonths,
      );
    }).toList();

    final histSnap = snapshot.copyWith(
      accounts: histAccounts,
      cicilanPlans: histCicilanPlans,
      transactions: histTxs,
      activities: histActs,
      fixedAssets: histAssets,
      loanPayables: histLoans,
      settings: snapshot.settings.copyWith(usdIdr: fxRate),
    );

    final visibleAccounts = NaivesLedgerEngine.filterAccountsForLens(
      accounts: histAccounts,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleHoldings = NaivesLedgerEngine.filterHoldingsForLens(
      holdings: snapshot.holdings.where((h) => !h.isDeleted).toList(),
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleAssets = NaivesLedgerEngine.filterFixedAssetsForLens(
      assets: histAssets,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleLoans = NaivesLedgerEngine.filterLoanPayablesForLens(
      loans: histLoans,
      lens: lens,
      currentUserId: resolvedUserId,
    );

    final histComputed = NaivesLedgerEngine.compute(
      snapshot: histSnap,
      periodYm: '$taxYear-12',
      lens: lens,
      currentUserId: resolvedUserId,
      asOfDateIso: asOfDate,
    );

    final hartaRows = <CoretaxHartaRow>[];
    final kewajibanRows = <CoretaxKewajibanRow>[];

    // 2. Pool-offset netting (Trap T2): collect pooled balances & absorb negative pool masters.
    final cashAccounts = visibleAccounts
        .where((a) =>
            a.accountType == AccountType.bank ||
            a.accountType == AccountType.ewallet ||
            a.accountType == AccountType.cash ||
            a.accountType == AccountType.rdn ||
            a.accountType == AccountType.clearing)
        .toList();
    final adjustedCashBal = <String, int>{
      for (final a in cashAccounts)
        a.id: histComputed.positions[a.id]?.balanceIdr ?? 0,
    };

    var negativePoolOffset = 0;
    for (final a in cashAccounts) {
      if (a.isInCashPool && (adjustedCashBal[a.id] ?? 0) < 0) {
        negativePoolOffset += adjustedCashBal[a.id]!.abs();
        adjustedCashBal[a.id] = 0;
      }
    }
    final remainingOffsetStart = negativePoolOffset;
    final deductedByAcc = <String, int>{};
    if (negativePoolOffset > 0) {
      // Absorb negative pool offset against largest positive pooled bank/wallet balances first.
      final positives = cashAccounts
          .where((a) => a.isInCashPool && (adjustedCashBal[a.id] ?? 0) > 0)
          .toList()
        ..sort((a, b) =>
            (adjustedCashBal[b.id] ?? 0).compareTo(adjustedCashBal[a.id] ?? 0));
      for (final a in positives) {
        if (negativePoolOffset <= 0) break;
        final cur = adjustedCashBal[a.id] ?? 0;
        final deduct = math.min(cur, negativePoolOffset);
        adjustedCashBal[a.id] = cur - deduct;
        deductedByAcc[a.id] = deduct;
        negativePoolOffset -= deduct;
      }
    }
    if (negativePoolOffset > 0) {
      // Emit any unabsorbed net negative pooled cash as Overdraft Kewajiban so Harta - Kewajiban ties out.
      kewajibanRows.add(CoretaxKewajibanRow(
        kodeUtang: '101',
        kategori: 'Overdraft_Pool',
        namaUtang: 'Main Cash Pool Overdraft',
        tahunPeminjaman: taxYear.toString(),
        pemberiPinjaman: 'Cash Pool',
        saldoAkhir31DesIdr: negativePoolOffset,
        keterangan: 'Net negative pooled cash per $asOfDate',
      ));
    }

    for (final a in cashAccounts) {
      final bal = adjustedCashBal[a.id] ?? 0;
      if (bal == 0) continue;
      if (bal < 0) {
        // Non-pooled overdraft belongs in Kewajiban instead of negative Harta.
        kewajibanRows.add(CoretaxKewajibanRow(
          kodeUtang: '101',
          kategori: 'Overdraft_Bank',
          namaUtang: a.name,
          tahunPeminjaman: taxYear.toString(),
          pemberiPinjaman: a.institution,
          saldoAkhir31DesIdr: bal.abs(),
          keterangan: 'Negative balance per $asOfDate',
        ));
        continue;
      }
      final deducted = deductedByAcc[a.id] ?? 0;
      final note = deducted > 0
          ? 'Pool offset deducted ${IdrFormatters.formatRp(deducted)}'
          : (a.accountType == AccountType.rdn ? 'RDN / RDL Cash' : '');
      hartaRows.add(CoretaxHartaRow(
        kodeHarta: _kodeHartaForAccount(a),
        kategori: a.accountType == AccountType.rdn
            ? 'Kas_RDN'
            : 'Kas_Bank_EWallet',
        namaHarta: a.name,
        tahunPerolehan: _yearOf(a.openingBalanceDate, taxYear),
        institusiAtauBroker: a.institution,
        hargaPerolehanIdr: bal,
        nilaiSaatIniIdr: bal,
        keterangan: note,
      ));
    }

    // Legacy fixedAsset accounts (not duplicated in v5 fixed_assets).
    for (final a in visibleAccounts) {
      if (a.accountType == AccountType.fixedAsset) {
        final bal = histComputed.positions[a.id]?.balanceIdr ?? 0;
        if (bal <= 0) continue;
        hartaRows.add(CoretaxHartaRow(
          kodeHarta: '055',
          kategori: 'Harta_Tetap_Legacy',
          namaHarta: a.name,
          tahunPerolehan: _yearOf(a.openingBalanceDate, taxYear),
          institusiAtauBroker: a.institution,
          hargaPerolehanIdr: bal,
          nilaiSaatIniIdr: bal,
          keterangan: 'Legacy account fixed asset',
        ));
      }
    }

    // 3. Portfolio holdings replayed strictly to <= YYYY-12-31.
    for (final h in visibleHoldings) {
      final hasAnyActs =
          snapshot.activities.any((a) => !a.isDeleted && a.holdingId == h.id);
      final hasHistActs = histActs.any((a) => a.holdingId == h.id);
      // Only skip if recorded trades exist AND all of them occurred strictly after 31 Dec.
      // Never drop legacy zero-activity holdings whose `updatedAt` moved during Jan–Mar price updates!
      if (hasAnyActs && !hasHistActs) {
        continue;
      }
      final replay = PortfolioReplayEngine.replayHolding(
        holding: h,
        allActivities: histActs,
        liveUsdIdr: fxRate,
        asOfDateIso: asOfDate,
      );
      if (replay.quantity <= 0 || replay.marketValueIdr <= 0) continue;
      final firstDate = replay.activities.isNotEmpty
          ? replay.activities.first.activityDate
          : h.updatedAt;
      hartaRows.add(CoretaxHartaRow(
        kodeHarta: _kodeHartaForHolding(h),
        kategori: 'Investasi_${h.assetClass.dbValue.replaceAll(' ', '_')}',
        namaHarta: '${h.symbol} - ${h.name}',
        tahunPerolehan: _yearOf(firstDate, taxYear),
        institusiAtauBroker: h.broker,
        hargaPerolehanIdr: replay.costBasisFrozenIdr,
        nilaiSaatIniIdr: replay.marketValueIdr,
        keterangan: h.currency == Currency.usd
            ? 'Qty ${replay.quantity} • Frozen FX ${replay.tradeFxRate} • 31 Des FX $fxRate'
            : 'Qty ${replay.quantity}',
      ));
    }

    // 4. v5.1 Fixed Assets (dual-column Harga Perolehan vs Nilai Saat Ini 31 Des).
    for (final fa in visibleAssets) {
      final code = (fa.sptCode != null && fa.sptCode!.isNotEmpty)
          ? fa.sptCode!
          : fa.assetCategory.defaultSptCode;
      hartaRows.add(CoretaxHartaRow(
        kodeHarta: code,
        kategori: 'Aset_Tetap_${fa.assetCategory.dbValue}',
        namaHarta: fa.name,
        tahunPerolehan: _yearOf(fa.purchaseDate, taxYear),
        institusiAtauBroker: fa.assetCategory.label,
        hargaPerolehanIdr: fa.purchasePriceIdr > 0
            ? fa.purchasePriceIdr
            : fa.currentValueIdr,
        nilaiSaatIniIdr: fa.currentValueIdr,
        keterangan: fa.note,
      ));
    }

    // 5. Kewajiban: Credit Cards + Unbilled Cicilan, Legacy Loans, and v5.1 LoanPayables.
    for (final a in visibleAccounts) {
      if (a.accountType == AccountType.cc) {
        final bal = histComputed.positions[a.id]?.balanceIdr ?? 0;
        if (bal <= 0) continue;
        kewajibanRows.add(CoretaxKewajibanRow(
          kodeUtang: '101',
          kategori: 'Kartu_Kredit_Cicilan',
          namaUtang: a.name,
          tahunPeminjaman: taxYear.toString(),
          pemberiPinjaman: a.institution,
          saldoAkhir31DesIdr: bal,
          keterangan: 'Statement + unbilled cicilan per $asOfDate',
        ));
      } else if (a.accountType == AccountType.loan) {
        final bal = histComputed.positions[a.id]?.balanceIdr ?? 0;
        if (bal <= 0) continue;
        kewajibanRows.add(CoretaxKewajibanRow(
          kodeUtang: '101',
          kategori: 'Pinjaman_Legacy',
          namaUtang: a.name,
          tahunPeminjaman: _yearOf(a.openingBalanceDate, taxYear),
          pemberiPinjaman: a.institution,
          saldoAkhir31DesIdr: bal,
        ));
      }
    }
    for (final loan in visibleLoans) {
      final lp = histComputed.loanPositions[loan.id];
      final rem = lp?.remainingPrincipalIdr ?? loan.initialPrincipalIdr;
      if (rem <= 0) continue;
      final kode = loan.loanType == LoanType.personalPayable ? '102' : '101';
      kewajibanRows.add(CoretaxKewajibanRow(
        kodeUtang: kode,
        kategori: loan.maturityTier == MaturityTier.shortTerm
            ? 'Utang_Jangka_Pendek_${loan.loanType.dbValue}'
            : 'Pinjaman_${loan.loanType.dbValue}',
        namaUtang: loan.name,
        tahunPeminjaman: _yearOf(loan.startDate, taxYear),
        pemberiPinjaman:
            loan.lender.isNotEmpty ? loan.lender : loan.loanType.label,
        saldoAkhir31DesIdr: rem,
        keterangan: loan.note,
      ));
    }

    final totalCost =
        hartaRows.fold<int>(0, (s, r) => s + r.hargaPerolehanIdr);
    final totalMv = hartaRows.fold<int>(0, (s, r) => s + r.nilaiSaatIniIdr);
    final totalDebt =
        kewajibanRows.fold<int>(0, (s, r) => s + r.saldoAkhir31DesIdr);

    // 6. PER-11/PJ/2025 CSV
    final csv = StringBuffer(
      'Section,Kode,Kategori,Nama,Tahun,Pemberi_Atau_Institusi,Harga_Perolehan_IDR,Nilai_Saat_Ini_31_Des_IDR,Keterangan\n',
    );
    for (final r in hartaRows) {
      csv.writeln(
        'Harta,${r.kodeHarta},${r.kategori},${_esc(r.namaHarta)},'
        '${r.tahunPerolehan},${_esc(r.institusiAtauBroker)},'
        '${r.hargaPerolehanIdr},${r.nilaiSaatIniIdr},${_esc(r.keterangan)}',
      );
    }
    for (final r in kewajibanRows) {
      csv.writeln(
        'Kewajiban,${r.kodeUtang},${r.kategori},${_esc(r.namaUtang)},'
        '${r.tahunPeminjaman},${_esc(r.pemberiPinjaman)},'
        '0,${r.saldoAkhir31DesIdr},${_esc(r.keterangan)}',
      );
    }

    // 7. Markdown Summary
    final md = StringBuffer()
      ..writeln('# SPT Tahunan Coretax (PER-11/PJ/2025) — $asOfDate')
      ..writeln()
      ..writeln('Kurs 31 Des: **1 USD = ${IdrFormatters.formatRp(fxRate)}**')
      ..writeln()
      ..writeln(
        '> **Note:** Confirm 31 Dec closing market prices, fixed-asset fair values, and Kurs Tengah BI (`${IdrFormatters.formatRp(fxRate)}`) before Lampiran L-1 filing.',
      )
      ..writeln()
      ..writeln('## Ringkasan Harta & Kewajiban')
      ..writeln(
        '- **Total Harga Perolehan (Cost Basis):** ${IdrFormatters.formatRp(totalCost)}',
      )
      ..writeln(
        '- **Total Nilai Saat Ini (31 Des $taxYear):** ${IdrFormatters.formatRp(totalMv)}',
      )
      ..writeln(
        '- **Total Kewajiban (31 Des $taxYear):** ${IdrFormatters.formatRp(totalDebt)}',
      )
      ..writeln(
        '- **Kekayaan Bersih (31 Des $taxYear):** ${IdrFormatters.formatRp(totalMv - totalDebt)}',
      );
    if (remainingOffsetStart > 0) {
      md.writeln(
        '- *Pool Offset Netted:* ${IdrFormatters.formatRp(remainingOffsetStart)} absorbed across pooled banks (0 negative bank rows).',
      );
    }
    if (negativePoolOffset > 0) {
      md.writeln(
        '- *Net Pool Overdraft:* ${IdrFormatters.formatRp(negativePoolOffset)} reclassified to Kewajiban (101 Overdraft_Pool).',
      );
    }

    return CoretaxSptReport(
      taxYear: taxYear,
      asOfDate: asOfDate,
      yearEndUsdIdr: fxRate,
      hartaRows: hartaRows,
      kewajibanRows: kewajibanRows,
      totalHargaPerolehanIdr: totalCost,
      totalNilaiSaatIniIdr: totalMv,
      totalKewajibanIdr: totalDebt,
      netWorth31DesIdr: totalMv - totalDebt,
      pooledOffsetAppliedIdr: remainingOffsetStart,
      csvContent: csv.toString(),
      markdownContent: md.toString(),
    );
  }
}
