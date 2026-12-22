import '../money/money_math.dart';

enum CashAccountType { bank, ewallet, cash, creditCard, payLater }

extension CashAccountTypeX on CashAccountType {
  bool get isLiability =>
      this == CashAccountType.creditCard || this == CashAccountType.payLater;

  String get label => switch (this) {
        CashAccountType.bank => 'Bank',
        CashAccountType.ewallet => 'E-Wallet / QRIS',
        CashAccountType.cash => 'Cash',
        CashAccountType.creditCard => 'Credit Card',
        CashAccountType.payLater => 'PayLater / Cicilan',
      };
}

enum CashTxType {
  expense,
  income,
  transfer,
  investmentFunding,
  ccPayment,
  installmentBill,
}

extension CashTxTypeX on CashTxType {
  String get label => switch (this) {
        CashTxType.expense => 'Expense',
        CashTxType.income => 'Income',
        CashTxType.transfer => 'Transfer',
        CashTxType.investmentFunding => 'Investment Funding',
        CashTxType.ccPayment => 'Card Payment',
        CashTxType.installmentBill => 'Cicilan Bill',
      };
}

enum AssetClass {
  idxStock,
  reksadana,
  sbnBond,
  gold,
  usEquity,
  crypto,
  realEstate,
}

extension AssetClassX on AssetClass {
  String get label => switch (this) {
        AssetClass.idxStock => 'IDX Stocks',
        AssetClass.reksadana => 'Reksadana',
        AssetClass.sbnBond => 'SBN / Bonds',
        AssetClass.gold => 'Gold',
        AssetClass.usEquity => 'US Stocks / ETF',
        AssetClass.crypto => 'Crypto',
        AssetClass.realEstate => 'Property',
      };
}

enum ActivityType { buy, sell, dividend, fee, tax }

enum LiabilityType { kpr, vehicleLoan, personalLoan, other }

class AppConfig {
  const AppConfig({
    required this.usdIdrRate,
    required this.biometricLockEnabled,
    required this.darkMode,
    required this.ocrProvider,
    required this.ocrModel,
    required this.ocrBaseUrl,
    required this.fireAnnualExpenseIdr,
    required this.fireSafeWithdrawalBps,
    required this.fireExpectedReturnBps,
  });

  final int usdIdrRate;
  final bool biometricLockEnabled;
  final bool darkMode;
  final String ocrProvider; // gemini | openrouter | openai
  final String ocrModel;
  final String ocrBaseUrl;
  final int fireAnnualExpenseIdr;
  final int fireSafeWithdrawalBps; // 400 = 4.00%
  final int fireExpectedReturnBps; // 800 = 8.00%

  factory AppConfig.defaults() => const AppConfig(
        usdIdrRate: 16200,
        biometricLockEnabled: false,
        darkMode: true,
        ocrProvider: 'gemini',
        ocrModel: 'gemini-2.5-flash',
        ocrBaseUrl: 'https://generativelanguage.googleapis.com/v1beta',
        fireAnnualExpenseIdr: 120000000,
        fireSafeWithdrawalBps: 400,
        fireExpectedReturnBps: 800,
      );

  AppConfig copyWith({
    int? usdIdrRate,
    bool? biometricLockEnabled,
    bool? darkMode,
    String? ocrProvider,
    String? ocrModel,
    String? ocrBaseUrl,
    int? fireAnnualExpenseIdr,
    int? fireSafeWithdrawalBps,
    int? fireExpectedReturnBps,
  }) {
    return AppConfig(
      usdIdrRate: usdIdrRate ?? this.usdIdrRate,
      biometricLockEnabled: biometricLockEnabled ?? this.biometricLockEnabled,
      darkMode: darkMode ?? this.darkMode,
      ocrProvider: ocrProvider ?? this.ocrProvider,
      ocrModel: ocrModel ?? this.ocrModel,
      ocrBaseUrl: ocrBaseUrl ?? this.ocrBaseUrl,
      fireAnnualExpenseIdr: fireAnnualExpenseIdr ?? this.fireAnnualExpenseIdr,
      fireSafeWithdrawalBps:
          fireSafeWithdrawalBps ?? this.fireSafeWithdrawalBps,
      fireExpectedReturnBps:
          fireExpectedReturnBps ?? this.fireExpectedReturnBps,
    );
  }

  Map<String, dynamic> toMap() => {
        'usd_idr_rate': usdIdrRate,
        'biometric_lock': biometricLockEnabled ? 1 : 0,
        'dark_mode': darkMode ? 1 : 0,
        'ocr_provider': ocrProvider,
        'ocr_model': ocrModel,
        'ocr_base_url': ocrBaseUrl,
        'fire_annual_expense_idr': fireAnnualExpenseIdr,
        'fire_swr_bps': fireSafeWithdrawalBps,
        'fire_return_bps': fireExpectedReturnBps,
      };

  factory AppConfig.fromMap(Map<String, dynamic> m) => AppConfig(
        usdIdrRate: (m['usd_idr_rate'] as num?)?.toInt() ?? 16200,
        biometricLockEnabled: (m['biometric_lock'] as num?)?.toInt() == 1,
        darkMode: (m['dark_mode'] as num?)?.toInt() != 0,
        ocrProvider: m['ocr_provider'] as String? ?? 'gemini',
        ocrModel: m['ocr_model'] as String? ?? 'gemini-2.5-flash',
        ocrBaseUrl: m['ocr_base_url'] as String? ??
            'https://generativelanguage.googleapis.com/v1beta',
        fireAnnualExpenseIdr:
            (m['fire_annual_expense_idr'] as num?)?.toInt() ?? 120000000,
        fireSafeWithdrawalBps: (m['fire_swr_bps'] as num?)?.toInt() ?? 400,
        fireExpectedReturnBps: (m['fire_return_bps'] as num?)?.toInt() ?? 800,
      );
}

class CashAccount {
  const CashAccount({
    required this.id,
    required this.name,
    required this.institution,
    required this.type,
    required this.currency,
    required this.openingBalanceMinor,
    this.creditLimitMinor = 0,
    this.statementDay = 25,
    this.dueDay = 10,
  });

  final String id;
  final String name;
  final String institution;
  final CashAccountType type;
  final CurrencyCode currency;
  final int openingBalanceMinor;
  final int creditLimitMinor;
  final int statementDay;
  final int dueDay;

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'institution': institution,
        'type': type.name,
        'currency': currency.name,
        'opening_balance_minor': openingBalanceMinor,
        'credit_limit_minor': creditLimitMinor,
        'statement_day': statementDay,
        'due_day': dueDay,
      };

  factory CashAccount.fromMap(Map<String, dynamic> m) => CashAccount(
        id: m['id'] as String,
        name: m['name'] as String,
        institution: m['institution'] as String? ?? '',
        type: CashAccountType.values.firstWhere(
          (e) => e.name == m['type'],
          orElse: () => CashAccountType.bank,
        ),
        currency: CurrencyCode.values.firstWhere(
          (e) => e.name == m['currency'],
          orElse: () => CurrencyCode.idr,
        ),
        openingBalanceMinor: (m['opening_balance_minor'] as num).toInt(),
        creditLimitMinor: (m['credit_limit_minor'] as num?)?.toInt() ?? 0,
        statementDay: (m['statement_day'] as num?)?.toInt() ?? 25,
        dueDay: (m['due_day'] as num?)?.toInt() ?? 10,
      );
}

class CashTransaction {
  const CashTransaction({
    required this.id,
    required this.accountId,
    this.toAccountId,
    required this.type,
    required this.amountMinor,
    required this.currency,
    required this.category,
    required this.merchant,
    required this.date,
    this.note = '',
    this.installmentPlanId,
    this.source = 'manual',
  });

  final String id;
  final String accountId;
  final String? toAccountId;
  final CashTxType type;
  final int amountMinor;
  final CurrencyCode currency;
  final String category;
  final String merchant;
  final DateTime date;
  final String note;
  final String? installmentPlanId;
  final String source;

  Map<String, dynamic> toMap() => {
        'id': id,
        'account_id': accountId,
        'to_account_id': toAccountId,
        'type': type.name,
        'amount_minor': amountMinor,
        'currency': currency.name,
        'category': category,
        'merchant': merchant,
        'date_iso': date.toIso8601String(),
        'note': note,
        'installment_plan_id': installmentPlanId,
        'source': source,
      };

  factory CashTransaction.fromMap(Map<String, dynamic> m) => CashTransaction(
        id: m['id'] as String,
        accountId: m['account_id'] as String,
        toAccountId: m['to_account_id'] as String?,
        type: CashTxType.values.firstWhere(
          (e) => e.name == m['type'],
          orElse: () => CashTxType.expense,
        ),
        amountMinor: (m['amount_minor'] as num).toInt(),
        currency: CurrencyCode.values.firstWhere(
          (e) => e.name == m['currency'],
          orElse: () => CurrencyCode.idr,
        ),
        category: m['category'] as String? ?? 'General',
        merchant: m['merchant'] as String? ?? '',
        date: DateTime.parse(m['date_iso'] as String),
        note: m['note'] as String? ?? '',
        installmentPlanId: m['installment_plan_id'] as String?,
        source: m['source'] as String? ?? 'manual',
      );
}

/// True liability + monthly cashflow split for Indonesian credit-card cicilan / PayLater.
class InstallmentPlan {
  const InstallmentPlan({
    required this.id,
    required this.accountId,
    required this.title,
    required this.totalPrincipalMinor,
    required this.monthlyPaymentMinor,
    required this.totalMonths,
    required this.paidMonths,
    required this.startDate,
    required this.category,
    this.note = '',
  });

  final String id;
  final String accountId;
  final String title;
  final int totalPrincipalMinor;
  final int monthlyPaymentMinor;
  final int totalMonths;
  final int paidMonths;
  final DateTime startDate;
  final String category;
  final String note;

  int get remainingMonths => (totalMonths - paidMonths).clamp(0, totalMonths);

  int get remainingPrincipalMinor {
    if (remainingMonths == 0) return 0;
    final billed = paidMonths * monthlyPaymentMinor;
    return (totalPrincipalMinor - billed).clamp(0, totalPrincipalMinor);
  }

  InstallmentPlan copyWith({int? paidMonths}) => InstallmentPlan(
        id: id,
        accountId: accountId,
        title: title,
        totalPrincipalMinor: totalPrincipalMinor,
        monthlyPaymentMinor: monthlyPaymentMinor,
        totalMonths: totalMonths,
        paidMonths: paidMonths ?? this.paidMonths,
        startDate: startDate,
        category: category,
        note: note,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'account_id': accountId,
        'title': title,
        'total_principal_minor': totalPrincipalMinor,
        'monthly_payment_minor': monthlyPaymentMinor,
        'total_months': totalMonths,
        'paid_months': paidMonths,
        'start_date_iso': startDate.toIso8601String(),
        'category': category,
        'note': note,
      };

  factory InstallmentPlan.fromMap(Map<String, dynamic> m) => InstallmentPlan(
        id: m['id'] as String,
        accountId: m['account_id'] as String,
        title: m['title'] as String,
        totalPrincipalMinor: (m['total_principal_minor'] as num).toInt(),
        monthlyPaymentMinor: (m['monthly_payment_minor'] as num).toInt(),
        totalMonths: (m['total_months'] as num).toInt(),
        paidMonths: (m['paid_months'] as num).toInt(),
        startDate: DateTime.parse(m['start_date_iso'] as String),
        category: m['category'] as String? ?? 'Shopping',
        note: m['note'] as String? ?? '',
      );
}

class CategoryBudget {
  const CategoryBudget({
    required this.category,
    required this.monthlyLimitMinor,
  });

  final String category;
  final int monthlyLimitMinor;

  Map<String, dynamic> toMap() => {
        'category': category,
        'monthly_limit_minor': monthlyLimitMinor,
      };

  factory CategoryBudget.fromMap(Map<String, dynamic> m) => CategoryBudget(
        category: m['category'] as String,
        monthlyLimitMinor: (m['monthly_limit_minor'] as num).toInt(),
      );
}

class InvestmentAsset {
  const InvestmentAsset({
    required this.id,
    required this.symbol,
    required this.name,
    required this.assetClass,
    required this.broker,
    required this.currency,
    required this.currentPriceMinor,
    required this.lastPriceUpdatedAt,
  });

  final String id;
  final String symbol;
  final String name;
  final AssetClass assetClass;
  final String broker;
  final CurrencyCode currency;
  final int currentPriceMinor;
  final DateTime lastPriceUpdatedAt;

  InvestmentAsset copyWith({
    int? currentPriceMinor,
    DateTime? lastPriceUpdatedAt,
  }) =>
      InvestmentAsset(
        id: id,
        symbol: symbol,
        name: name,
        assetClass: assetClass,
        broker: broker,
        currency: currency,
        currentPriceMinor: currentPriceMinor ?? this.currentPriceMinor,
        lastPriceUpdatedAt: lastPriceUpdatedAt ?? this.lastPriceUpdatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'symbol': symbol,
        'name': name,
        'asset_class': assetClass.name,
        'broker': broker,
        'currency': currency.name,
        'current_price_minor': currentPriceMinor,
        'last_price_updated_iso': lastPriceUpdatedAt.toIso8601String(),
      };

  factory InvestmentAsset.fromMap(Map<String, dynamic> m) => InvestmentAsset(
        id: m['id'] as String,
        symbol: m['symbol'] as String,
        name: m['name'] as String,
        assetClass: AssetClass.values.firstWhere(
          (e) => e.name == m['asset_class'],
          orElse: () => AssetClass.idxStock,
        ),
        broker: m['broker'] as String? ?? '',
        currency: CurrencyCode.values.firstWhere(
          (e) => e.name == m['currency'],
          orElse: () => CurrencyCode.idr,
        ),
        currentPriceMinor: (m['current_price_minor'] as num).toInt(),
        lastPriceUpdatedAt:
            DateTime.parse(m['last_price_updated_iso'] as String),
      );
}

class InvestmentActivity {
  const InvestmentActivity({
    required this.id,
    required this.assetId,
    required this.type,
    required this.quantityMicro,
    required this.unitPriceMinor,
    this.feeMinor = 0,
    this.taxMinor = 0,
    required this.date,
    this.note = '',
  });

  final String id;
  final String assetId;
  final ActivityType type;
  final int quantityMicro;
  final int unitPriceMinor;
  final int feeMinor;
  final int taxMinor;
  final DateTime date;
  final String note;

  Map<String, dynamic> toMap() => {
        'id': id,
        'asset_id': assetId,
        'type': type.name,
        'quantity_micro': quantityMicro,
        'unit_price_minor': unitPriceMinor,
        'fee_minor': feeMinor,
        'tax_minor': taxMinor,
        'date_iso': date.toIso8601String(),
        'note': note,
      };

  factory InvestmentActivity.fromMap(Map<String, dynamic> m) =>
      InvestmentActivity(
        id: m['id'] as String,
        assetId: m['asset_id'] as String,
        type: ActivityType.values.firstWhere(
          (e) => e.name == m['type'],
          orElse: () => ActivityType.buy,
        ),
        quantityMicro: (m['quantity_micro'] as num).toInt(),
        unitPriceMinor: (m['unit_price_minor'] as num).toInt(),
        feeMinor: (m['fee_minor'] as num?)?.toInt() ?? 0,
        taxMinor: (m['tax_minor'] as num?)?.toInt() ?? 0,
        date: DateTime.parse(m['date_iso'] as String),
        note: m['note'] as String? ?? '',
      );
}

class LongTermLiability {
  const LongTermLiability({
    required this.id,
    required this.name,
    required this.type,
    required this.remainingPrincipalMinor,
    required this.monthlyPaymentMinor,
    required this.interestRateBps,
    required this.currency,
  });

  final String id;
  final String name;
  final LiabilityType type;
  final int remainingPrincipalMinor;
  final int monthlyPaymentMinor;
  final int interestRateBps;
  final CurrencyCode currency;

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'type': type.name,
        'remaining_principal_minor': remainingPrincipalMinor,
        'monthly_payment_minor': monthlyPaymentMinor,
        'interest_rate_bps': interestRateBps,
        'currency': currency.name,
      };

  factory LongTermLiability.fromMap(Map<String, dynamic> m) =>
      LongTermLiability(
        id: m['id'] as String,
        name: m['name'] as String,
        type: LiabilityType.values.firstWhere(
          (e) => e.name == m['type'],
          orElse: () => LiabilityType.other,
        ),
        remainingPrincipalMinor: (m['remaining_principal_minor'] as num).toInt(),
        monthlyPaymentMinor: (m['monthly_payment_minor'] as num).toInt(),
        interestRateBps: (m['interest_rate_bps'] as num).toInt(),
        currency: CurrencyCode.values.firstWhere(
          (e) => e.name == m['currency'],
          orElse: () => CurrencyCode.idr,
        ),
      );
}

class NetWorthSnapshot {
  const NetWorthSnapshot({
    required this.id,
    required this.date,
    required this.liquidCashIdr,
    required this.shortTermDebtIdr,
    required this.portfolioIdr,
    required this.longTermDebtIdr,
    required this.netWorthIdr,
  });

  final String id;
  final DateTime date;
  final int liquidCashIdr;
  final int shortTermDebtIdr;
  final int portfolioIdr;
  final int longTermDebtIdr;
  final int netWorthIdr;

  Map<String, dynamic> toMap() => {
        'id': id,
        'date_iso': date.toIso8601String(),
        'liquid_cash_idr': liquidCashIdr,
        'short_term_debt_idr': shortTermDebtIdr,
        'portfolio_idr': portfolioIdr,
        'long_term_debt_idr': longTermDebtIdr,
        'net_worth_idr': netWorthIdr,
      };

  factory NetWorthSnapshot.fromMap(Map<String, dynamic> m) => NetWorthSnapshot(
        id: m['id'] as String,
        date: DateTime.parse(m['date_iso'] as String),
        liquidCashIdr: (m['liquid_cash_idr'] as num).toInt(),
        shortTermDebtIdr: (m['short_term_debt_idr'] as num).toInt(),
        portfolioIdr: (m['portfolio_idr'] as num).toInt(),
        longTermDebtIdr: (m['long_term_debt_idr'] as num).toInt(),
        netWorthIdr: (m['net_worth_idr'] as num).toInt(),
      );
}

class CsvPreset {
  const CsvPreset({
    required this.id,
    required this.name,
    this.delimiter = ',',
    this.hasHeader = true,
    required this.dateColumn,
    required this.descriptionColumn,
    this.amountColumn,
    this.debitColumn,
    this.creditColumn,
    this.invertSign = false,
    required this.defaultAccountId,
  });

  final String id;
  final String name;
  final String delimiter;
  final bool hasHeader;
  final int dateColumn;
  final int descriptionColumn;
  final int? amountColumn;
  final int? debitColumn;
  final int? creditColumn;
  final bool invertSign;
  final String defaultAccountId;

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'delimiter': delimiter,
        'has_header': hasHeader ? 1 : 0,
        'date_col': dateColumn,
        'desc_col': descriptionColumn,
        'amount_col': amountColumn,
        'debit_col': debitColumn,
        'credit_col': creditColumn,
        'invert_sign': invertSign ? 1 : 0,
        'default_account_id': defaultAccountId,
      };

  factory CsvPreset.fromMap(Map<String, dynamic> m) => CsvPreset(
        id: m['id'] as String,
        name: m['name'] as String,
        delimiter: m['delimiter'] as String? ?? ',',
        hasHeader: (m['has_header'] as num?)?.toInt() != 0,
        dateColumn: (m['date_col'] as num).toInt(),
        descriptionColumn: (m['desc_col'] as num).toInt(),
        amountColumn: (m['amount_col'] as num?)?.toInt(),
        debitColumn: (m['debit_col'] as num?)?.toInt(),
        creditColumn: (m['credit_col'] as num?)?.toInt(),
        invertSign: (m['invert_sign'] as num?)?.toInt() == 1,
        defaultAccountId: m['default_account_id'] as String,
      );
}

class FinanceSnapshot {
  const FinanceSnapshot({
    this.schemaVersion = 1,
    required this.config,
    required this.accounts,
    required this.transactions,
    required this.installments,
    required this.budgets,
    required this.assets,
    required this.activities,
    required this.liabilities,
    required this.snapshots,
    required this.csvPresets,
  });

  final int schemaVersion;
  final AppConfig config;
  final List<CashAccount> accounts;
  final List<CashTransaction> transactions;
  final List<InstallmentPlan> installments;
  final List<CategoryBudget> budgets;
  final List<InvestmentAsset> assets;
  final List<InvestmentActivity> activities;
  final List<LongTermLiability> liabilities;
  final List<NetWorthSnapshot> snapshots;
  final List<CsvPreset> csvPresets;

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'config': config.toMap(),
        'accounts': accounts.map((e) => e.toMap()).toList(),
        'transactions': transactions.map((e) => e.toMap()).toList(),
        'installments': installments.map((e) => e.toMap()).toList(),
        'budgets': budgets.map((e) => e.toMap()).toList(),
        'assets': assets.map((e) => e.toMap()).toList(),
        'activities': activities.map((e) => e.toMap()).toList(),
        'liabilities': liabilities.map((e) => e.toMap()).toList(),
        'snapshots': snapshots.map((e) => e.toMap()).toList(),
        'csvPresets': csvPresets.map((e) => e.toMap()).toList(),
      };

  factory FinanceSnapshot.fromJson(Map<String, dynamic> j) => FinanceSnapshot(
        schemaVersion: (j['schemaVersion'] as num?)?.toInt() ?? 1,
        config: AppConfig.fromMap(
          (j['config'] as Map<String, dynamic>?) ?? const {},
        ),
        accounts: (j['accounts'] as List<dynamic>? ?? [])
            .map((e) => CashAccount.fromMap(e as Map<String, dynamic>))
            .toList(),
        transactions: (j['transactions'] as List<dynamic>? ?? [])
            .map((e) => CashTransaction.fromMap(e as Map<String, dynamic>))
            .toList(),
        installments: (j['installments'] as List<dynamic>? ?? [])
            .map((e) => InstallmentPlan.fromMap(e as Map<String, dynamic>))
            .toList(),
        budgets: (j['budgets'] as List<dynamic>? ?? [])
            .map((e) => CategoryBudget.fromMap(e as Map<String, dynamic>))
            .toList(),
        assets: (j['assets'] as List<dynamic>? ?? [])
            .map((e) => InvestmentAsset.fromMap(e as Map<String, dynamic>))
            .toList(),
        activities: (j['activities'] as List<dynamic>? ?? [])
            .map((e) => InvestmentActivity.fromMap(e as Map<String, dynamic>))
            .toList(),
        liabilities: (j['liabilities'] as List<dynamic>? ?? [])
            .map((e) => LongTermLiability.fromMap(e as Map<String, dynamic>))
            .toList(),
        snapshots: (j['snapshots'] as List<dynamic>? ?? [])
            .map((e) => NetWorthSnapshot.fromMap(e as Map<String, dynamic>))
            .toList(),
        csvPresets: (j['csvPresets'] as List<dynamic>? ?? [])
            .map((e) => CsvPreset.fromMap(e as Map<String, dynamic>))
            .toList(),
      );

  factory FinanceSnapshot.starter({DateTime? now}) {
    final today = now ?? DateTime.now();
    final d = DateTime(today.year, today.month, today.day);
    return FinanceSnapshot(
      config: AppConfig.defaults(),
      accounts: const [
        CashAccount(
          id: 'acc_bca',
          name: 'BCA Tahapan',
          institution: 'BCA',
          type: CashAccountType.bank,
          currency: CurrencyCode.idr,
          openingBalanceMinor: 28500000,
        ),
        CashAccount(
          id: 'acc_jago',
          name: 'Bank Jago Pocket',
          institution: 'Bank Jago',
          type: CashAccountType.bank,
          currency: CurrencyCode.idr,
          openingBalanceMinor: 9200000,
        ),
        CashAccount(
          id: 'acc_gopay',
          name: 'GoPay / QRIS',
          institution: 'GoPay',
          type: CashAccountType.ewallet,
          currency: CurrencyCode.idr,
          openingBalanceMinor: 1650000,
        ),
        CashAccount(
          id: 'acc_cash',
          name: 'Cash Wallet',
          institution: 'Cash',
          type: CashAccountType.cash,
          currency: CurrencyCode.idr,
          openingBalanceMinor: 850000,
        ),
        CashAccount(
          id: 'acc_cc_bca',
          name: 'BCA Everyday Card',
          institution: 'BCA',
          type: CashAccountType.creditCard,
          currency: CurrencyCode.idr,
          openingBalanceMinor: 0,
          creditLimitMinor: 30000000,
          statementDay: 20,
          dueDay: 8,
        ),
      ],
      transactions: [
        CashTransaction(
          id: 'tx_sal',
          accountId: 'acc_bca',
          type: CashTxType.income,
          amountMinor: 18500000,
          currency: CurrencyCode.idr,
          category: 'Salary',
          merchant: 'Monthly Payroll',
          date: d.subtract(const Duration(days: 8)),
        ),
        CashTransaction(
          id: 'tx_food',
          accountId: 'acc_gopay',
          type: CashTxType.expense,
          amountMinor: 145000,
          currency: CurrencyCode.idr,
          category: 'Food & Dining',
          merchant: 'QRIS Lunch & Coffee',
          date: d.subtract(const Duration(days: 1)),
        ),
        CashTransaction(
          id: 'tx_fuel',
          accountId: 'acc_cc_bca',
          type: CashTxType.expense,
          amountMinor: 380000,
          currency: CurrencyCode.idr,
          category: 'Transport',
          merchant: 'SPBU Pertamax',
          date: d.subtract(const Duration(days: 2)),
        ),
        CashTransaction(
          id: 'tx_inv',
          accountId: 'acc_bca',
          type: CashTxType.investmentFunding,
          amountMinor: 3500000,
          currency: CurrencyCode.idr,
          category: 'Investment Funding',
          merchant: 'Top-up Stockbit RDN',
          date: d.subtract(const Duration(days: 5)),
          note: 'Transit to portfolio — excluded from spending budget',
        ),
      ],
      installments: [
        InstallmentPlan(
          id: 'inst_phone',
          accountId: 'acc_cc_bca',
          title: 'Xiaomi 15T 0% Cicilan',
          totalPrincipalMinor: 7200000,
          monthlyPaymentMinor: 600000,
          totalMonths: 12,
          paidMonths: 2,
          startDate: d.subtract(const Duration(days: 60)),
          category: 'Gadgets',
          note: 'Remaining Rp 6,000,000 reduces CC limit & Net Worth immediately',
        ),
      ],
      budgets: const [
        CategoryBudget(category: 'Food & Dining', monthlyLimitMinor: 3000000),
        CategoryBudget(category: 'Transport', monthlyLimitMinor: 1500000),
        CategoryBudget(category: 'Bills & Utilities', monthlyLimitMinor: 2000000),
        CategoryBudget(category: 'Gadgets', monthlyLimitMinor: 1000000),
      ],
      assets: [
        InvestmentAsset(
          id: 'ast_bbca',
          symbol: 'BBCA.JK',
          name: 'Bank Central Asia',
          assetClass: AssetClass.idxStock,
          broker: 'Stockbit',
          currency: CurrencyCode.idr,
          currentPriceMinor: 10250,
          lastPriceUpdatedAt: d,
        ),
        InvestmentAsset(
          id: 'ast_rdpu',
          symbol: 'SUCOR-MM',
          name: 'Sucorinvest Money Market',
          assetClass: AssetClass.reksadana,
          broker: 'Bibit',
          currency: CurrencyCode.idr,
          currentPriceMinor: 1890,
          lastPriceUpdatedAt: d,
        ),
        InvestmentAsset(
          id: 'ast_voo',
          symbol: 'VOO',
          name: 'Vanguard S&P 500 ETF',
          assetClass: AssetClass.usEquity,
          broker: 'IBKR / Pluang',
          currency: CurrencyCode.usd,
          currentPriceMinor: 56200, // $562.00
          lastPriceUpdatedAt: d,
        ),
        InvestmentAsset(
          id: 'ast_btc',
          symbol: 'BTC',
          name: 'Bitcoin',
          assetClass: AssetClass.crypto,
          broker: 'Cold Wallet',
          currency: CurrencyCode.usd,
          currentPriceMinor: 9450000, // $94,500.00
          lastPriceUpdatedAt: d,
        ),
        InvestmentAsset(
          id: 'ast_gold',
          symbol: 'ANTAM-G',
          name: 'Antam Gold (grams)',
          assetClass: AssetClass.gold,
          broker: 'Pegadaian / Safe',
          currency: CurrencyCode.idr,
          currentPriceMinor: 1560000,
          lastPriceUpdatedAt: d,
        ),
      ],
      activities: [
        InvestmentActivity(
          id: 'act_1',
          assetId: 'ast_bbca',
          type: ActivityType.buy,
          quantityMicro: QuantityScale.fromDouble(2500), // 25 lots = 2500 shares
          unitPriceMinor: 9400,
          feeMinor: 35000,
          date: d.subtract(const Duration(days: 120)),
        ),
        InvestmentActivity(
          id: 'act_2',
          assetId: 'ast_rdpu',
          type: ActivityType.buy,
          quantityMicro: QuantityScale.fromDouble(12000),
          unitPriceMinor: 1810,
          date: d.subtract(const Duration(days: 90)),
        ),
        InvestmentActivity(
          id: 'act_3',
          assetId: 'ast_voo',
          type: ActivityType.buy,
          quantityMicro: QuantityScale.fromDouble(4.5),
          unitPriceMinor: 51000,
          feeMinor: 150,
          date: d.subtract(const Duration(days: 150)),
        ),
        InvestmentActivity(
          id: 'act_4',
          assetId: 'ast_btc',
          type: ActivityType.buy,
          quantityMicro: QuantityScale.fromDouble(0.035),
          unitPriceMinor: 7800000,
          date: d.subtract(const Duration(days: 180)),
        ),
        InvestmentActivity(
          id: 'act_5',
          assetId: 'ast_gold',
          type: ActivityType.buy,
          quantityMicro: QuantityScale.fromDouble(10),
          unitPriceMinor: 1380000,
          date: d.subtract(const Duration(days: 200)),
        ),
      ],
      liabilities: const [],
      snapshots: [
        NetWorthSnapshot(
          id: 'nw_prev_2',
          date: d.subtract(const Duration(days: 60)),
          liquidCashIdr: 41000000,
          shortTermDebtIdr: 7200000,
          portfolioIdr: 138000000,
          longTermDebtIdr: 0,
          netWorthIdr: 171800000,
        ),
        NetWorthSnapshot(
          id: 'nw_prev_1',
          date: d.subtract(const Duration(days: 30)),
          liquidCashIdr: 49000000,
          shortTermDebtIdr: 6800000,
          portfolioIdr: 147500000,
          longTermDebtIdr: 0,
          netWorthIdr: 189700000,
        ),
      ],
      csvPresets: const [],
    );
  }
}
