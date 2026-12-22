import 'package:flutter/foundation.dart';
import '../engine/ledger_engine.dart';
import '../models/finance_models.dart';
import '../money/money_math.dart';
import '../repository/finance_repository.dart';
import '../services/backup_crypto_service.dart';
import '../services/csv_importer_service.dart';
import '../services/market_price_service.dart';
import '../services/receipt_ocr_service.dart';
import '../services/security_service.dart';

class FinOsStore extends ChangeNotifier {
  FinOsStore({
    required FinanceRepository repository,
    SecurityVault? securityVault,
    MarketPriceService? priceService,
    ReceiptOcrService? ocrService,
  })  : _repo = repository,
        security = securityVault ?? DeviceSecurityVault(),
        _priceService = priceService ?? MarketPriceService(),
        _ocrService = ocrService ?? ReceiptOcrService(),
        _snapshot = FinanceSnapshot.starter();

  final FinanceRepository _repo;
  final SecurityVault security;
  final MarketPriceService _priceService;
  final ReceiptOcrService _ocrService;

  FinanceSnapshot _snapshot;
  bool _initialized = false;
  bool _locked = false;
  bool _hasOcrKey = false;
  bool _refreshingPrices = false;

  FinanceSnapshot get snapshot => _snapshot;
  AppConfig get config => _snapshot.config;
  bool get initialized => _initialized;
  bool get isLocked => _locked;
  bool get hasOcrKey => _hasOcrKey;
  bool get isRefreshingPrices => _refreshingPrices;

  Map<String, AccountPosition> get accountPositions =>
      LedgerEngine.computeAccountPositions(_snapshot);

  List<HoldingValuation> get holdings => LedgerEngine.computeHoldings(_snapshot);

  NetWorthSummary get netWorth => LedgerEngine.computeNetWorth(_snapshot);

  Map<String, int> get monthlyCategorySpend =>
      LedgerEngine.computeMonthlyCategorySpend(_snapshot);

  FireProjection get fireProjection =>
      LedgerEngine.computeFire(_snapshot, netWorth);

  String _id(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}';

  Future<void> init() async {
    await _repo.init();
    final loaded = await _repo.loadSnapshot();
    if (loaded != null) {
      _snapshot = loaded;
    } else {
      _snapshot = FinanceSnapshot.starter();
      await _repo.replaceAll(_snapshot);
    }
    _locked = _snapshot.config.biometricLockEnabled;
    final storedKey = await security.readOcrApiKey();
    _hasOcrKey = storedKey != null && storedKey.isNotEmpty;
    _initialized = true;
    notifyListeners();
  }

  Future<bool> unlockWithBiometrics() async {
    final ok = await security.authenticateUser();
    if (ok) {
      _locked = false;
      notifyListeners();
    }
    return ok;
  }

  void lockApp() {
    if (_snapshot.config.biometricLockEnabled) {
      _locked = true;
      notifyListeners();
    }
  }

  Future<void> updateConfig(AppConfig next) async {
    _snapshot = FinanceSnapshot(
      config: next,
      accounts: _snapshot.accounts,
      transactions: _snapshot.transactions,
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    await _repo.saveConfig(next);
    notifyListeners();
  }

  Future<void> saveOcrApiKey(String key) async {
    if (key.trim().isEmpty) {
      await security.deleteOcrApiKey();
      _hasOcrKey = false;
    } else {
      await security.writeOcrApiKey(key.trim());
      _hasOcrKey = true;
    }
    notifyListeners();
  }

  // --- Ledger 1: Operational Cashflow ---

  Future<void> addAccount(CashAccount account) async {
    await _repo.upsertAccount(account);
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: [..._snapshot.accounts, account],
      transactions: _snapshot.transactions,
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  Future<void> addTransaction({
    required String accountId,
    String? toAccountId,
    required CashTxType type,
    required int amountMinor,
    required CurrencyCode currency,
    required String category,
    required String merchant,
    DateTime? date,
    String note = '',
    String? installmentPlanId,
    String source = 'manual',
  }) async {
    final tx = CashTransaction(
      id: _id('tx'),
      accountId: accountId,
      toAccountId: toAccountId,
      type: type,
      amountMinor: amountMinor.abs(),
      currency: currency,
      category: category.trim(),
      merchant: merchant.trim(),
      date: date ?? DateTime.now(),
      note: note.trim(),
      installmentPlanId: installmentPlanId,
      source: source,
    );
    await _repo.insertTransaction(tx);
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: [tx, ..._snapshot.transactions],
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  Future<void> deleteTransaction(String id) async {
    await _repo.deleteTransaction(id);
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions:
          _snapshot.transactions.where((t) => t.id != id).toList(),
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  /// Creates a credit card / PayLater cicilan plan.
  /// Immediately reduces available CC limit & Net Worth by full principal,
  /// without inflating current month's spending budget until installments post.
  Future<void> addInstallmentPlan({
    required String accountId,
    required String title,
    required int totalPrincipalMinor,
    required int totalMonths,
    required String category,
    int? customMonthlyPaymentMinor,
    String note = '',
  }) async {
    final monthly = customMonthlyPaymentMinor ??
        (totalPrincipalMinor / totalMonths).round();
    final plan = InstallmentPlan(
      id: _id('inst'),
      accountId: accountId,
      title: title.trim(),
      totalPrincipalMinor: totalPrincipalMinor,
      monthlyPaymentMinor: monthly,
      totalMonths: totalMonths,
      paidMonths: 0,
      startDate: DateTime.now(),
      category: category.trim(),
      note: note.trim(),
    );
    await _repo.upsertInstallment(plan);
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: _snapshot.transactions,
      installments: [plan, ..._snapshot.installments],
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  /// Posts one monthly cicilan billing cycle:
  /// - Advances `paidMonths` (reducing remaining deferred principal by 1 installment)
  /// - Adds an `installmentBill` transaction on the card (counts toward this month's budget & current statement due).
  Future<void> postNextInstallment(String planId) async {
    final plan = _snapshot.installments.firstWhere((p) => p.id == planId);
    if (plan.remainingMonths <= 0) return;

    final billAmount = plan.remainingMonths == 1
        ? plan.remainingPrincipalMinor
        : plan.monthlyPaymentMinor;
    final updatedPlan = plan.copyWith(paidMonths: plan.paidMonths + 1);
    final acc = _snapshot.accounts.firstWhere((a) => a.id == plan.accountId);

    final tx = CashTransaction(
      id: _id('tx'),
      accountId: plan.accountId,
      type: CashTxType.installmentBill,
      amountMinor: billAmount,
      currency: acc.currency,
      category: plan.category,
      merchant: '${plan.title} (${updatedPlan.paidMonths}/${plan.totalMonths})',
      date: DateTime.now(),
      installmentPlanId: plan.id,
      source: 'system',
    );

    await _repo.upsertInstallment(updatedPlan);
    await _repo.insertTransaction(tx);

    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: [tx, ..._snapshot.transactions],
      installments: _snapshot.installments
          .map((p) => p.id == planId ? updatedPlan : p)
          .toList(),
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  Future<void> payCreditCard({
    required String fromLiquidAccountId,
    required String toCardAccountId,
    required int amountMinor,
  }) async {
    final fromAcc =
        _snapshot.accounts.firstWhere((a) => a.id == fromLiquidAccountId);
    final toAcc =
        _snapshot.accounts.firstWhere((a) => a.id == toCardAccountId);
    await addTransaction(
      accountId: fromLiquidAccountId,
      toAccountId: toCardAccountId,
      type: CashTxType.ccPayment,
      amountMinor: amountMinor,
      currency: fromAcc.currency,
      category: 'Card Payment',
      merchant: 'Pay ${toAcc.name}',
      note: 'Internal debt settlement — excluded from spending budget',
    );
  }

  Future<void> upsertBudget(String category, int monthlyLimitMinor) async {
    final b = CategoryBudget(
      category: category.trim(),
      monthlyLimitMinor: monthlyLimitMinor,
    );
    await _repo.upsertBudget(b);
    final next = [
      ..._snapshot.budgets.where((x) => x.category != b.category),
      b,
    ];
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: _snapshot.transactions,
      installments: _snapshot.installments,
      budgets: next,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  // --- Ledger 2: Portfolio & Net Worth ---

  Future<void> addAsset(InvestmentAsset asset) async {
    await _repo.upsertAsset(asset);
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: _snapshot.transactions,
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: [..._snapshot.assets, asset],
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  Future<void> updateAssetPrice(String assetId, int newPriceMinor) async {
    final now = DateTime.now();
    InvestmentAsset? updated;
    final nextAssets = _snapshot.assets.map((a) {
      if (a.id != assetId) return a;
      updated = a.copyWith(
        currentPriceMinor: newPriceMinor,
        lastPriceUpdatedAt: now,
      );
      return updated!;
    }).toList();
    if (updated == null) return;

    await _repo.upsertAsset(updated!);
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: _snapshot.transactions,
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: nextAssets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  Future<void> addInvestmentActivity({
    required String assetId,
    required ActivityType type,
    required int quantityMicro,
    required int unitPriceMinor,
    int feeMinor = 0,
    int taxMinor = 0,
    DateTime? date,
    String note = '',
  }) async {
    final act = InvestmentActivity(
      id: _id('act'),
      assetId: assetId,
      type: type,
      quantityMicro: quantityMicro,
      unitPriceMinor: unitPriceMinor,
      feeMinor: feeMinor,
      taxMinor: taxMinor,
      date: date ?? DateTime.now(),
      note: note.trim(),
    );
    await _repo.insertActivity(act);
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: _snapshot.transactions,
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: [..._snapshot.activities, act],
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  Future<void> addLongTermLiability(LongTermLiability liability) async {
    await _repo.upsertLiability(liability);
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: _snapshot.transactions,
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: [..._snapshot.liabilities, liability],
      snapshots: _snapshot.snapshots,
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
  }

  Future<NetWorthSnapshot> recordMonthlyNetWorthSnapshot() async {
    final nw = netWorth;
    final snap = NetWorthSnapshot(
      id: _id('nw'),
      date: DateTime.now(),
      liquidCashIdr: nw.liquidCashIdr,
      shortTermDebtIdr: nw.shortTermDebtIdr,
      portfolioIdr: nw.portfolioIdr,
      longTermDebtIdr: nw.longTermDebtIdr,
      netWorthIdr: nw.trueNetWorthIdr,
    );
    await _repo.insertNetWorthSnapshot(snap);
    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: _snapshot.transactions,
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: [..._snapshot.snapshots, snap],
      csvPresets: _snapshot.csvPresets,
    );
    notifyListeners();
    return snap;
  }

  // --- Market Prices, CSV Import, OCR & Encrypted Backups ---

  Future<PriceRefreshReport> refreshMarketPrices() async {
    _refreshingPrices = true;
    notifyListeners();
    try {
      final (updates, report) =
          await _priceService.refreshAll(_snapshot.assets);
      if (report.newUsdIdrRate != null) {
        await updateConfig(
          _snapshot.config.copyWith(usdIdrRate: report.newUsdIdrRate),
        );
      }
      for (final entry in updates.entries) {
        await updateAssetPrice(entry.key, entry.value);
      }
      return report;
    } finally {
      _refreshingPrices = false;
      notifyListeners();
    }
  }

  Future<CsvImportResult> importCsv({
    required String rawCsv,
    required CsvPreset preset,
    bool savePreset = true,
  }) async {
    final account = _snapshot.accounts.firstWhere(
      (a) => a.id == preset.defaultAccountId,
    );
    final preview = CsvImporterService.inspect(
      rawCsv,
      hasHeader: preset.hasHeader,
    );
    final existingFps = _snapshot.transactions
        .map(
          (t) => CsvImporterService.txFingerprint(
            t.date,
            t.amountMinor,
            t.merchant,
          ),
        )
        .toSet();

    final result = CsvImporterService.mapRows(
      rows: preview.rows,
      preset: preset,
      account: account,
      existingFingerprints: existingFps,
    );

    for (final tx in result.transactions) {
      await _repo.insertTransaction(tx);
    }
    var nextPresets = _snapshot.csvPresets;
    if (savePreset) {
      await _repo.upsertCsvPreset(preset);
      nextPresets = [
        ..._snapshot.csvPresets.where((p) => p.id != preset.id),
        preset,
      ];
    }

    _snapshot = FinanceSnapshot(
      config: _snapshot.config,
      accounts: _snapshot.accounts,
      transactions: [...result.transactions, ..._snapshot.transactions],
      installments: _snapshot.installments,
      budgets: _snapshot.budgets,
      assets: _snapshot.assets,
      activities: _snapshot.activities,
      liabilities: _snapshot.liabilities,
      snapshots: _snapshot.snapshots,
      csvPresets: nextPresets,
    );
    notifyListeners();
    return result;
  }

  Future<ParsedReceipt> scanReceiptBytes({
    required List<int> bytes,
    required String mimeType,
  }) async {
    final apiKey = await security.readOcrApiKey() ?? '';
    return _ocrService.parseReceiptImage(
      imageBytes: bytes,
      mimeType: mimeType,
      config: _snapshot.config,
      apiKey: apiKey,
    );
  }

  Future<String> exportEncryptedBackup(String passphrase) =>
      BackupCryptoService.encryptSnapshot(_snapshot, passphrase);

  Future<void> restoreEncryptedBackup(
    String rawEnvelope,
    String passphrase,
  ) async {
    final restored =
        await BackupCryptoService.decryptSnapshot(rawEnvelope, passphrase);
    await _repo.replaceAll(restored);
    _snapshot = restored;
    notifyListeners();
  }

  String exportTransactionsCsv() =>
      BackupCryptoService.exportTransactionsCsv(_snapshot);
}
