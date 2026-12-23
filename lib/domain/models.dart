// Pure Dart domain models matching `docs/SQLITE_SCHEMA_V3.sql` 1-to-1.
// ZERO Flutter UI imports. All IDR amounts are exact `int`.

enum AccountType {
  bank('bank', 'Bank'),
  ewallet('ewallet', 'E-Wallet'),
  cash('cash', 'Cash'),
  cc('cc', 'Credit Card'),
  clearing('clearing', 'Clearing Rail'),
  rdn('rdn', 'RDN / RDL'),
  fixedAsset('fixed_asset', 'Fixed Asset'),
  loan('loan', 'Loan');

  const AccountType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isLiquid =>
      this == AccountType.bank ||
      this == AccountType.ewallet ||
      this == AccountType.cash;

  bool get isLiability =>
      this == AccountType.cc || this == AccountType.loan;

  static AccountType fromDb(String? v) => AccountType.values.firstWhere(
        (e) => e.dbValue == v || e.name == v,
        orElse: () => AccountType.bank,
      );
}

enum Currency {
  idr('IDR'),
  usd('USD');

  const Currency(this.dbValue);
  final String dbValue;

  static Currency fromDb(String? v) =>
      (v?.toUpperCase() == 'USD') ? Currency.usd : Currency.idr;
}

enum OwnerScope {
  personal('personal', 'Personal'),
  household('household', 'Household'),
  familySupport('family_support', 'Family Support');

  const OwnerScope(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static OwnerScope fromDb(String? v) => OwnerScope.values.firstWhere(
        (e) => e.dbValue == v || e.name == v,
        orElse: () => OwnerScope.personal,
      );
}

enum CategoryGroup {
  expense('expense'),
  income('income'),
  transfer('transfer'),
  fee('fee'),
  reconciliation('reconciliation');

  const CategoryGroup(this.dbValue);
  final String dbValue;

  static CategoryGroup fromDb(String? v) => CategoryGroup.values.firstWhere(
        (e) => e.dbValue == v || e.name == v,
        orElse: () => CategoryGroup.expense,
      );
}

enum HouseholdLens {
  me('me', 'Me'),
  partner('partner', 'Partner'),
  household('household', 'Household');

  const HouseholdLens(this.dbValue, this.label);
  final String dbValue;
  final String label;
}

enum TxType {
  expense('expense', 'Expense'),
  income('income', 'Income'),
  transfer('transfer', 'Transfer'),
  ccPayment('cc_payment', 'CC Payment'),
  investmentFunding('investment_funding', 'Invest RDN'),
  rdnWithdrawal('rdn_withdrawal', 'RDN Withdraw'),
  dividend('dividend', 'Dividend'),
  p2pYield('p2p_yield', 'P2P Yield'),
  installmentBill('installment_bill', 'Cicilan Bill'),
  reconciliationAdj('reconciliation_adj', 'Reconcile Drift'),
  spouseTransfer('spouse_transfer', 'Spouse Transfer');

  const TxType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isInflow =>
      this == TxType.income ||
      this == TxType.dividend ||
      this == TxType.p2pYield;

  bool get isBalanceSheetTransfer =>
      this == TxType.transfer ||
      this == TxType.ccPayment ||
      this == TxType.investmentFunding ||
      this == TxType.rdnWithdrawal;

  static TxType fromDb(String? v) => TxType.values.firstWhere(
        (e) => e.dbValue == v || e.name == v,
        orElse: () => TxType.expense,
      );
}

enum TxSource {
  manual('manual'),
  ocr('ocr'),
  csv('csv'),
  notification('notification'),
  cicilan('cicilan'),
  recurring('recurring'),
  reconciliation('reconciliation');

  const TxSource(this.dbValue);
  final String dbValue;

  static TxSource fromDb(String? v) => TxSource.values.firstWhere(
        (e) => e.dbValue == v || e.name == v,
        orElse: () => TxSource.manual,
      );
}

enum PortfolioAssetClass {
  idxStocks('IDX Stocks'),
  usGlobal('US / Global'),
  reksadanaSbn('Reksadana & SBN'),
  crypto('Crypto'),
  p2pLending('P2P Lending'),
  gold('Gold');

  const PortfolioAssetClass(this.dbValue);
  final String dbValue;

  static PortfolioAssetClass fromDb(String? v) =>
      PortfolioAssetClass.values.firstWhere(
        (e) => e.dbValue == v || e.name == v,
        orElse: () => PortfolioAssetClass.idxStocks,
      );
}

enum PortfolioActivityType {
  buy('BUY'),
  sell('SELL'),
  dividend('DIVIDEND'),
  fee('FEE'),
  tax('TAX');

  const PortfolioActivityType(this.dbValue);
  final String dbValue;

  static PortfolioActivityType fromDb(String? v) =>
      PortfolioActivityType.values.firstWhere(
        (e) => e.dbValue == v?.toUpperCase() || e.name == v?.toLowerCase(),
        orElse: () => PortfolioActivityType.buy,
      );
}

enum PendingCaptureStatus {
  pending('pending'),
  approved('approved'),
  dismissed('dismissed');

  const PendingCaptureStatus(this.dbValue);
  final String dbValue;

  static PendingCaptureStatus fromDb(String? v) =>
      PendingCaptureStatus.values.firstWhere(
        (e) => e.dbValue == v,
        orElse: () => PendingCaptureStatus.pending,
      );
}

enum RecordVisibility {
  shared('shared', 'Shared'),
  private('private', 'Private');

  const RecordVisibility(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static RecordVisibility fromDb(String? v) => RecordVisibility.values.firstWhere(
        (e) => e.dbValue == v || e.name == v,
        orElse: () => RecordVisibility.shared,
      );
}

enum PendingOpType {
  upsert('upsert'),
  delete('delete');

  const PendingOpType(this.dbValue);
  final String dbValue;

  static PendingOpType fromDb(String? v) => PendingOpType.values.firstWhere(
        (e) => e.dbValue == v || e.name == v,
        orElse: () => PendingOpType.upsert,
      );
}

enum PendingOpStatus {
  pending('pending'),
  inFlight('in_flight'),
  synced('synced'),
  failed('failed');

  const PendingOpStatus(this.dbValue);
  final String dbValue;

  static PendingOpStatus fromDb(String? v) => PendingOpStatus.values.firstWhere(
        (e) => e.dbValue == v || e.name == v,
        orElse: () => PendingOpStatus.pending,
      );
}

class NaivesSettings {
  const NaivesSettings({
    this.usdIdr = 16200,
    this.fireAnnualExpenseIdr = 108000000,
    this.coreMonthlyBudgetIdr = 7650000,
    this.themeMode = 'sumi', // sumi | washi
    this.mascotMode = 'sticker', // sticker | svg
    this.privacyMode = false,
    this.excludeFamilyFromFire = true,
    this.biometricLock = false,
    this.ocrProvider = 'gemini',
    this.ocrModel = 'gemini-2.5-flash',
    this.ocrBaseUrl = 'https://generativelanguage.googleapis.com/v1beta',
    this.autoCaptureEnabled = false,
    this.householdSyncEnabled = false,
    this.hyperosBatteryVerified = false,
    this.notificationsEnabled = true,
    this.householdId,
    this.ownerUserId,
    this.lastSyncMs = 0,
    this.lastServerSyncMs = 0,
    this.syncCursorsJson = '{}',
    this.serverClockOffsetMs = 0,
    this.ledgerEpoch = 0,
    this.actorDisplayName = '',
  });

  final int usdIdr;
  final int fireAnnualExpenseIdr;
  final int coreMonthlyBudgetIdr;
  final String themeMode;
  final String mascotMode;
  final bool privacyMode;
  final bool excludeFamilyFromFire;
  final bool biometricLock;
  final String ocrProvider;
  final String ocrModel;
  final String ocrBaseUrl;
  final bool autoCaptureEnabled;
  final bool householdSyncEnabled;
  final bool hyperosBatteryVerified;
  final bool notificationsEnabled;
  final String? householdId;
  final String? ownerUserId;
  final int lastSyncMs;
  final int lastServerSyncMs;
  final String syncCursorsJson;
  final int serverClockOffsetMs;
  final int ledgerEpoch;
  final String actorDisplayName;

  bool get isSumiDark => themeMode != 'washi';
  bool get preferLineSticker => mascotMode != 'svg';

  NaivesSettings copyWith({
    int? usdIdr,
    int? fireAnnualExpenseIdr,
    int? coreMonthlyBudgetIdr,
    String? themeMode,
    String? mascotMode,
    bool? privacyMode,
    bool? excludeFamilyFromFire,
    bool? biometricLock,
    String? ocrProvider,
    String? ocrModel,
    String? ocrBaseUrl,
    bool? autoCaptureEnabled,
    bool? householdSyncEnabled,
    bool? hyperosBatteryVerified,
    bool? notificationsEnabled,
    String? householdId,
    bool clearHouseholdId = false,
    String? ownerUserId,
    bool clearOwnerUserId = false,
    int? lastSyncMs,
    int? lastServerSyncMs,
    String? syncCursorsJson,
    int? serverClockOffsetMs,
    int? ledgerEpoch,
    String? actorDisplayName,
  }) {
    return NaivesSettings(
      usdIdr: usdIdr ?? this.usdIdr,
      fireAnnualExpenseIdr: fireAnnualExpenseIdr ?? this.fireAnnualExpenseIdr,
      coreMonthlyBudgetIdr: coreMonthlyBudgetIdr ?? this.coreMonthlyBudgetIdr,
      themeMode: themeMode ?? this.themeMode,
      mascotMode: mascotMode ?? this.mascotMode,
      privacyMode: privacyMode ?? this.privacyMode,
      excludeFamilyFromFire:
          excludeFamilyFromFire ?? this.excludeFamilyFromFire,
      biometricLock: biometricLock ?? this.biometricLock,
      ocrProvider: ocrProvider ?? this.ocrProvider,
      ocrModel: ocrModel ?? this.ocrModel,
      ocrBaseUrl: ocrBaseUrl ?? this.ocrBaseUrl,
      autoCaptureEnabled: autoCaptureEnabled ?? this.autoCaptureEnabled,
      householdSyncEnabled: householdSyncEnabled ?? this.householdSyncEnabled,
      hyperosBatteryVerified:
          hyperosBatteryVerified ?? this.hyperosBatteryVerified,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      householdId: clearHouseholdId ? null : (householdId ?? this.householdId),
      ownerUserId: clearOwnerUserId ? null : (ownerUserId ?? this.ownerUserId),
      lastSyncMs: lastSyncMs ?? this.lastSyncMs,
      lastServerSyncMs: lastServerSyncMs ?? this.lastServerSyncMs,
      syncCursorsJson: syncCursorsJson ?? this.syncCursorsJson,
      serverClockOffsetMs: serverClockOffsetMs ?? this.serverClockOffsetMs,
      ledgerEpoch: ledgerEpoch ?? this.ledgerEpoch,
      actorDisplayName: actorDisplayName ?? this.actorDisplayName,
    );
  }

  Map<String, String> toKeyValues() => {
        'usd_idr': usdIdr.toString(),
        'fire_annual_expense_idr': fireAnnualExpenseIdr.toString(),
        'core_monthly_budget_idr': coreMonthlyBudgetIdr.toString(),
        'theme_mode': themeMode,
        'mascot_mode': mascotMode,
        'privacy_mode': privacyMode ? '1' : '0',
        'exclude_family_from_fire': excludeFamilyFromFire ? '1' : '0',
        'biometric_lock': biometricLock ? '1' : '0',
        'ocr_provider': ocrProvider,
        'ocr_model': ocrModel,
        'ocr_base_url': ocrBaseUrl,
        'auto_capture_enabled': autoCaptureEnabled ? '1' : '0',
        'household_sync_enabled': householdSyncEnabled ? '1' : '0',
        'hyperos_battery_verified': hyperosBatteryVerified ? '1' : '0',
        'notifications_enabled': notificationsEnabled ? '1' : '0',
        if (householdId != null && householdId!.isNotEmpty)
          'household_id': householdId!,
        if (ownerUserId != null && ownerUserId!.isNotEmpty)
          'owner_user_id': ownerUserId!,
        'last_sync_ms': lastSyncMs.toString(),
        'last_server_sync_ms': lastServerSyncMs.toString(),
        'sync_cursors_json': syncCursorsJson,
        'server_clock_offset_ms': serverClockOffsetMs.toString(),
        'ledger_epoch': ledgerEpoch.toString(),
        if (actorDisplayName.isNotEmpty) 'actor_display_name': actorDisplayName,
      };

  factory NaivesSettings.fromKeyValues(Map<String, String> kv) {
    final modelRaw = kv['ocr_model'] ?? 'gemini-2.5-flash';
    final validModel =
        (modelRaw.isEmpty || modelRaw.contains('1.5')) ? 'gemini-2.5-flash' : modelRaw;
    final hh = kv['household_id'];
    final owner = kv['owner_user_id'];
    return NaivesSettings(
      usdIdr: int.tryParse(kv['usd_idr'] ?? '') ?? 16200,
      fireAnnualExpenseIdr:
          int.tryParse(kv['fire_annual_expense_idr'] ?? '') ?? 108000000,
      coreMonthlyBudgetIdr:
          int.tryParse(kv['core_monthly_budget_idr'] ?? '') ?? 7650000,
      themeMode: kv['theme_mode'] ?? 'sumi',
      mascotMode: kv['mascot_mode'] ?? 'sticker',
      privacyMode: kv['privacy_mode'] == '1',
      excludeFamilyFromFire: kv['exclude_family_from_fire'] != '0',
      biometricLock: kv['biometric_lock'] == '1',
      ocrProvider: kv['ocr_provider'] ?? 'gemini',
      ocrModel: validModel,
      ocrBaseUrl: kv['ocr_base_url'] ??
          'https://generativelanguage.googleapis.com/v1beta',
      autoCaptureEnabled: kv['auto_capture_enabled'] == '1',
      householdSyncEnabled: kv['household_sync_enabled'] == '1',
      hyperosBatteryVerified: kv['hyperos_battery_verified'] == '1',
      notificationsEnabled: kv['notifications_enabled'] != '0',
      householdId: (hh == null || hh.isEmpty) ? null : hh,
      ownerUserId: (owner == null || owner.isEmpty) ? null : owner,
      lastSyncMs: int.tryParse(kv['last_sync_ms'] ?? '') ?? 0,
      lastServerSyncMs: int.tryParse(kv['last_server_sync_ms'] ?? '') ?? 0,
      syncCursorsJson: kv['sync_cursors_json'] ?? '{}',
      serverClockOffsetMs: int.tryParse(kv['server_clock_offset_ms'] ?? '') ?? 0,
      ledgerEpoch: int.tryParse(kv['ledger_epoch'] ?? '') ?? 0,
      actorDisplayName: kv['actor_display_name'] ?? '',
    );
  }
}

class Account {
  const Account({
    required this.id,
    required this.name,
    required this.institution,
    required this.accountType,
    this.currency = Currency.idr,
    this.openingBalanceIdr = 0,
    required this.openingBalanceDate,
    this.creditLimitIdr,
    this.statementDay,
    this.dueDay,
    this.defaultFundingAccountId,
    this.ownerScope = OwnerScope.personal,
    this.lastReconciledAt,
    this.lastReconciledBalanceIdr,
    this.isArchived = false,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String id;
  final String name;
  final String institution;
  final AccountType accountType;
  final Currency currency;
  final int openingBalanceIdr;
  final String openingBalanceDate;
  final int? creditLimitIdr;
  final int? statementDay;
  final int? dueDay;
  final String? defaultFundingAccountId;
  final OwnerScope ownerScope;
  final String? lastReconciledAt;
  final int? lastReconciledBalanceIdr;
  final bool isArchived;
  final int sortOrder;
  final String createdAt;
  final String updatedAt;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  Account copyWith({
    String? name,
    String? institution,
    AccountType? accountType,
    Currency? currency,
    int? openingBalanceIdr,
    String? openingBalanceDate,
    int? creditLimitIdr,
    int? statementDay,
    int? dueDay,
    String? defaultFundingAccountId,
    OwnerScope? ownerScope,
    String? lastReconciledAt,
    int? lastReconciledBalanceIdr,
    bool? isArchived,
    int? sortOrder,
    String? updatedAt,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) {
    return Account(
      id: id,
      name: name ?? this.name,
      institution: institution ?? this.institution,
      accountType: accountType ?? this.accountType,
      currency: currency ?? this.currency,
      openingBalanceIdr: openingBalanceIdr ?? this.openingBalanceIdr,
      openingBalanceDate: openingBalanceDate ?? this.openingBalanceDate,
      creditLimitIdr: creditLimitIdr ?? this.creditLimitIdr,
      statementDay: statementDay ?? this.statementDay,
      dueDay: dueDay ?? this.dueDay,
      defaultFundingAccountId:
          defaultFundingAccountId ?? this.defaultFundingAccountId,
      ownerScope: ownerScope ?? this.ownerScope,
      lastReconciledAt: lastReconciledAt ?? this.lastReconciledAt,
      lastReconciledBalanceIdr:
          lastReconciledBalanceIdr ?? this.lastReconciledBalanceIdr,
      isArchived: isArchived ?? this.isArchived,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      householdId: householdId ?? this.householdId,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      visibility: visibility ?? this.visibility,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
      serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
      syncSeq: syncSeq ?? this.syncSeq,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByName: createdByName ?? this.createdByName,
      updatedByUserId: updatedByUserId ?? this.updatedByUserId,
      updatedByName: updatedByName ?? this.updatedByName,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'institution': institution,
        'account_type': accountType.dbValue,
        'currency': currency.dbValue,
        'opening_balance_idr': openingBalanceIdr,
        'opening_balance_date': openingBalanceDate,
        'credit_limit_idr': creditLimitIdr,
        'statement_day': statementDay,
        'due_day': dueDay,
        'default_funding_account_id': defaultFundingAccountId,
        'owner_scope': ownerScope.dbValue,
        'last_reconciled_at': lastReconciledAt,
        'last_reconciled_balance_idr': lastReconciledBalanceIdr,
        'is_archived': isArchived ? 1 : 0,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  factory Account.fromMap(Map<String, dynamic> m) => Account(
        id: m['id'] as String,
        name: m['name'] as String,
        institution: m['institution'] as String? ?? '',
        accountType: AccountType.fromDb(m['account_type'] as String?),
        currency: Currency.fromDb(m['currency'] as String?),
        openingBalanceIdr: (m['opening_balance_idr'] as num?)?.toInt() ?? 0,
        openingBalanceDate:
            m['opening_balance_date'] as String? ?? '2026-12-01',
        creditLimitIdr: (m['credit_limit_idr'] as num?)?.toInt(),
        statementDay: (m['statement_day'] as num?)?.toInt(),
        dueDay: (m['due_day'] as num?)?.toInt(),
        defaultFundingAccountId: m['default_funding_account_id'] as String?,
        ownerScope: OwnerScope.fromDb(m['owner_scope'] as String?),
        lastReconciledAt: m['last_reconciled_at'] as String?,
        lastReconciledBalanceIdr:
            (m['last_reconciled_balance_idr'] as num?)?.toInt(),
        isArchived: (m['is_archived'] as num?)?.toInt() == 1,
        sortOrder: (m['sort_order'] as num?)?.toInt() ?? 0,
        createdAt: m['created_at'] as String? ?? '2026-12-01T00:00:00+07:00',
        updatedAt: m['updated_at'] as String? ?? '2026-12-01T00:00:00+07:00',
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(m['visibility'] as String?),
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
        deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
        serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
        syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
        createdByUserId: m['created_by_user_id'] as String?,
        createdByName: m['created_by_name'] as String? ?? '',
        updatedByUserId: m['updated_by_user_id'] as String?,
        updatedByName: m['updated_by_name'] as String? ?? '',
      );
}

class CategoryItem {
  const CategoryItem({
    required this.id,
    required this.name,
    required this.emoticon,
    required this.categoryGroup,
    this.monthlyBudgetIdr,
    this.regexPattern,
    this.isCoreLiving = true,
    this.sortOrder = 0,
    this.isArchived = false,
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String id;
  final String name;
  final String emoticon;
  final CategoryGroup categoryGroup;
  final int? monthlyBudgetIdr;
  final String? regexPattern;
  final bool isCoreLiving;
  final int sortOrder;
  final bool isArchived;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  CategoryItem copyWith({
    String? name,
    String? emoticon,
    CategoryGroup? categoryGroup,
    int? monthlyBudgetIdr,
    String? regexPattern,
    bool? isCoreLiving,
    int? sortOrder,
    bool? isArchived,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) {
    return CategoryItem(
      id: id,
      name: name ?? this.name,
      emoticon: emoticon ?? this.emoticon,
      categoryGroup: categoryGroup ?? this.categoryGroup,
      monthlyBudgetIdr: monthlyBudgetIdr ?? this.monthlyBudgetIdr,
      regexPattern: regexPattern ?? this.regexPattern,
      isCoreLiving: isCoreLiving ?? this.isCoreLiving,
      sortOrder: sortOrder ?? this.sortOrder,
      isArchived: isArchived ?? this.isArchived,
      householdId: householdId ?? this.householdId,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      visibility: visibility ?? this.visibility,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
      serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
      syncSeq: syncSeq ?? this.syncSeq,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByName: createdByName ?? this.createdByName,
      updatedByUserId: updatedByUserId ?? this.updatedByUserId,
      updatedByName: updatedByName ?? this.updatedByName,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'emoticon': emoticon,
        'category_group': categoryGroup.dbValue,
        'monthly_budget_idr': monthlyBudgetIdr,
        'regex_pattern': regexPattern,
        'is_core_living': isCoreLiving ? 1 : 0,
        'sort_order': sortOrder,
        'is_archived': isArchived ? 1 : 0,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  factory CategoryItem.fromMap(Map<String, dynamic> m) => CategoryItem(
        id: m['id'] as String,
        name: m['name'] as String,
        emoticon: m['emoticon'] as String? ?? '🧾',
        categoryGroup: CategoryGroup.fromDb(m['category_group'] as String?),
        monthlyBudgetIdr: (m['monthly_budget_idr'] as num?)?.toInt(),
        regexPattern: m['regex_pattern'] as String?,
        isCoreLiving: (m['is_core_living'] as num?)?.toInt() != 0,
        sortOrder: (m['sort_order'] as num?)?.toInt() ?? 0,
        isArchived: (m['is_archived'] as num?)?.toInt() == 1,
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(m['visibility'] as String?),
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
        deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
        serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
        syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
        createdByUserId: m['created_by_user_id'] as String?,
        createdByName: m['created_by_name'] as String? ?? '',
        updatedByUserId: m['updated_by_user_id'] as String?,
        updatedByName: m['updated_by_name'] as String? ?? '',
      );
}

class CicilanPlan {
  const CicilanPlan({
    required this.id,
    required this.ccAccountId,
    required this.title,
    required this.categoryId,
    required this.principalIdr,
    required this.totalMonths,
    this.paidMonths = 0,
    required this.monthlyIdr,
    this.remainderIdr = 0,
    this.adminFeeIdr = 0,
    required this.startDate,
    required this.nextDueDate,
    this.isPaidOff = false,
    required this.createdAt,
    required this.updatedAt,
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String id;
  final String ccAccountId;
  final String title;
  final String categoryId;
  final int principalIdr;
  final int totalMonths;
  final int paidMonths;
  final int monthlyIdr;
  final int remainderIdr;
  final int adminFeeIdr;
  final String startDate;
  final String nextDueDate;
  final bool isPaidOff;
  final String createdAt;
  final String updatedAt;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  /// Exact integer remaining unpaid principal on this installment plan.
  int get remainingPrincipalIdr {
    if (isPaidOff || paidMonths >= totalMonths) return 0;
    final paid = paidMonths * monthlyIdr;
    final rem = principalIdr - paid;
    return rem > 0 ? rem : 0;
  }

  /// Exact installment amount for the given 1-based [installmentNo].
  /// Final installment absorbs any [remainderIdr] so total paid == [principalIdr].
  int amountForInstallment(int installmentNo) {
    if (installmentNo == totalMonths) {
      return monthlyIdr + remainderIdr;
    }
    return monthlyIdr;
  }

  CicilanPlan copyWith({
    String? ccAccountId,
    String? title,
    String? categoryId,
    int? principalIdr,
    int? totalMonths,
    int? paidMonths,
    int? monthlyIdr,
    int? remainderIdr,
    int? adminFeeIdr,
    String? startDate,
    String? nextDueDate,
    bool? isPaidOff,
    String? updatedAt,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) {
    return CicilanPlan(
      id: id,
      ccAccountId: ccAccountId ?? this.ccAccountId,
      title: title ?? this.title,
      categoryId: categoryId ?? this.categoryId,
      principalIdr: principalIdr ?? this.principalIdr,
      totalMonths: totalMonths ?? this.totalMonths,
      paidMonths: paidMonths ?? this.paidMonths,
      monthlyIdr: monthlyIdr ?? this.monthlyIdr,
      remainderIdr: remainderIdr ?? this.remainderIdr,
      adminFeeIdr: adminFeeIdr ?? this.adminFeeIdr,
      startDate: startDate ?? this.startDate,
      nextDueDate: nextDueDate ?? this.nextDueDate,
      isPaidOff: isPaidOff ?? this.isPaidOff,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      householdId: householdId ?? this.householdId,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      visibility: visibility ?? this.visibility,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
      serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
      syncSeq: syncSeq ?? this.syncSeq,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByName: createdByName ?? this.createdByName,
      updatedByUserId: updatedByUserId ?? this.updatedByUserId,
      updatedByName: updatedByName ?? this.updatedByName,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'cc_account_id': ccAccountId,
        'title': title,
        'category_id': categoryId,
        'principal_idr': principalIdr,
        'total_months': totalMonths,
        'paid_months': paidMonths,
        'monthly_idr': monthlyIdr,
        'remainder_idr': remainderIdr,
        'admin_fee_idr': adminFeeIdr,
        'start_date': startDate,
        'next_due_date': nextDueDate,
        'is_paid_off': isPaidOff ? 1 : 0,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  factory CicilanPlan.fromMap(Map<String, dynamic> m) => CicilanPlan(
        id: m['id'] as String,
        ccAccountId: m['cc_account_id'] as String,
        title: m['title'] as String,
        categoryId: m['category_id'] as String,
        principalIdr: (m['principal_idr'] as num).toInt(),
        totalMonths: (m['total_months'] as num).toInt(),
        paidMonths: (m['paid_months'] as num?)?.toInt() ?? 0,
        monthlyIdr: (m['monthly_idr'] as num).toInt(),
        remainderIdr: (m['remainder_idr'] as num?)?.toInt() ?? 0,
        adminFeeIdr: (m['admin_fee_idr'] as num?)?.toInt() ?? 0,
        startDate: m['start_date'] as String,
        nextDueDate: m['next_due_date'] as String,
        isPaidOff: (m['is_paid_off'] as num?)?.toInt() == 1,
        createdAt: m['created_at'] as String? ?? '2026-12-01T00:00:00+07:00',
        updatedAt: m['updated_at'] as String? ?? '2026-12-01T00:00:00+07:00',
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(m['visibility'] as String?),
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
        deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
        serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
        syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
        createdByUserId: m['created_by_user_id'] as String?,
        createdByName: m['created_by_name'] as String? ?? '',
        updatedByUserId: m['updated_by_user_id'] as String?,
        updatedByName: m['updated_by_name'] as String? ?? '',
      );
}

class TransactionSplit {
  const TransactionSplit({
    required this.id,
    required this.transactionId,
    required this.accountId,
    required this.amountIdr,
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String id;
  final String transactionId;
  final String accountId;
  final int amountIdr;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  TransactionSplit copyWith({
    String? transactionId,
    String? accountId,
    int? amountIdr,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) =>
      TransactionSplit(
        id: id,
        transactionId: transactionId ?? this.transactionId,
        accountId: accountId ?? this.accountId,
        amountIdr: amountIdr ?? this.amountIdr,
        householdId: householdId ?? this.householdId,
        ownerUserId: ownerUserId ?? this.ownerUserId,
        visibility: visibility ?? this.visibility,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
        deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
        serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
        syncSeq: syncSeq ?? this.syncSeq,
        createdByUserId: createdByUserId ?? this.createdByUserId,
        createdByName: createdByName ?? this.createdByName,
        updatedByUserId: updatedByUserId ?? this.updatedByUserId,
        updatedByName: updatedByName ?? this.updatedByName,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'transaction_id': transactionId,
        'account_id': accountId,
        'amount_idr': amountIdr,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  factory TransactionSplit.fromMap(Map<String, dynamic> m) => TransactionSplit(
        id: m['id'] as String,
        transactionId: m['transaction_id'] as String,
        accountId: m['account_id'] as String,
        amountIdr: (m['amount_idr'] as num).toInt(),
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(m['visibility'] as String?),
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
        deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
        serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
        syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
        createdByUserId: m['created_by_user_id'] as String?,
        createdByName: m['created_by_name'] as String? ?? '',
        updatedByUserId: m['updated_by_user_id'] as String?,
        updatedByName: m['updated_by_name'] as String? ?? '',
      );
}

class LedgerTransaction {
  const LedgerTransaction({
    required this.id,
    required this.txDate,
    required this.txType,
    required this.accountId,
    this.toAccountId,
    required this.amountIdr,
    this.feeIdr = 0,
    required this.categoryId,
    required this.merchant,
    this.note = '',
    this.refNo,
    this.source = TxSource.manual,
    this.sourceHash,
    this.linkedCicilanId,
    this.installmentNo,
    this.ownerScope = OwnerScope.personal,
    this.isUntraced = false,
    this.isReconciled = false,
    this.isLocked = false,
    required this.createdAt,
    required this.updatedAt,
    this.splits = const [],
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String id;
  final String txDate; // Strict ISO YYYY-MM-DD (Asia/Jakarta WIB)
  final TxType txType;
  final String accountId;
  final String? toAccountId;
  final int amountIdr; // Always > 0 (SQLite CHECK constraint)
  final int feeIdr; // >= 0
  final String categoryId;
  final String merchant;
  final String note;
  final String? refNo;
  final TxSource source;
  final String? sourceHash;
  final String? linkedCicilanId;
  final int? installmentNo;
  final OwnerScope ownerScope;
  final bool isUntraced;
  final bool isReconciled;
  final bool isLocked;
  final String createdAt;
  final String updatedAt;
  final List<TransactionSplit> splits;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  /// For `reconciliation_adj`, encodes whether actual > book (`+amountIdr`) or
  /// actual < book (`-amountIdr`) while strictly keeping `amount_idr > 0` in SQLite.
  int get reconciliationSignedDeltaIdr {
    if (txType != TxType.reconciliationAdj) return 0;
    final isPositive = (refNo != null && refNo!.startsWith('RECON_POS')) ||
        note.startsWith('[+]');
    return isPositive ? amountIdr : -amountIdr;
  }

  LedgerTransaction copyWith({
    String? txDate,
    TxType? txType,
    String? accountId,
    String? toAccountId,
    bool clearToAccountId = false,
    int? amountIdr,
    int? feeIdr,
    String? categoryId,
    String? merchant,
    String? note,
    String? refNo,
    TxSource? source,
    String? sourceHash,
    bool clearSourceHash = false,
    String? linkedCicilanId,
    int? installmentNo,
    OwnerScope? ownerScope,
    bool? isUntraced,
    bool? isReconciled,
    bool? isLocked,
    String? updatedAt,
    List<TransactionSplit>? splits,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) {
    return LedgerTransaction(
      id: id,
      txDate: txDate ?? this.txDate,
      txType: txType ?? this.txType,
      accountId: accountId ?? this.accountId,
      toAccountId: clearToAccountId ? null : (toAccountId ?? this.toAccountId),
      amountIdr: amountIdr ?? this.amountIdr,
      feeIdr: feeIdr ?? this.feeIdr,
      categoryId: categoryId ?? this.categoryId,
      merchant: merchant ?? this.merchant,
      note: note ?? this.note,
      refNo: refNo ?? this.refNo,
      source: source ?? this.source,
      sourceHash: clearSourceHash ? null : (sourceHash ?? this.sourceHash),
      linkedCicilanId: linkedCicilanId ?? this.linkedCicilanId,
      installmentNo: installmentNo ?? this.installmentNo,
      ownerScope: ownerScope ?? this.ownerScope,
      isUntraced: isUntraced ?? this.isUntraced,
      isReconciled: isReconciled ?? this.isReconciled,
      isLocked: isLocked ?? this.isLocked,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      splits: splits ?? this.splits,
      householdId: householdId ?? this.householdId,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      visibility: visibility ?? this.visibility,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
      serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
      syncSeq: syncSeq ?? this.syncSeq,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByName: createdByName ?? this.createdByName,
      updatedByUserId: updatedByUserId ?? this.updatedByUserId,
      updatedByName: updatedByName ?? this.updatedByName,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'tx_date': txDate,
        'tx_type': txType.dbValue,
        'account_id': accountId,
        'to_account_id': toAccountId,
        'amount_idr': amountIdr,
        'fee_idr': feeIdr,
        'category_id': categoryId,
        'merchant': merchant,
        'note': note,
        'ref_no': refNo,
        'source': source.dbValue,
        'source_hash': sourceHash,
        'linked_cicilan_id': linkedCicilanId,
        'installment_no': installmentNo,
        'owner_scope': ownerScope.dbValue,
        'is_untraced': isUntraced ? 1 : 0,
        'is_reconciled': isReconciled ? 1 : 0,
        'is_locked': isLocked ? 1 : 0,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  Map<String, dynamic> toJsonMap() => {
        ...toDbMap(),
        'splits': splits.map((s) => s.toMap()).toList(),
      };

  factory LedgerTransaction.fromMap(
    Map<String, dynamic> m, {
    List<TransactionSplit>? splitsOverride,
  }) {
    final rawSplits = splitsOverride ??
        ((m['splits'] as List<dynamic>?)
                ?.map((e) =>
                    TransactionSplit.fromMap(e as Map<String, dynamic>))
                .toList() ??
            const []);
    return LedgerTransaction(
      id: m['id'] as String,
      txDate: m['tx_date'] as String,
      txType: TxType.fromDb(m['tx_type'] as String?),
      accountId: m['account_id'] as String,
      toAccountId: m['to_account_id'] as String?,
      amountIdr: (m['amount_idr'] as num).toInt(),
      feeIdr: (m['fee_idr'] as num?)?.toInt() ?? 0,
      categoryId: m['category_id'] as String,
      merchant: m['merchant'] as String,
      note: m['note'] as String? ?? '',
      refNo: m['ref_no'] as String?,
      source: TxSource.fromDb(m['source'] as String?),
      sourceHash: m['source_hash'] as String?,
      linkedCicilanId: m['linked_cicilan_id'] as String?,
      installmentNo: (m['installment_no'] as num?)?.toInt(),
      ownerScope: OwnerScope.fromDb(m['owner_scope'] as String?),
      isUntraced: (m['is_untraced'] as num?)?.toInt() == 1,
      isReconciled: (m['is_reconciled'] as num?)?.toInt() == 1,
      isLocked: (m['is_locked'] as num?)?.toInt() == 1,
      createdAt: m['created_at'] as String? ?? '2026-12-01T00:00:00+07:00',
      updatedAt: m['updated_at'] as String? ?? '2026-12-01T00:00:00+07:00',
      splits: rawSplits,
      householdId: m['household_id'] as String?,
      ownerUserId: m['owner_user_id'] as String?,
      visibility: RecordVisibility.fromDb(m['visibility'] as String?),
      updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
      deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
      serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
      syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
      createdByUserId: m['created_by_user_id'] as String?,
      createdByName: m['created_by_name'] as String? ?? '',
      updatedByUserId: m['updated_by_user_id'] as String?,
      updatedByName: m['updated_by_name'] as String? ?? '',
    );
  }
}

class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.title,
    this.txType = TxType.expense,
    required this.accountId,
    this.toAccountId,
    required this.amountIdr,
    required this.categoryId,
    required this.dayOfMonth,
    this.ownerScope = OwnerScope.personal,
    this.lastPostedYm,
    this.isActive = true,
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String id;
  final String title;
  final TxType txType; // expense | income | transfer
  final String accountId;
  final String? toAccountId;
  final int amountIdr;
  final String categoryId;
  final int dayOfMonth;
  final OwnerScope ownerScope;
  final String? lastPostedYm;
  final bool isActive;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  RecurringRule copyWith({
    String? title,
    TxType? txType,
    String? accountId,
    String? toAccountId,
    int? amountIdr,
    String? categoryId,
    int? dayOfMonth,
    OwnerScope? ownerScope,
    String? lastPostedYm,
    bool? isActive,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) {
    return RecurringRule(
      id: id,
      title: title ?? this.title,
      txType: txType ?? this.txType,
      accountId: accountId ?? this.accountId,
      toAccountId: toAccountId ?? this.toAccountId,
      amountIdr: amountIdr ?? this.amountIdr,
      categoryId: categoryId ?? this.categoryId,
      dayOfMonth: dayOfMonth ?? this.dayOfMonth,
      ownerScope: ownerScope ?? this.ownerScope,
      lastPostedYm: lastPostedYm ?? this.lastPostedYm,
      isActive: isActive ?? this.isActive,
      householdId: householdId ?? this.householdId,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      visibility: visibility ?? this.visibility,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
      serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
      syncSeq: syncSeq ?? this.syncSeq,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByName: createdByName ?? this.createdByName,
      updatedByUserId: updatedByUserId ?? this.updatedByUserId,
      updatedByName: updatedByName ?? this.updatedByName,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'tx_type': txType.dbValue,
        'account_id': accountId,
        'to_account_id': toAccountId,
        'amount_idr': amountIdr,
        'category_id': categoryId,
        'day_of_month': dayOfMonth,
        'owner_scope': ownerScope.dbValue,
        'last_posted_ym': lastPostedYm,
        'is_active': isActive ? 1 : 0,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  factory RecurringRule.fromMap(Map<String, dynamic> m) => RecurringRule(
        id: m['id'] as String,
        title: m['title'] as String,
        txType: TxType.fromDb(m['tx_type'] as String?),
        accountId: m['account_id'] as String,
        toAccountId: m['to_account_id'] as String?,
        amountIdr: (m['amount_idr'] as num).toInt(),
        categoryId: m['category_id'] as String,
        dayOfMonth: (m['day_of_month'] as num).toInt(),
        ownerScope: OwnerScope.fromDb(m['owner_scope'] as String?),
        lastPostedYm: m['last_posted_ym'] as String?,
        isActive: (m['is_active'] as num?)?.toInt() != 0,
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(m['visibility'] as String?),
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
        deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
        serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
        syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
        createdByUserId: m['created_by_user_id'] as String?,
        createdByName: m['created_by_name'] as String? ?? '',
        updatedByUserId: m['updated_by_user_id'] as String?,
        updatedByName: m['updated_by_name'] as String? ?? '',
      );
}

class PortfolioHolding {
  const PortfolioHolding({
    required this.id,
    required this.symbol,
    required this.name,
    required this.assetClass,
    required this.broker,
    required this.currency,
    required this.quantity,
    required this.avgCostNative,
    required this.currentPriceNative,
    required this.tradeFxRate,
    required this.updatedAt,
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String id;
  final String symbol;
  final String name;
  final PortfolioAssetClass assetClass;
  final String broker;
  final Currency currency;
  final double quantity;
  final double avgCostNative;
  final double currentPriceNative;
  final int tradeFxRate; // 1 for IDR; frozen IDR/USD purchase rate for USD
  final String updatedAt;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  PortfolioHolding copyWith({
    String? symbol,
    String? name,
    PortfolioAssetClass? assetClass,
    String? broker,
    Currency? currency,
    double? quantity,
    double? avgCostNative,
    double? currentPriceNative,
    int? tradeFxRate,
    String? updatedAt,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) {
    return PortfolioHolding(
      id: id,
      symbol: symbol ?? this.symbol,
      name: name ?? this.name,
      assetClass: assetClass ?? this.assetClass,
      broker: broker ?? this.broker,
      currency: currency ?? this.currency,
      quantity: quantity ?? this.quantity,
      avgCostNative: avgCostNative ?? this.avgCostNative,
      currentPriceNative: currentPriceNative ?? this.currentPriceNative,
      tradeFxRate: tradeFxRate ?? this.tradeFxRate,
      updatedAt: updatedAt ?? this.updatedAt,
      householdId: householdId ?? this.householdId,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      visibility: visibility ?? this.visibility,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
      serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
      syncSeq: syncSeq ?? this.syncSeq,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByName: createdByName ?? this.createdByName,
      updatedByUserId: updatedByUserId ?? this.updatedByUserId,
      updatedByName: updatedByName ?? this.updatedByName,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'symbol': symbol,
        'name': name,
        'asset_class': assetClass.dbValue,
        'broker': broker,
        'currency': currency.dbValue,
        'quantity': quantity,
        'avg_cost_native': avgCostNative,
        'current_price_native': currentPriceNative,
        'trade_fx_rate': tradeFxRate,
        'updated_at': updatedAt,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  factory PortfolioHolding.fromMap(Map<String, dynamic> m) => PortfolioHolding(
        id: m['id'] as String,
        symbol: m['symbol'] as String,
        name: m['name'] as String,
        assetClass: PortfolioAssetClass.fromDb(m['asset_class'] as String?),
        broker: m['broker'] as String? ?? 'Stockbit',
        currency: Currency.fromDb(m['currency'] as String?),
        quantity: (m['quantity'] as num).toDouble(),
        avgCostNative: (m['avg_cost_native'] as num).toDouble(),
        currentPriceNative: (m['current_price_native'] as num).toDouble(),
        tradeFxRate: (m['trade_fx_rate'] as num?)?.toInt() ?? 1,
        updatedAt: m['updated_at'] as String? ?? '2026-12-01T00:00:00+07:00',
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(m['visibility'] as String?),
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
        deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
        serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
        syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
        createdByUserId: m['created_by_user_id'] as String?,
        createdByName: m['created_by_name'] as String? ?? '',
        updatedByUserId: m['updated_by_user_id'] as String?,
        updatedByName: m['updated_by_name'] as String? ?? '',
      );
}

class PortfolioActivity {
  const PortfolioActivity({
    required this.id,
    required this.holdingId,
    required this.activityDate,
    required this.activityType,
    this.quantity = 0,
    this.unitPriceNative = 0,
    this.feeNative = 0,
    this.fxRate = 1,
    this.note = '',
    required this.createdAt,
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String id;
  final String holdingId;
  final String activityDate;
  final PortfolioActivityType activityType;
  final double quantity;
  final double unitPriceNative;
  final double feeNative;
  final int fxRate;
  final String note;
  final String createdAt;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  PortfolioActivity copyWith({
    String? holdingId,
    String? activityDate,
    PortfolioActivityType? activityType,
    double? quantity,
    double? unitPriceNative,
    double? feeNative,
    int? fxRate,
    String? note,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) =>
      PortfolioActivity(
        id: id,
        holdingId: holdingId ?? this.holdingId,
        activityDate: activityDate ?? this.activityDate,
        activityType: activityType ?? this.activityType,
        quantity: quantity ?? this.quantity,
        unitPriceNative: unitPriceNative ?? this.unitPriceNative,
        feeNative: feeNative ?? this.feeNative,
        fxRate: fxRate ?? this.fxRate,
        note: note ?? this.note,
        createdAt: createdAt,
        householdId: householdId ?? this.householdId,
        ownerUserId: ownerUserId ?? this.ownerUserId,
        visibility: visibility ?? this.visibility,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
        deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
        serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
        syncSeq: syncSeq ?? this.syncSeq,
        createdByUserId: createdByUserId ?? this.createdByUserId,
        createdByName: createdByName ?? this.createdByName,
        updatedByUserId: updatedByUserId ?? this.updatedByUserId,
        updatedByName: updatedByName ?? this.updatedByName,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'holding_id': holdingId,
        'activity_date': activityDate,
        'activity_type': activityType.dbValue,
        'quantity': quantity,
        'unit_price_native': unitPriceNative,
        'fee_native': feeNative,
        'fx_rate': fxRate,
        'note': note,
        'created_at': createdAt,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  factory PortfolioActivity.fromMap(Map<String, dynamic> m) =>
      PortfolioActivity(
        id: m['id'] as String,
        holdingId: m['holding_id'] as String,
        activityDate: m['activity_date'] as String,
        activityType:
            PortfolioActivityType.fromDb(m['activity_type'] as String?),
        quantity: (m['quantity'] as num?)?.toDouble() ?? 0,
        unitPriceNative: (m['unit_price_native'] as num?)?.toDouble() ?? 0,
        feeNative: (m['fee_native'] as num?)?.toDouble() ?? 0,
        fxRate: (m['fx_rate'] as num?)?.toInt() ?? 1,
        note: m['note'] as String? ?? '',
        createdAt: m['created_at'] as String? ?? '2026-12-01T00:00:00+07:00',
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(m['visibility'] as String?),
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
        deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
        serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
        syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
        createdByUserId: m['created_by_user_id'] as String?,
        createdByName: m['created_by_name'] as String? ?? '',
        updatedByUserId: m['updated_by_user_id'] as String?,
        updatedByName: m['updated_by_name'] as String? ?? '',
      );
}

class PendingCapture {
  const PendingCapture({
    required this.id,
    required this.capturedAt,
    required this.sourcePackage,
    required this.rawTitle,
    required this.rawBody,
    required this.parsedDate,
    required this.parsedAmountIdr,
    required this.parsedMerchant,
    this.suggestedAccountId,
    this.suggestedCategoryId,
    this.extractedRefNo,
    required this.dedupeKey,
    this.status = PendingCaptureStatus.pending,
  });

  final String id;
  final String capturedAt;
  final String sourcePackage;
  final String rawTitle;
  final String rawBody;
  final String parsedDate;
  final int parsedAmountIdr;
  final String parsedMerchant;
  final String? suggestedAccountId;
  final String? suggestedCategoryId;
  final String? extractedRefNo;
  final String dedupeKey;
  final PendingCaptureStatus status;

  PendingCapture copyWith({
    String? rawTitle,
    String? rawBody,
    String? parsedMerchant,
    String? suggestedAccountId,
    String? suggestedCategoryId,
    String? extractedRefNo,
    PendingCaptureStatus? status,
  }) {
    return PendingCapture(
      id: id,
      capturedAt: capturedAt,
      sourcePackage: sourcePackage,
      rawTitle: rawTitle ?? this.rawTitle,
      rawBody: rawBody ?? this.rawBody,
      parsedDate: parsedDate,
      parsedAmountIdr: parsedAmountIdr,
      parsedMerchant: parsedMerchant ?? this.parsedMerchant,
      suggestedAccountId: suggestedAccountId ?? this.suggestedAccountId,
      suggestedCategoryId: suggestedCategoryId ?? this.suggestedCategoryId,
      extractedRefNo: extractedRefNo ?? this.extractedRefNo,
      dedupeKey: dedupeKey,
      status: status ?? this.status,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'captured_at': capturedAt,
        'source_package': sourcePackage,
        'raw_title': rawTitle,
        'raw_body': rawBody,
        'parsed_date': parsedDate,
        'parsed_amount_idr': parsedAmountIdr,
        'parsed_merchant': parsedMerchant,
        'suggested_account_id': suggestedAccountId,
        'suggested_category_id': suggestedCategoryId,
        'extracted_ref_no': extractedRefNo,
        'dedupe_key': dedupeKey,
        'status': status.dbValue,
      };

  factory PendingCapture.fromMap(Map<String, dynamic> m) => PendingCapture(
        id: m['id'] as String,
        capturedAt: m['captured_at'] as String,
        sourcePackage: m['source_package'] as String,
        rawTitle: m['raw_title'] as String,
        rawBody: m['raw_body'] as String,
        parsedDate: m['parsed_date'] as String,
        parsedAmountIdr: (m['parsed_amount_idr'] as num).toInt(),
        parsedMerchant: m['parsed_merchant'] as String,
        suggestedAccountId: m['suggested_account_id'] as String?,
        suggestedCategoryId: m['suggested_category_id'] as String?,
        extractedRefNo: m['extracted_ref_no'] as String?,
        dedupeKey: m['dedupe_key'] as String,
        status: PendingCaptureStatus.fromDb(m['status'] as String?),
      );
}

class ReconciliationLog {
  const ReconciliationLog({
    required this.id,
    required this.accountId,
    required this.checkedAt,
    required this.bookBalanceIdr,
    required this.actualBalanceIdr,
    required this.driftIdr,
    this.adjustmentTxId,
    this.note = '',
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String id;
  final String accountId;
  final String checkedAt;
  final int bookBalanceIdr;
  final int actualBalanceIdr;
  final int driftIdr;
  final String? adjustmentTxId;
  final String note;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  ReconciliationLog copyWith({
    String? accountId,
    String? checkedAt,
    int? bookBalanceIdr,
    int? actualBalanceIdr,
    int? driftIdr,
    String? adjustmentTxId,
    String? note,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) =>
      ReconciliationLog(
        id: id,
        accountId: accountId ?? this.accountId,
        checkedAt: checkedAt ?? this.checkedAt,
        bookBalanceIdr: bookBalanceIdr ?? this.bookBalanceIdr,
        actualBalanceIdr: actualBalanceIdr ?? this.actualBalanceIdr,
        driftIdr: driftIdr ?? this.driftIdr,
        adjustmentTxId: adjustmentTxId ?? this.adjustmentTxId,
        note: note ?? this.note,
        householdId: householdId ?? this.householdId,
        ownerUserId: ownerUserId ?? this.ownerUserId,
        visibility: visibility ?? this.visibility,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
        deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
        serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
        syncSeq: syncSeq ?? this.syncSeq,
        createdByUserId: createdByUserId ?? this.createdByUserId,
        createdByName: createdByName ?? this.createdByName,
        updatedByUserId: updatedByUserId ?? this.updatedByUserId,
        updatedByName: updatedByName ?? this.updatedByName,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'account_id': accountId,
        'checked_at': checkedAt,
        'book_balance_idr': bookBalanceIdr,
        'actual_balance_idr': actualBalanceIdr,
        'drift_idr': driftIdr,
        'adjustment_tx_id': adjustmentTxId,
        'note': note,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  factory ReconciliationLog.fromMap(Map<String, dynamic> m) =>
      ReconciliationLog(
        id: m['id'] as String,
        accountId: m['account_id'] as String,
        checkedAt: m['checked_at'] as String,
        bookBalanceIdr: (m['book_balance_idr'] as num).toInt(),
        actualBalanceIdr: (m['actual_balance_idr'] as num).toInt(),
        driftIdr: (m['drift_idr'] as num).toInt(),
        adjustmentTxId: m['adjustment_tx_id'] as String?,
        note: m['note'] as String? ?? '',
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(m['visibility'] as String?),
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
        deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
        serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
        syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
        createdByUserId: m['created_by_user_id'] as String?,
        createdByName: m['created_by_name'] as String? ?? '',
        updatedByUserId: m['updated_by_user_id'] as String?,
        updatedByName: m['updated_by_name'] as String? ?? '',
      );
}

class MonthlyClosing {
  const MonthlyClosing({
    required this.periodYm,
    required this.closedAt,
    required this.closingUsdIdr,
    required this.liquidCashIdr,
    required this.shortTermDebtIdr,
    required this.portfolioIdr,
    required this.investableNetWorthIdr,
    this.fixedAssetsIdr = 0,
    required this.incomeIdr,
    required this.coreExpenseIdr,
    this.familySupportIdr = 0,
    required this.investedIdr,
    this.untracedDriftIdr = 0,
    required this.savingsRateBps,
    required this.tracingAccuracyBps,
    required this.runwayMonthsX10,
    required this.grade,
    this.isLocked = true,
    this.householdId,
    this.ownerUserId,
    this.visibility = RecordVisibility.shared,
    this.updatedAtMs = 0,
    this.deletedAtMs,
    this.serverUpdatedAtMs = 0,
    this.syncSeq = 0,
    this.createdByUserId,
    this.createdByName = '',
    this.updatedByUserId,
    this.updatedByName = '',
  });

  final String periodYm;
  final String closedAt;
  final int closingUsdIdr;
  final int liquidCashIdr;
  final int shortTermDebtIdr;
  final int portfolioIdr;
  final int investableNetWorthIdr;
  final int fixedAssetsIdr;
  final int incomeIdr;
  final int coreExpenseIdr;
  final int familySupportIdr;
  final int investedIdr;
  final int untracedDriftIdr;
  final int savingsRateBps;
  final int tracingAccuracyBps;
  final int runwayMonthsX10;
  final String grade; // A | B | C | D
  final bool isLocked;
  final String? householdId;
  final String? ownerUserId;
  final RecordVisibility visibility;
  final int updatedAtMs;
  final int? deletedAtMs;
  final int serverUpdatedAtMs;
  final int syncSeq;
  final String? createdByUserId;
  final String createdByName;
  final String? updatedByUserId;
  final String updatedByName;

  bool get isDeleted => deletedAtMs != null;

  MonthlyClosing copyWith({
    bool? isLocked,
    String? householdId,
    String? ownerUserId,
    RecordVisibility? visibility,
    int? updatedAtMs,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
    int? serverUpdatedAtMs,
    int? syncSeq,
    String? createdByUserId,
    String? createdByName,
    String? updatedByUserId,
    String? updatedByName,
  }) =>
      MonthlyClosing(
        periodYm: periodYm,
        closedAt: closedAt,
        closingUsdIdr: closingUsdIdr,
        liquidCashIdr: liquidCashIdr,
        shortTermDebtIdr: shortTermDebtIdr,
        portfolioIdr: portfolioIdr,
        investableNetWorthIdr: investableNetWorthIdr,
        fixedAssetsIdr: fixedAssetsIdr,
        incomeIdr: incomeIdr,
        coreExpenseIdr: coreExpenseIdr,
        familySupportIdr: familySupportIdr,
        investedIdr: investedIdr,
        untracedDriftIdr: untracedDriftIdr,
        savingsRateBps: savingsRateBps,
        tracingAccuracyBps: tracingAccuracyBps,
        runwayMonthsX10: runwayMonthsX10,
        grade: grade,
        isLocked: isLocked ?? this.isLocked,
        householdId: householdId ?? this.householdId,
        ownerUserId: ownerUserId ?? this.ownerUserId,
        visibility: visibility ?? this.visibility,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
        deletedAtMs: clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
        serverUpdatedAtMs: serverUpdatedAtMs ?? this.serverUpdatedAtMs,
        syncSeq: syncSeq ?? this.syncSeq,
        createdByUserId: createdByUserId ?? this.createdByUserId,
        createdByName: createdByName ?? this.createdByName,
        updatedByUserId: updatedByUserId ?? this.updatedByUserId,
        updatedByName: updatedByName ?? this.updatedByName,
      );

  Map<String, dynamic> toMap() => {
        'period_ym': periodYm,
        'closed_at': closedAt,
        'closing_usd_idr': closingUsdIdr,
        'liquid_cash_idr': liquidCashIdr,
        'short_term_debt_idr': shortTermDebtIdr,
        'portfolio_idr': portfolioIdr,
        'investable_net_worth_idr': investableNetWorthIdr,
        'fixed_assets_idr': fixedAssetsIdr,
        'income_idr': incomeIdr,
        'core_expense_idr': coreExpenseIdr,
        'family_support_idr': familySupportIdr,
        'invested_idr': investedIdr,
        'untraced_drift_idr': untracedDriftIdr,
        'savings_rate_bps': savingsRateBps,
        'tracing_accuracy_bps': tracingAccuracyBps,
        'runway_months_x10': runwayMonthsX10,
        'grade': grade,
        'is_locked': isLocked ? 1 : 0,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'visibility': visibility.dbValue,
        'updated_at_ms': updatedAtMs,
        'deleted_at_ms': deletedAtMs,
        'server_updated_at_ms': serverUpdatedAtMs,
        'sync_seq': syncSeq,
        'created_by_user_id': createdByUserId,
        'created_by_name': createdByName,
        'updated_by_user_id': updatedByUserId,
        'updated_by_name': updatedByName,
      };

  factory MonthlyClosing.fromMap(Map<String, dynamic> m) => MonthlyClosing(
        periodYm: m['period_ym'] as String,
        closedAt: m['closed_at'] as String,
        closingUsdIdr: (m['closing_usd_idr'] as num).toInt(),
        liquidCashIdr: (m['liquid_cash_idr'] as num).toInt(),
        shortTermDebtIdr: (m['short_term_debt_idr'] as num).toInt(),
        portfolioIdr: (m['portfolio_idr'] as num).toInt(),
        investableNetWorthIdr: (m['investable_net_worth_idr'] as num).toInt(),
        fixedAssetsIdr: (m['fixed_assets_idr'] as num?)?.toInt() ?? 0,
        incomeIdr: (m['income_idr'] as num).toInt(),
        coreExpenseIdr: (m['core_expense_idr'] as num).toInt(),
        familySupportIdr: (m['family_support_idr'] as num?)?.toInt() ?? 0,
        investedIdr: (m['invested_idr'] as num).toInt(),
        untracedDriftIdr: (m['untraced_drift_idr'] as num?)?.toInt() ?? 0,
        savingsRateBps: (m['savings_rate_bps'] as num).toInt(),
        tracingAccuracyBps: (m['tracing_accuracy_bps'] as num).toInt(),
        runwayMonthsX10: (m['runway_months_x10'] as num).toInt(),
        grade: m['grade'] as String? ?? 'B',
        isLocked: (m['is_locked'] as num?)?.toInt() != 0,
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(m['visibility'] as String?),
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
        deletedAtMs: (m['deleted_at_ms'] as num?)?.toInt(),
        serverUpdatedAtMs: (m['server_updated_at_ms'] as num?)?.toInt() ?? 0,
        syncSeq: (m['sync_seq'] as num?)?.toInt() ?? 0,
        createdByUserId: m['created_by_user_id'] as String?,
        createdByName: m['created_by_name'] as String? ?? '',
        updatedByUserId: m['updated_by_user_id'] as String?,
        updatedByName: m['updated_by_name'] as String? ?? '',
      );
}

class PendingOp {
  const PendingOp({
    required this.opId,
    required this.entityTable,
    required this.entityId,
    required this.opType,
    required this.payloadJson,
    this.householdId,
    this.ownerUserId,
    required this.updatedAtMs,
    required this.createdAtMs,
    this.retryCount = 0,
    this.lastError,
    this.status = PendingOpStatus.pending,
  });

  final String opId; // UUIDv7
  final String entityTable;
  final String entityId;
  final PendingOpType opType;
  final String payloadJson;
  final String? householdId;
  final String? ownerUserId;
  final int updatedAtMs;
  final int createdAtMs;
  final int retryCount;
  final String? lastError;
  final PendingOpStatus status;

  PendingOp copyWith({
    String? payloadJson,
    String? householdId,
    String? ownerUserId,
    int? updatedAtMs,
    int? retryCount,
    String? lastError,
    bool clearLastError = false,
    PendingOpStatus? status,
  }) =>
      PendingOp(
        opId: opId,
        entityTable: entityTable,
        entityId: entityId,
        opType: opType,
        payloadJson: payloadJson ?? this.payloadJson,
        householdId: householdId ?? this.householdId,
        ownerUserId: ownerUserId ?? this.ownerUserId,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
        createdAtMs: createdAtMs,
        retryCount: retryCount ?? this.retryCount,
        lastError: clearLastError ? null : (lastError ?? this.lastError),
        status: status ?? this.status,
      );

  Map<String, dynamic> toMap() => {
        'op_id': opId,
        'entity_table': entityTable,
        'entity_id': entityId,
        'op_type': opType.dbValue,
        'payload_json': payloadJson,
        'household_id': householdId,
        'owner_user_id': ownerUserId,
        'updated_at_ms': updatedAtMs,
        'created_at_ms': createdAtMs,
        'retry_count': retryCount,
        'last_error': lastError,
        'status': status.dbValue,
      };

  factory PendingOp.fromMap(Map<String, dynamic> m) => PendingOp(
        opId: m['op_id'] as String,
        entityTable: m['entity_table'] as String,
        entityId: m['entity_id'] as String,
        opType: PendingOpType.fromDb(m['op_type'] as String?),
        payloadJson: m['payload_json'] as String? ?? '{}',
        householdId: m['household_id'] as String?,
        ownerUserId: m['owner_user_id'] as String?,
        updatedAtMs: (m['updated_at_ms'] as num).toInt(),
        createdAtMs: (m['created_at_ms'] as num).toInt(),
        retryCount: (m['retry_count'] as num?)?.toInt() ?? 0,
        lastError: m['last_error'] as String?,
        status: PendingOpStatus.fromDb(m['status'] as String?),
      );
}

class NaivesLedgerSnapshot {
  const NaivesLedgerSnapshot({
    required this.settings,
    required this.accounts,
    required this.categories,
    required this.cicilanPlans,
    required this.transactions,
    required this.recurringRules,
    required this.holdings,
    required this.activities,
    required this.pendingCaptures,
    required this.reconciliationLogs,
    required this.monthlyClosings,
  });

  final NaivesSettings settings;
  final List<Account> accounts;
  final List<CategoryItem> categories;
  final List<CicilanPlan> cicilanPlans;
  final List<LedgerTransaction> transactions;
  final List<RecurringRule> recurringRules;
  final List<PortfolioHolding> holdings;
  final List<PortfolioActivity> activities;
  final List<PendingCapture> pendingCaptures;
  final List<ReconciliationLog> reconciliationLogs;
  final List<MonthlyClosing> monthlyClosings;

  NaivesLedgerSnapshot copyWith({
    NaivesSettings? settings,
    List<Account>? accounts,
    List<CategoryItem>? categories,
    List<CicilanPlan>? cicilanPlans,
    List<LedgerTransaction>? transactions,
    List<RecurringRule>? recurringRules,
    List<PortfolioHolding>? holdings,
    List<PortfolioActivity>? activities,
    List<PendingCapture>? pendingCaptures,
    List<ReconciliationLog>? reconciliationLogs,
    List<MonthlyClosing>? monthlyClosings,
  }) {
    return NaivesLedgerSnapshot(
      settings: settings ?? this.settings,
      accounts: accounts ?? this.accounts,
      categories: categories ?? this.categories,
      cicilanPlans: cicilanPlans ?? this.cicilanPlans,
      transactions: transactions ?? this.transactions,
      recurringRules: recurringRules ?? this.recurringRules,
      holdings: holdings ?? this.holdings,
      activities: activities ?? this.activities,
      pendingCaptures: pendingCaptures ?? this.pendingCaptures,
      reconciliationLogs: reconciliationLogs ?? this.reconciliationLogs,
      monthlyClosings: monthlyClosings ?? this.monthlyClosings,
    );
  }

  Map<String, dynamic> toJson() => {
        'schema_version': 3,
        'settings': settings.toKeyValues(),
        'accounts': accounts.map((e) => e.toMap()).toList(),
        'categories': categories.map((e) => e.toMap()).toList(),
        'cicilan_plans': cicilanPlans.map((e) => e.toMap()).toList(),
        'transactions': transactions.map((e) => e.toJsonMap()).toList(),
        'recurring_rules': recurringRules.map((e) => e.toMap()).toList(),
        'portfolio_holdings': holdings.map((e) => e.toMap()).toList(),
        'portfolio_activities': activities.map((e) => e.toMap()).toList(),
        'pending_captures': pendingCaptures.map((e) => e.toMap()).toList(),
        'reconciliation_logs':
            reconciliationLogs.map((e) => e.toMap()).toList(),
        'monthly_closings': monthlyClosings.map((e) => e.toMap()).toList(),
      };

  factory NaivesLedgerSnapshot.fromJson(Map<String, dynamic> m) {
    final rawSettings = (m['settings'] as Map<String, dynamic>? ?? const {})
        .map((k, v) => MapEntry(k, v.toString()));
    return NaivesLedgerSnapshot(
      settings: NaivesSettings.fromKeyValues(rawSettings),
      accounts: (m['accounts'] as List<dynamic>? ?? const [])
          .map((e) => Account.fromMap(e as Map<String, dynamic>))
          .toList(),
      categories: (m['categories'] as List<dynamic>? ?? const [])
          .map((e) => CategoryItem.fromMap(e as Map<String, dynamic>))
          .toList(),
      cicilanPlans: (m['cicilan_plans'] as List<dynamic>? ?? const [])
          .map((e) => CicilanPlan.fromMap(e as Map<String, dynamic>))
          .toList(),
      transactions: (m['transactions'] as List<dynamic>? ?? const [])
          .map((e) => LedgerTransaction.fromMap(e as Map<String, dynamic>))
          .toList(),
      recurringRules: (m['recurring_rules'] as List<dynamic>? ?? const [])
          .map((e) => RecurringRule.fromMap(e as Map<String, dynamic>))
          .toList(),
      holdings: (m['portfolio_holdings'] as List<dynamic>? ?? const [])
          .map((e) => PortfolioHolding.fromMap(e as Map<String, dynamic>))
          .toList(),
      activities: (m['portfolio_activities'] as List<dynamic>? ?? const [])
          .map((e) => PortfolioActivity.fromMap(e as Map<String, dynamic>))
          .toList(),
      pendingCaptures: (m['pending_captures'] as List<dynamic>? ?? const [])
          .map((e) => PendingCapture.fromMap(e as Map<String, dynamic>))
          .toList(),
      reconciliationLogs:
          (m['reconciliation_logs'] as List<dynamic>? ?? const [])
              .map((e) => ReconciliationLog.fromMap(e as Map<String, dynamic>))
              .toList(),
      monthlyClosings: (m['monthly_closings'] as List<dynamic>? ?? const [])
          .map((e) => MonthlyClosing.fromMap(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
