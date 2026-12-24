import 'package:flutter/foundation.dart';

import '../../data/naives_auto_capture_service.dart';
import '../../data/naives_backup_crypto.dart';
import '../../data/naives_household_sync_adapter.dart';
import '../../data/naives_notification_service.dart';
import '../../data/naives_ocr_service.dart';
import '../../data/naives_repository.dart';
import '../../data/naives_security_service.dart';
import '../../data/sync/supabase_household_gateway.dart';
import '../../data/sync/sync_engine.dart';
import '../../data/sync/sync_remote_gateway.dart';
import '../../domain/coretax_spt_engine.dart';
import '../../domain/csv_dedupe_engine.dart';
import '../../domain/ips_rebalance_engine.dart';
import '../../domain/ledger_engine.dart';
import '../../domain/models.dart';
import '../../domain/seed_data.dart';
import '../../domain/sync_rules.dart';
import '../../domain/wib_clock.dart';
import '../mascot/naives_mascot.dart';

/// Unified presentation state controller coordinating pure Dart domain math,
/// transactional Drift SQLite v4 persistence, 4-channel notifications, BYOK OCR,
/// opt-in M4 auto-capture, and Supabase Household v4 delta sync.
class NaivesStore extends ChangeNotifier {
  NaivesStore({
    required this.repository,
    NaivesSecurityService? security,
    NaivesOcrService? ocr,
    NaivesNotificationService? notifications,
    NaivesAutoCaptureService? autoCapture,
    NaivesHouseholdSyncAdapter? householdSync,
    HouseholdSyncGateway? syncGateway,
    SyncEngine? syncEngine,
    WibClock? clock,
    HouseholdIdentity? identityOverride,
  })  : security = security ?? NaivesSecurityService(),
        ocr = ocr ?? NaivesOcrService(clock: clock),
        notifications = notifications ?? NaivesNotificationService(clock: clock),
        autoCapture = autoCapture ?? NaivesAutoCaptureService(clock: clock),
        householdSync = householdSync ?? NaivesHouseholdSyncAdapter(),
        clock = clock ?? WibClock(),
        identity = identityOverride ?? HouseholdIdentity.forPlatform(isWeb: kIsWeb) {
    this.syncEngine = syncEngine ??
        SyncEngine(
          repository: repository,
          gateway: syncGateway ?? SupabaseHouseholdGateway(),
          autoJoinDefaultHousehold: true,
          defaultIdentity: identity,
          onLocalDataChanged: () => reload(scheduleRemotePush: false),
          onStateChanged: () {
            if (_ready) {
              _refreshPendingOpsCount();
              notifyListeners();
            }
          },
        );
  }

  final NaivesRepository repository;
  final NaivesSecurityService security;
  final NaivesOcrService ocr;
  final NaivesNotificationService notifications;
  final NaivesAutoCaptureService autoCapture;
  final NaivesHouseholdSyncAdapter householdSync;
  late final SyncEngine syncEngine;
  final WibClock clock;
  final HouseholdIdentity identity;

  bool _ready = false;
  bool _locked = false;
  bool _showSplash = true;
  NaivesLedgerSnapshot? _snapshot;
  LedgerComputation? _computed;
  int _pendingOpsCount = 0;
  int _failedOpsCount = 0;
  HouseholdInviteResult? _activeInvite;

  int _tabIndex = 0; // 0=Overview, 1=Cash, 2=Wealth, 3=Tools
  int _cashSubIndex = 0; // 0=Cash & Bills, 1=Cicilan, 2=Ledger
  int _wealthSubIndex = 1; // 0=Balance Sheet, 1=Investments (default), 2=Fixed Assets
  bool _showFullFamilyNetWorth = false;
  int _toolsSubIndex = 0; // 0=Close, 1=Import, 2=Vault, 3=Mascot
  HouseholdLens _activeLens = HouseholdLens.household;
  String _selectedYm = '';
  String? _selectedDonutCat;
  String _ledgerSearch = '';
  String _ledgerFilterAcc = 'all';
  String _ledgerFilterType = 'all';
  String _ledgerAuthorFilter = 'all';
  String _ledgerFilterSourceTag = 'all';
  final Map<TxType, String> _lastUsedAccountByMode = {};
  String? _pendingDeepLink;

  bool get ready => _ready;
  bool get locked => _locked;
  bool get showSplash => _showSplash;
  NaivesLedgerSnapshot get snapshot => _snapshot!;
  LedgerComputation get computed => _computed!;
  NaivesSettings get settings => snapshot.settings;
  int get pendingOpsCount => _pendingOpsCount;
  int get failedOpsCount => _failedOpsCount;
  bool get schemaOutdated => syncEngine.schemaOutdated;
  HouseholdSession? get householdSession => syncEngine.session;
  HouseholdInviteResult? get activeInvite => _activeInvite;
  SyncEngineState get syncState => syncEngine.state;
  String? get syncLastError => syncEngine.lastError;
  HouseholdLens get activeLens => _activeLens;
  String? get currentUserId =>
      syncEngine.session?.userId ?? _snapshot?.settings.ownerUserId;
  Map<String, String> get memberNames => syncEngine.memberNames;
  int get serverClockOffsetMs => syncEngine.serverClockOffsetMs;
  int get lastServerSyncMs => syncEngine.lastServerSyncMs;
  int get ledgerEpoch => syncEngine.ledgerEpoch;
  String get effectiveActorName {
    final sName = syncEngine.session?.displayName?.trim() ?? '';
    if (sName.isNotEmpty) return sName;
    final stored = _snapshot?.settings.actorDisplayName.trim() ?? '';
    if (stored.isNotEmpty) return stored;
    return identity.selfName;
  }

  /// Resolves the active tri-persona mascot (`Vian`, `Marshella`, or combined `Household` duo)
  /// from the active household lens (`Me | Partner | Household`) and authenticated user.
  MascotPersona get activeMascotPersona {
    switch (_activeLens) {
      case HouseholdLens.household:
        return MascotPersona.household;
      case HouseholdLens.partner:
        final partnerKey = identity.partnerName.trim();
        return MascotPersona.fromUserKey(
          partnerKey.isNotEmpty ? partnerKey : 'partner',
        );
      case HouseholdLens.me:
        final userKey = [
          syncEngine.session?.displayName ?? '',
          syncEngine.session?.email ?? '',
          _snapshot?.settings.actorDisplayName ?? '',
          identity.selfName,
        ].firstWhere(
          (s) {
            final t = s.trim().toLowerCase();
            return t.isNotEmpty && t != 'member';
          },
          orElse: () => '',
        );
        return MascotPersona.fromUserKey(userKey);
    }
  }

  /// True when the signed-in Supabase account role/name does not match this
  /// device's expected auto-identity (e.g., Vian's email signed in on Web PWA).
  bool get hasIdentityMismatch {
    final sess = syncEngine.session;
    if (sess == null || !sess.hasHousehold) return false;
    final role = (sess.role ?? '').trim().toLowerCase();
    final name = (sess.displayName ?? '').trim().toLowerCase();
    if (role.isNotEmpty && role != identity.preferredRole.toLowerCase()) {
      return true;
    }
    if (name.isNotEmpty &&
        name != 'member' &&
        name != identity.selfName.toLowerCase()) {
      return true;
    }
    return false;
  }

  String resolveAuthorName({
    String? createdByName,
    String? createdByUserId,
    String? ownerUserId,
  }) =>
      SyncableTables.resolveAuthorName(
        createdByName: createdByName,
        createdByUserId: createdByUserId,
        ownerUserId: ownerUserId,
        memberNamesById: syncEngine.memberNames,
      );

  List<Account> get visibleAccounts => NaivesLedgerEngine.filterAccountsForLens(
        accounts: snapshot.accounts,
        lens: _activeLens,
        currentUserId: currentUserId,
      );

  List<CicilanPlan> get visibleCicilanPlans =>
      NaivesLedgerEngine.filterCicilanForLens(
        plans: snapshot.cicilanPlans,
        visibleAccountIds: {for (final a in visibleAccounts) a.id},
        lens: _activeLens,
      );

  List<LedgerTransaction> get visibleTransactions =>
      NaivesLedgerEngine.filterTransactionsForLens(
        transactions: snapshot.transactions,
        visibleAccountIds: {for (final a in visibleAccounts) a.id},
        lens: _activeLens,
        currentUserId: currentUserId,
      );

  List<PortfolioHolding> get visibleHoldings =>
      NaivesLedgerEngine.filterHoldingsForLens(
        holdings: snapshot.holdings,
        lens: _activeLens,
        currentUserId: currentUserId,
      );

  bool get needsV51SqlUpgrade => syncEngine.needsV51SqlUpgrade;
  int get cloudSchemaVersion => syncEngine.cloudSchemaVersion;

  List<FixedAsset> get visibleFixedAssets =>
      NaivesLedgerEngine.filterFixedAssetsForLens(
        assets: snapshot.fixedAssets,
        lens: _activeLens,
        currentUserId: currentUserId,
      );

  List<LoanPayable> get visibleLoanPayables =>
      NaivesLedgerEngine.filterLoanPayablesForLens(
        loans: snapshot.loanPayables,
        lens: _activeLens,
        currentUserId: currentUserId,
      );

  List<SavingsGoal> get visibleSavingsGoals {
    if (_activeLens == HouseholdLens.household) return snapshot.savingsGoals;
    return snapshot.savingsGoals
        .where(
          (g) => NaivesLedgerEngine.matchesOwnerLens(
            ownerUserId: g.ownerUserId,
            lens: _activeLens,
            currentUserId: currentUserId,
          ),
        )
        .toList();
  }

  int get tabIndex => _tabIndex;
  int get cashSubIndex => _cashSubIndex;
  int get toolsSubIndex => _toolsSubIndex;
  String get selectedYm => _selectedYm;
  String? get selectedDonutCat => _selectedDonutCat;
  String get ledgerSearch => _ledgerSearch;
  String get ledgerFilterAcc => _ledgerFilterAcc;
  String get ledgerFilterType => _ledgerFilterType;
  String get ledgerAuthorFilter => _ledgerAuthorFilter;
  String get ledgerFilterSourceTag => _ledgerFilterSourceTag;
  String? get pendingDeepLink => _pendingDeepLink;

  String? lastUsedAccountForMode(TxType mode) => _lastUsedAccountByMode[mode];

  void rememberAccountForMode(TxType mode, String accountId) {
    _lastUsedAccountByMode[mode] = accountId;
  }

  /// Active pooled liquid accounts visible under the current household lens.
  List<Account> get visiblePooledAccounts => visibleAccounts
      .where((a) => !a.isArchived && a.accountType.isLiquid && a.isInCashPool)
      .toList();

  /// Active liquid accounts excluded from the Main Cash Pool (protected reserves).
  List<Account> get visibleReserveAccounts => visibleAccounts
      .where((a) => !a.isArchived && a.accountType.isLiquid && !a.isInCashPool)
      .toList();

  /// Preferred `Main Cash Pool` master account for the current lens/user, if created.
  Account? get activePoolMaster {
    final masters = visibleAccounts
        .where((a) => !a.isArchived && a.isPoolMaster)
        .toList();
    if (masters.isEmpty) return null;
    final me = repository.ownerUserId;
    if (_activeLens != HouseholdLens.partner && me != null && me.isNotEmpty) {
      final mine = masters.where((m) => m.ownerUserId == me);
      if (mine.isNotEmpty) return mine.first;
    }
    return masters.first;
  }

  /// Known Indonesian bank/e-wallet source tags plus any custom tags in the ledger.
  List<String> get availablePaymentSourceTags {
    const defaults = <String>[
      'myBCA',
      'BRImo',
      'Krom',
      "Livin'",
      'Jago',
      'SeaBank',
      'GoPay',
      'ShopeePay',
      'OVO',
      'Cash',
    ];
    final seen = <String>{...defaults};
    for (final tx in snapshot.transactions) {
      final tag = tx.paymentSourceTag?.trim() ?? '';
      if (tag.isNotEmpty) seen.add(tag);
    }
    return seen.toList();
  }

  Future<void> _refreshPendingOpsCount() async {
    try {
      _pendingOpsCount = await repository.countUnflushedOps();
      _failedOpsCount = await repository.countPendingOps(
        status: PendingOpStatus.failed,
      );
    } catch (_) {}
  }

  Future<int> discardFailedOps() async {
    final removed = await syncEngine.discardFailedOps();
    await _refreshPendingOpsCount();
    notifyListeners();
    return removed;
  }

  Future<void> init({
    bool includeDemoData = false,
    bool startWithSplash = true,
  }) async {
    _showSplash = startWithSplash;
    _selectedYm = clock.currentYm();
    await repository.init();
    repository.setSyncIdentity(
      householdId: repository.householdId,
      ownerUserId: repository.ownerUserId,
      actorDisplayName: identity.selfName,
    );
    _snapshot = await repository.loadOrSeed(includeDemoData: includeDemoData);
    _recompute();
    await _refreshPendingOpsCount();
    _locked = _snapshot!.settings.biometricLock;
    _ready = true;
    notifyListeners();

    await notifications.init(onPayloadTap: _handleNotificationPayload);
    await notifications.syncSchedules(
      snapshot: _snapshot!,
      computed: _computed!,
    );
    _syncAutoCaptureBinding();
    await syncEngine.init();
    await _refreshPendingOpsCount();
    notifyListeners();
  }

  @override
  void dispose() {
    syncEngine.dispose();
    super.dispose();
  }

  void _handleNotificationPayload(String payload) {
    _pendingDeepLink = payload;
    if (payload == 'monthly_close') {
      _tabIndex = 3;
      _toolsSubIndex = 0;
    } else if (payload == 'weekly_audit') {
      _tabIndex = 0;
    } else if (payload.startsWith('pay_cc:') || payload.startsWith('reconcile:')) {
      _tabIndex = 1;
      _cashSubIndex = 0;
    }
    notifyListeners();
  }

  String? consumePendingDeepLink() {
    final p = _pendingDeepLink;
    _pendingDeepLink = null;
    return p;
  }

  void _syncAutoCaptureBinding() {
    if (_snapshot == null) return;
    autoCapture.attach(
      enabled: _snapshot!.settings.autoCaptureEnabled,
      getCategories: () => _snapshot?.categories ?? const [],
      onAlert: (alert) async {
        await repository.ingestNotificationAlert(alert);
        await reload();
      },
    );
  }

  void _recompute() {
    if (_snapshot == null) return;
    _computed = NaivesLedgerEngine.compute(
      snapshot: _snapshot!,
      periodYm: _selectedYm,
      lens: _activeLens,
      currentUserId: currentUserId,
      asOfDateIso: clock.todayIso(),
    );
  }

  Future<void> reload({
    bool checkAnomalies = false,
    bool scheduleRemotePush = true,
  }) async {
    _snapshot = await repository.loadSnapshot() ??
        NaivesSeedData.buildInitialSnapshot(
          clock: clock,
          includeDemoData: false,
        );
    _recompute();
    await _refreshPendingOpsCount();
    notifyListeners();
    await notifications.syncSchedules(
      snapshot: _snapshot!,
      computed: _computed!,
    );
    if (checkAnomalies) {
      await notifications.checkAndFireAnomalies(
        snapshot: _snapshot!,
        computed: _computed!,
      );
    }
    if (scheduleRemotePush) {
      syncEngine.schedulePush();
    }
  }

  // --- HOUSEHOLD CLOUD SYNC & ONBOARDING ---
  Future<SyncRunReport> onAppResumed() async {
    final report = await syncEngine.onAppResumed();
    await _refreshPendingOpsCount();
    notifyListeners();
    return report;
  }

  Future<SyncRunReport> syncHouseholdNow() async {
    final report = await syncEngine.syncNow(reason: 'manual_vault');
    await _refreshPendingOpsCount();
    notifyListeners();
    return report;
  }

  Future<HouseholdSession> signInHousehold({
    required String email,
    required String password,
  }) async {
    final s = await syncEngine.signIn(email: email, password: password);
    await reload(scheduleRemotePush: false);
    return s;
  }

  Future<HouseholdSession> signUpHousehold({
    required String email,
    required String password,
    String displayName = '',
  }) async {
    final s = await syncEngine.signUp(
      email: email,
      password: password,
      displayName: displayName.trim().isEmpty ? identity.selfName : displayName,
    );
    await reload(scheduleRemotePush: false);
    return s;
  }

  Future<HouseholdSession> ensureDefaultHousehold({
    String? displayName,
    String? preferredRole,
  }) async {
    final s = await syncEngine.ensureDefaultHousehold(
      displayName: displayName ?? identity.selfName,
      preferredRole: preferredRole ?? identity.preferredRole,
    );
    await reload(scheduleRemotePush: false);
    return s;
  }

  Future<HouseholdSession> createHousehold({
    required String name,
    String displayName = '',
  }) async {
    final s = await syncEngine.createHousehold(
      name: name,
      displayName: displayName,
    );
    await reload(scheduleRemotePush: false);
    return s;
  }

  Future<HouseholdInviteResult> generatePartnerInvite() async {
    final inv = await syncEngine.generatePartnerInvite(ttlMinutes: 15);
    _activeInvite = inv;
    notifyListeners();
    return inv;
  }

  Future<HouseholdSession> joinHouseholdByCode({
    required String code,
    String displayName = '',
  }) async {
    final s = await syncEngine.joinHouseholdByCode(
      code: code,
      displayName: displayName,
    );
    _activeInvite = null;
    await reload(scheduleRemotePush: false);
    return s;
  }

  Future<void> signOutHousehold() async {
    _activeInvite = null;
    await syncEngine.signOut();
    await reload(scheduleRemotePush: false);
  }

  // --- NAVIGATION & UI STATE ---
  void dismissSplash() {
    _showSplash = false;
    notifyListeners();
  }

  void openSplash() {
    _showSplash = true;
    notifyListeners();
  }

  void setTab(int idx) {
    _tabIndex = idx.clamp(0, 3);
    notifyListeners();
  }

  int get wealthSubIndex => _wealthSubIndex;
  bool get showFullFamilyNetWorth => _showFullFamilyNetWorth;

  void setCashSub(int idx) {
    _cashSubIndex = idx.clamp(0, 2);
    notifyListeners();
  }

  void setWealthSub(int idx) {
    _wealthSubIndex = idx.clamp(0, 2);
    notifyListeners();
  }

  void setShowFullFamilyNetWorth(bool fullFamily) {
    if (_showFullFamilyNetWorth == fullFamily) return;
    _showFullFamilyNetWorth = fullFamily;
    notifyListeners();
  }

  void setToolsSub(int idx) {
    _toolsSubIndex = idx.clamp(0, 2);
    notifyListeners();
  }

  void setLens(HouseholdLens lens) {
    if (_activeLens == lens) return;
    _activeLens = lens;
    _selectedDonutCat = null;
    _ledgerFilterAcc = 'all';
    _ledgerFilterSourceTag = 'all';
    _recompute();
    notifyListeners();
  }

  void shiftMonth(int delta) {
    _selectedYm = WibClock.shiftYm(_selectedYm, delta);
    _selectedDonutCat = null;
    _recompute();
    notifyListeners();
  }

  void setSelectedYm(String ym) {
    if (ym == _selectedYm) return;
    _selectedYm = ym;
    _selectedDonutCat = null;
    _recompute();
    notifyListeners();
  }

  void setSelectedDonutCat(String? catId) {
    _selectedDonutCat = catId;
    notifyListeners();
  }

  void setLedgerSearch(String q) {
    _ledgerSearch = q;
    notifyListeners();
  }

  void setLedgerFilterAcc(String accId) {
    _ledgerFilterAcc = accId;
    notifyListeners();
  }

  void setLedgerFilterType(String type) {
    _ledgerFilterType = type;
    notifyListeners();
  }

  void setLedgerAuthorFilter(String author) {
    _ledgerAuthorFilter = author;
    notifyListeners();
  }

  void setLedgerSourceTagFilter(String tag) {
    _ledgerFilterSourceTag = tag;
    notifyListeners();
  }

  Future<bool> unlockBiometric() async {
    final ok = await security.authenticateBiometric();
    if (ok) {
      _locked = false;
      notifyListeners();
    }
    return ok;
  }

  void unlockForTesting() {
    _locked = false;
    notifyListeners();
  }

  bool isPeriodLocked(String ym) => snapshot.monthlyClosings
      .any((c) => c.periodYm == ym && c.isLocked);

  CategoryItem categoryById(String id) {
    if (id == 'spouse_transfer') {
      return const CategoryItem(
        id: 'spouse_transfer',
        name: 'Spouse Transfer',
        emoticon: '💞',
        categoryGroup: CategoryGroup.transfer,
        isCoreLiving: false,
      );
    }
    return snapshot.categories.firstWhere(
      (c) => c.id == id,
      orElse: () => const CategoryItem(
        id: 'other',
        name: 'General',
        emoticon: '🧾',
        categoryGroup: CategoryGroup.expense,
      ),
    );
  }

  Account? accountById(String id) {
    for (final a in snapshot.accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  List<PendingCapture> get activePendingCaptures => snapshot.pendingCaptures
      .where((p) => p.status == PendingCaptureStatus.pending)
      .toList();

  List<RecurringRule> get unpostedRecurringForMonth => snapshot.recurringRules
      .where((r) => r.isActive && r.lastPostedYm != _selectedYm)
      .toList();

  // --- SETTINGS MUTATIONS ---
  Future<void> updateSettings(NaivesSettings next) async {
    await repository.saveSettings(next);
    await reload();
    _syncAutoCaptureBinding();
  }

  Future<void> toggleTheme() => updateSettings(
        settings.copyWith(themeMode: settings.isSumiDark ? 'washi' : 'sumi'),
      );

  Future<void> togglePrivacy() => updateSettings(
        settings.copyWith(privacyMode: !settings.privacyMode),
      );

  Future<void> toggleMascotStyle() => updateSettings(
        settings.copyWith(
          mascotMode: settings.preferLineSticker ? 'svg' : 'sticker',
        ),
      );

  Future<void> toggleExcludeFamily() => updateSettings(
        settings.copyWith(
          excludeFamilyFromFire: !settings.excludeFamilyFromFire,
        ),
      );

  Future<void> setUsdIdr(int rate) => updateSettings(
        settings.copyWith(usdIdr: rate),
      );

  Future<void> setFireSwrBps(int bps) => updateSettings(
        settings.copyWith(fireSwrBps: bps.clamp(300, 400)),
      );

  Future<void> setIpsConfig({
    Map<String, double>? targetsPct,
    int? inflowPlanIdr,
  }) =>
      updateSettings(
        settings.copyWith(
          ipsTargetsJson: targetsPct != null
              ? IpsRebalanceEngine.encodeTargetsJson(targetsPct)
              : null,
          ipsInflowPlanIdr: inflowPlanIdr,
        ),
      );

  void _assertPeriodUnlocked(String dateOrYm) {
    final ym = dateOrYm.length >= 7 ? dateOrYm.substring(0, 7) : _selectedYm;
    if (isPeriodLocked(ym)) {
      throw StateError(
        'Month $ym is closed & locked. Unlock it in Tools -> Close before modifying.',
      );
    }
  }

  // --- TRANSACTIONS CRUD ---
  Future<void> saveTransaction(LedgerTransaction tx) async {
    _assertPeriodUnlocked(tx.txDate);
    await repository.upsertTransaction(tx);
    await reload(checkAnomalies: true);
  }

  Future<void> deleteTransaction(LedgerTransaction tx) async {
    _assertPeriodUnlocked(tx.txDate);
    await repository.deleteTransaction(tx.id);
    await reload();
  }

  // --- ACCOUNTS CRUD ---
  Future<void> saveAccount(Account account) async {
    await repository.upsertAccount(account);
    await reload();
  }

  Future<bool> deleteAccountIfUnlinked(String accountId) async {
    final ok = await repository.deleteAccountIfUnlinked(accountId);
    if (ok) await reload();
    return ok;
  }

  Future<void> archiveAccount(String accountId, {bool archived = true}) async {
    await repository.archiveAccount(accountId, archived: archived);
    await reload();
  }

  // --- CATEGORIES & RECURRING CRUD ---
  Future<void> saveCategory(CategoryItem category) async {
    await repository.upsertCategory(category);
    await reload();
  }

  Future<bool> deleteCategoryIfUnused(String categoryId) async {
    final ok = await repository.deleteCategoryIfUnused(categoryId);
    if (ok) await reload();
    return ok;
  }

  Future<void> saveRecurringRule(RecurringRule rule) async {
    await repository.upsertRecurringRule(rule);
    await reload();
  }

  Future<void> deleteRecurringRule(String ruleId) async {
    await repository.deleteRecurringRule(ruleId);
    await reload();
  }

  Future<List<LedgerTransaction>> postAllDueRecurring() async {
    _assertPeriodUnlocked(_selectedYm);
    final posted = await repository.postDueRecurringRules(_selectedYm);
    await reload(checkAnomalies: true);
    return posted;
  }

  // --- ATOMIC CICILAN CRUD ---
  Future<void> saveCicilan(CicilanPlan plan) async {
    await repository.upsertCicilan(plan);
    await reload();
  }

  Future<void> deleteCicilan(String planId) async {
    await repository.deleteCicilan(planId);
    await reload();
  }

  Future<LedgerTransaction?> postCicilan(String planId) async {
    final tx = await repository.postCicilanInstallment(cicilanId: planId);
    await reload(checkAnomalies: true);
    return tx;
  }

  Future<LedgerTransaction?> undoCicilan(String planId) async {
    final removed = await repository.undoCicilanInstallment(planId);
    await reload();
    return removed;
  }

  Future<LedgerTransaction?> earlyPayoffCicilan(String planId) async {
    final tx = await repository.earlyPayoffCicilan(planId);
    await reload();
    return tx;
  }

  // --- PORTFOLIO HOLDINGS & ACTIVITIES CRUD ---
  Future<void> saveHolding(PortfolioHolding holding) async {
    await repository.upsertHolding(holding);
    await reload();
  }

  Future<void> deleteHolding(String holdingId) async {
    await repository.deleteHolding(holdingId);
    await reload();
  }

  List<Account> get visibleRdnAccounts => visibleAccounts
      .where((a) => !a.isArchived && a.accountType == AccountType.rdn)
      .toList();

  Future<PortfolioActivity> addPortfolioActivity(
    PortfolioActivity activity, {
    bool syncRdnCash = false,
    String? rdnAccountId,
  }) async {
    if (syncRdnCash) {
      _assertPeriodUnlocked(activity.activityDate);
    }
    final saved = await repository.recordPortfolioActivityAndUpdateHolding(
      activity: activity,
      liveUsdIdr: settings.usdIdr,
      syncRdnCash: syncRdnCash,
      rdnAccountId: rdnAccountId,
    );
    await reload();
    return saved;
  }

  Future<void> deletePortfolioActivityAndReplay(String activityId) async {
    await repository.deletePortfolioActivityAndReplay(
      activityId: activityId,
      liveUsdIdr: settings.usdIdr,
    );
    await reload();
  }

  Future<int> batchUpdateHoldingPrices(
    Map<String, double> pricesByHoldingId,
  ) async {
    final count = await repository.batchUpdateHoldingPrices(
      pricesByHoldingId: pricesByHoldingId,
      asOfDateIso: clock.todayIso(),
    );
    await reload();
    return count;
  }

  // --- v5.1 POOLED CASH, FIXED ASSETS, LOAN PAYABLES & SAVINGS GOALS ---
  Future<Account> ensureMainCashPoolAccount() async {
    final pool = await repository.ensureMainCashPoolAccount(
      userKey: currentUserId ?? identity.selfName,
      ownerUserId: currentUserId,
    );
    await reload();
    return pool;
  }

  Future<void> saveFixedAsset(FixedAsset asset) async {
    await repository.upsertFixedAsset(asset);
    await reload();
  }

  Future<void> deleteFixedAsset(String assetId) async {
    await repository.deleteFixedAsset(assetId);
    await reload();
  }

  Future<({FixedAsset asset, LoanPayable? loan, LedgerTransaction? tx})>
      createFixedAssetWithAcquisition({
    required FixedAsset asset,
    required FixedAssetAcquisitionMode mode,
    String? paymentAccountId,
    String? paymentSourceTag,
    LoanPayable? loan,
    int downPaymentIdr = 0,
  }) async {
    if (mode != FixedAssetAcquisitionMode.alreadyOwned) {
      _assertPeriodUnlocked(asset.purchaseDate);
    }
    final result = await repository.createFixedAssetWithAcquisition(
      asset: asset,
      mode: mode,
      paymentAccountId: paymentAccountId,
      paymentSourceTag: paymentSourceTag,
      loan: loan,
      downPaymentIdr: downPaymentIdr,
    );
    await reload();
    return result;
  }

  Future<void> saveLoanPayable(LoanPayable loan) async {
    await repository.upsertLoanPayable(loan);
    await reload();
  }

  Future<void> deleteLoanPayable(String loanId) async {
    await repository.deleteLoanPayable(loanId);
    await reload();
  }

  Future<LedgerTransaction> recordLoanPayment({
    required String loanId,
    required String fromAccountId,
    required int amountIdr,
    required int principalIdr,
    required int interestIdr,
    int feeIdr = 0,
    required String txDate,
    String? merchant,
    String note = '',
    String? paymentSourceTag,
    RecordVisibility? visibility,
  }) async {
    _assertPeriodUnlocked(txDate);
    final tx = await repository.recordLoanPayment(
      loanId: loanId,
      fromAccountId: fromAccountId,
      amountIdr: amountIdr,
      principalIdr: principalIdr,
      interestIdr: interestIdr,
      feeIdr: feeIdr,
      txDate: txDate,
      merchant: merchant,
      note: note,
      paymentSourceTag: paymentSourceTag,
      visibility: visibility,
    );
    await reload(checkAnomalies: true);
    return tx;
  }

  Future<void> saveSavingsGoal(SavingsGoal goal) async {
    await repository.upsertSavingsGoal(goal);
    await reload();
  }

  Future<void> deleteSavingsGoal(String goalId) async {
    await repository.deleteSavingsGoal(goalId);
    await reload();
  }

  // --- RECONCILIATION ---
  ReconciliationDiagnosis diagnoseAccount(
    String accountId,
    int actualBalanceIdr,
  ) {
    return NaivesLedgerEngine.diagnoseReconciliation(
      snapshot: snapshot,
      computed: computed,
      accountId: accountId,
      actualBalanceIdr: actualBalanceIdr,
    );
  }

  Future<LedgerTransaction?> commitReconciliation({
    required String accountId,
    required int actualBalanceIdr,
    String note = '',
  }) async {
    final acc = accountById(accountId);
    if (acc == null) return null;
    final pos = computed.positions[accountId]!;
    final book =
        acc.accountType == AccountType.cc ? pos.statementDebtIdr : pos.balanceIdr;
    final adj = await repository.recordReconciliation(
      account: acc,
      bookBalanceIdr: book,
      actualBalanceIdr: actualBalanceIdr,
      note: note,
    );
    await reload();
    return adj;
  }

  Future<void> toggleAccountPoolMembership(
    Account account,
    bool includeInPool,
  ) async {
    await repository.upsertAccount(
      account.copyWith(
        isInCashPool: includeInPool,
        updatedAt: clock.nowIsoTimestamp(),
      ),
    );
    await reload();
  }

  Future<LedgerTransaction?> commitPoolCheckpoint({
    required Account poolMaster,
    required int actualTotalPoolIdr,
    Map<String, int> actualBalancesByAccountId = const {},
    String note = '',
  }) async {
    _assertPeriodUnlocked(clock.todayIso());
    final adj = await repository.recordPoolCheckpoint(
      poolMaster: poolMaster,
      bookTotalPoolIdr: computed.pooledCashIdr,
      actualTotalPoolIdr: actualTotalPoolIdr,
      actualBalancesByAccountId: actualBalancesByAccountId,
      note: note,
    );
    await reload();
    return adj;
  }

  // --- CSV IMPORT & PENDING CAPTURES ---
  Future<({int added, int skipped})> importBankCsv({
    required String rawCsv,
    required String accountId,
  }) async {
    final parsed = CsvDedupeEngine.parseAndDedupeBankCsv(
      rawCsv: rawCsv,
      accountId: accountId,
      categories: snapshot.categories,
      existingTransactions: snapshot.transactions,
      clock: clock,
    );
    final acc = accountById(accountId);
    final pooledIds = snapshot.accounts
        .where((a) => !a.isDeleted && a.isInCashPool)
        .map((a) => a.id)
        .toSet();
    final filteredToInsert = <LedgerTransaction>[];
    var pooledSkipped = 0;
    if (acc != null && acc.isInCashPool && pooledIds.isNotEmpty) {
      for (final tx in parsed.toInsert) {
        final dup = CsvDedupeEngine.findPooledDuplicate(
          txDate: tx.txDate,
          amountIdr: tx.amountIdr,
          merchant: tx.merchant,
          refNo: tx.refNo,
          sourceTag: acc.institution,
          existingTransactions: snapshot.transactions,
          pooledAccountIds: pooledIds,
        );
        if (dup != null) {
          pooledSkipped++;
        } else {
          filteredToInsert.add(tx);
        }
      }
    } else {
      filteredToInsert.addAll(parsed.toInsert);
    }
    final inserted =
        await repository.insertTransactionsDeduped(filteredToInsert);
    final dbSkipped = filteredToInsert.length - inserted;
    await reload(checkAnomalies: true);
    return (
      added: inserted,
      skipped: parsed.skippedDuplicates + pooledSkipped + dbSkipped,
    );
  }

  Future<PendingCapture?> simulateTwinBriAlert() async {
    final today = clock.todayIso();
    final alert1 = CsvDedupeEngine.parseNotificationAlert(
      sourcePackage: 'com.bri.creditcard',
      rawTitle: 'Notification BRI',
      rawBody: 'Kartu Kredit BRI Rp 27.500 pada $today Ref #774411',
      categories: snapshot.categories,
      clock: clock,
    );
    final alert2 = CsvDedupeEngine.parseNotificationAlert(
      sourcePackage: 'id.co.bri.brimo',
      rawTitle: 'Transaksi QRIS BRImo',
      rawBody: 'QRIS Rp 27.500 di Kopi Kenangan Bintaro $today Ref 276500774411',
      categories: snapshot.categories,
      clock: clock,
    );
    if (alert1 == null || alert2 == null) return null;
    await repository.ingestNotificationAlert(alert1);
    final merged = await repository.ingestNotificationAlert(alert2);
    await reload();
    return merged;
  }

  Future<LedgerTransaction?> approvePendingCapture(String id) async {
    final tx = await repository.approvePendingCapture(id);
    await reload(checkAnomalies: true);
    return tx;
  }

  Future<void> dismissPendingCapture(String id) async {
    await repository.dismissPendingCapture(id);
    await reload();
  }

  Future<void> undoApprovePendingCapture({
    required String captureId,
    required String txId,
  }) async {
    await repository.deleteTransaction(txId);
    await repository.restorePendingCapture(captureId);
    await reload();
  }

  // --- MONTHLY CLOSING & SNAPSHOT ---
  Future<MonthlyClosing> closeAndLockCurrentMonth() async {
    final c = computed;
    final closing = MonthlyClosing(
      periodYm: _selectedYm,
      closedAt: clock.nowIsoTimestamp(),
      closingUsdIdr: settings.usdIdr,
      liquidCashIdr: c.liquidCashIdr,
      shortTermDebtIdr: c.shortTermDebtIdr,
      portfolioIdr: c.portfolioTotalIdr,
      investableNetWorthIdr: c.investableNetWorthIdr,
      fixedAssetsIdr: c.fixedAssetsIdr,
      incomeIdr: c.incomeIdr,
      coreExpenseIdr: c.coreExpenseIdr,
      familySupportIdr: c.familySupportIdr,
      investedIdr: c.investedIdr,
      untracedDriftIdr: c.untracedAbsIdr,
      savingsRateBps: c.savingsRateBps,
      tracingAccuracyBps: c.tracingAccuracyBps,
      runwayMonthsX10: c.runwayMonthsX10,
      grade: c.grade,
      isLocked: true,
    );
    await repository.saveMonthlyClosing(closing);
    await reload();
    return closing;
  }

  Future<void> stampSnapshotUnlocked() async {
    final c = computed;
    final existingLock = isPeriodLocked(_selectedYm);
    final closing = MonthlyClosing(
      periodYm: _selectedYm,
      closedAt: clock.nowIsoTimestamp(),
      closingUsdIdr: settings.usdIdr,
      liquidCashIdr: c.liquidCashIdr,
      shortTermDebtIdr: c.shortTermDebtIdr,
      portfolioIdr: c.portfolioTotalIdr,
      investableNetWorthIdr: c.investableNetWorthIdr,
      fixedAssetsIdr: c.fixedAssetsIdr,
      incomeIdr: c.incomeIdr,
      coreExpenseIdr: c.coreExpenseIdr,
      familySupportIdr: c.familySupportIdr,
      investedIdr: c.investedIdr,
      untracedDriftIdr: c.untracedAbsIdr,
      savingsRateBps: c.savingsRateBps,
      tracingAccuracyBps: c.tracingAccuracyBps,
      runwayMonthsX10: c.runwayMonthsX10,
      grade: c.grade,
      isLocked: existingLock,
    );
    await repository.saveMonthlyClosing(closing);
    await reload();
  }

  Future<void> toggleLockMonth(String ym) async {
    final currentlyLocked = isPeriodLocked(ym);
    if (!currentlyLocked) {
      await closeAndLockCurrentMonth();
    } else {
      await repository.setMonthlyClosingLock(ym, false);
      await reload();
    }
  }

  SptExportBundle buildSptExport() {
    final year = _selectedYm.substring(0, 4);
    return NaivesLedgerEngine.generateSptExport(
      snapshot: snapshot,
      computed: computed,
      asOfDate: '$year-12-31',
    );
  }

  CoretaxSptReport buildCoretaxSptReport({
    int? taxYear,
    int? yearEndUsdIdr,
  }) {
    final resolvedYear = taxYear ??
        (int.tryParse(_selectedYm.length >= 4 ? _selectedYm.substring(0, 4) : '') ??
            clock.nowWib().year);
    return CoretaxSptEngine.generateHistorical31Dec(
      snapshot: snapshot,
      taxYear: resolvedYear,
      yearEndUsdIdr: yearEndUsdIdr ?? settings.usdIdr,
      lens: _activeLens,
      currentUserId: currentUserId,
    );
  }

  // --- ENCRYPTED BACKUP / RESTORE / RESET ---
  Future<String> exportEncryptedBackup(String passphrase) =>
      NaivesBackupCrypto.encryptSnapshot(snapshot, passphrase);

  Future<void> restoreEncryptedBackup(
    String rawEnvelope,
    String passphrase,
  ) async {
    final restored = await NaivesBackupCrypto.decryptSnapshot(
      rawEnvelope,
      passphrase,
    );
    await repository.replaceAll(restored);
    await reload();
  }

  Future<void> resetBooks({
    required bool includeDemoData,
    bool resetCloudHousehold = false,
  }) async {
    if (resetCloudHousehold && syncEngine.session?.hasHousehold == true) {
      await syncEngine.resetCloudAndLocalLedger();
      if (includeDemoData) {
        final prev = settings;
        final demo = NaivesSeedData.buildInitialSnapshot(
          clock: clock,
          includeDemoData: true,
        );
        await repository.replaceAll(
          demo.copyWith(settings: prev),
          recordOutbox: true,
        );
      }
      await reload(scheduleRemotePush: includeDemoData);
      return;
    }
    final prev = _snapshot?.settings ?? const NaivesSettings();
    final fresh = NaivesSeedData.buildInitialSnapshot(
      clock: clock,
      includeDemoData: includeDemoData,
    );
    await repository.replaceAll(
      fresh.copyWith(
        settings: fresh.settings.copyWith(
          themeMode: prev.themeMode,
          mascotMode: prev.mascotMode,
          privacyMode: prev.privacyMode,
          biometricLock: prev.biometricLock,
          ocrProvider: prev.ocrProvider,
          ocrModel: prev.ocrModel,
          ocrBaseUrl: prev.ocrBaseUrl,
          notificationsEnabled: prev.notificationsEnabled,
          householdSyncEnabled: prev.householdSyncEnabled,
          householdId: prev.householdId,
          ownerUserId: prev.ownerUserId,
          actorDisplayName: prev.actorDisplayName,
          serverClockOffsetMs: prev.serverClockOffsetMs,
          ledgerEpoch: prev.ledgerEpoch,
          lastSyncMs: 0,
          lastServerSyncMs: 0,
          syncCursorsJson: '{}',
        ),
      ),
    );
    await reload(scheduleRemotePush: false);
  }
}
