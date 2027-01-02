import 'dart:async';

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

/// Compact immutable state for the header sync status dot so background sync
/// ticks never force full-tree chart or list rebuilds.
class SyncBadgeState {
  const SyncBadgeState({
    required this.enabled,
    required this.pendingOps,
    required this.failedOps,
    required this.syncing,
  });

  final bool enabled;
  final int pendingOps;
  final int failedOps;
  final bool syncing;

  @override
  bool operator ==(Object other) =>
      other is SyncBadgeState &&
      other.enabled == enabled &&
      other.pendingOps == pendingOps &&
      other.failedOps == failedOps &&
      other.syncing == syncing;

  @override
  int get hashCode => Object.hash(enabled, pendingOps, failedOps, syncing);
}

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
              _updateSyncBadge();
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

  /// Granular notifier for the quiet header sync dot (avoids rebuilding charts).
  final ValueNotifier<SyncBadgeState> syncBadgeNotifier = ValueNotifier(
    const SyncBadgeState(
      enabled: false,
      pendingOps: 0,
      failedOps: 0,
      syncing: false,
    ),
  );
  /// Granular notifier for the root MaterialApp theme so ledger edits never rebuild ThemeData.
  final ValueNotifier<bool> isSumiDarkNotifier = ValueNotifier<bool>(true);
  Timer? _notifDebounceTimer;

  bool _ready = false;
  bool _locked = false;
  bool _showSplash = true;
  bool _splashAutoDismiss = true;
  NaivesLedgerSnapshot? _snapshot;
  LedgerComputation? _computed;
  Map<String, Account> _accountById = const {};
  Map<String, CategoryItem> _categoryById = const {};
  List<Account> _visibleAccountsCache = const [];
  Set<String> _visibleActiveAccountIdsCache = const {};
  List<LedgerTransaction> _visibleTransactionsCache = const [];
  List<MonthlyCashflowPoint> _cashflowHistory6m = const [];
  List<({String label, int valueIdr})> _netWorthTrendFire = const [];
  List<({String label, int valueIdr})> _netWorthTrendFamily = const [];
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
  bool _ledgerMonthOnly = true;
  bool _autoProvisioningPool = false;
  final Map<TxType, String> _lastUsedAccountByMode = {};
  String? _pendingDeepLink;

  bool get ready => _ready;
  bool get locked => _locked;
  bool get showSplash => _showSplash;
  bool get splashAutoDismiss => _splashAutoDismiss;
  NaivesLedgerSnapshot get snapshot => _snapshot!;
  LedgerComputation get computed => _computed!;
  List<MonthlyCashflowPoint> get cashflowHistory6m => _cashflowHistory6m;
  List<({String label, int valueIdr})> netWorthTrend(bool fullFamilyMode) =>
      fullFamilyMode ? _netWorthTrendFamily : _netWorthTrendFire;
  Map<String, Account> get accountMap => _accountById;
  Map<String, CategoryItem> get categoryMap => _categoryById;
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

  List<Account> get visibleAccounts => _computed != null
      ? _visibleAccountsCache
      : NaivesLedgerEngine.filterAccountsForLens(
          accounts: snapshot.accounts,
          lens: _activeLens,
          currentUserId: currentUserId,
        );

  List<Account> get visibleArchivedAccounts =>
      visibleAccounts.where((a) => a.isArchived).toList();

  Set<String> get _visibleActiveAccountIds => _computed != null
      ? _visibleActiveAccountIdsCache
      : {
          for (final a in visibleAccounts)
            if (!a.isArchived) a.id,
        };

  List<CicilanPlan> get visibleCicilanPlans =>
      NaivesLedgerEngine.filterCicilanForLens(
        plans: snapshot.cicilanPlans,
        visibleAccountIds: _visibleActiveAccountIds,
        lens: _activeLens,
      );

  List<LedgerTransaction> get visibleTransactions => _computed != null
      ? _visibleTransactionsCache
      : NaivesLedgerEngine.filterTransactionsForLens(
          transactions: snapshot.transactions,
          visibleAccountIds: _visibleActiveAccountIds,
          lens: _activeLens,
          currentUserId: currentUserId,
          accountById: _accountById.isNotEmpty
              ? _accountById
              : {for (final a in snapshot.accounts) a.id: a},
        );

  List<PortfolioHolding> get visibleHoldings =>
      NaivesLedgerEngine.filterHoldingsForLens(
        holdings: snapshot.holdings,
        lens: _activeLens,
        currentUserId: currentUserId,
      );

  bool get needsV51SqlUpgrade => syncEngine.needsV51SqlUpgrade;
  bool get needsV58PortfolioSqlUpgrade => syncEngine.needsV58PortfolioSqlUpgrade;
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

  bool get isReadOnlyPartnerView =>
      HouseholdAccessPolicy.isPartnerReadOnlyLens(_activeLens);

  bool get canCreateInCurrentLens =>
      HouseholdAccessPolicy.canCreateInLens(_activeLens);

  bool get canCloseOrSnapshotInCurrentLens =>
      HouseholdAccessPolicy.canCloseOrSnapshotInLens(_activeLens);

  String get partnerReadOnlyMessage =>
      "Read-only: You cannot write on ${identity.partnerName}'s behalf. "
      'Switch to ${identity.selfName} or Household.';

  bool isOwnedByCurrentUser(String? ownerUserId) =>
      HouseholdAccessPolicy.isOwnedByUser(
        recordOwnerUserId: ownerUserId,
        currentUserId: currentUserId,
      );

  bool canEditOwnedRecord(String? ownerUserId) =>
      HouseholdAccessPolicy.canMutateOwnedRecord(
        activeLens: _activeLens,
        recordOwnerUserId: ownerUserId,
        currentUserId: currentUserId,
      );

  bool canEditTransaction(LedgerTransaction tx) =>
      canEditOwnedRecord(tx.ownerUserId);

  List<Account> get writableAccounts => snapshot.accounts
      .where(
        (a) =>
            !a.isDeleted &&
            !a.isArchived &&
            isOwnedByCurrentUser(a.ownerUserId),
      )
      .toList();

  List<Account> get ownPooledAccounts => writableAccounts
      .where((a) => a.accountType.isLiquid && a.isInCashPool)
      .toList();

  Account? get ownPoolMaster {
    final masters = snapshot.accounts
        .where(
          (a) =>
              !a.isDeleted &&
              !a.isArchived &&
              a.isPoolMaster &&
              isOwnedByCurrentUser(a.ownerUserId),
        )
        .toList();
    if (masters.isEmpty) return null;
    final me = currentUserId;
    if (me != null && me.isNotEmpty) {
      final exact = masters.where((m) => m.ownerUserId == me);
      if (exact.isNotEmpty) return exact.first;
    }
    return masters.first;
  }

  List<LoanPayable> get writableLoans => snapshot.loanPayables
      .where((l) => !l.isDeleted && isOwnedByCurrentUser(l.ownerUserId))
      .toList();

  /// Allows paying your own loan, OR a shared Household loan when in Household lens
  /// (funded strictly from your own account). Editing/deleting loans remains owner-only.
  List<LoanPayable> get payableLoansInCurrentLens => snapshot.loanPayables
      .where(
        (l) =>
            !l.isDeleted &&
            !l.isPaidOff &&
            (isOwnedByCurrentUser(l.ownerUserId) ||
                (_activeLens == HouseholdLens.household &&
                    l.visibility == RecordVisibility.shared)),
      )
      .toList();

  List<PortfolioHolding> get writableHoldings => snapshot.holdings
      .where((h) => !h.isDeleted && isOwnedByCurrentUser(h.ownerUserId))
      .toList();

  List<FixedAsset> get writableFixedAssets => snapshot.fixedAssets
      .where(
        (a) =>
            !a.isDeleted &&
            !a.isArchived &&
            isOwnedByCurrentUser(a.ownerUserId),
      )
      .toList();

  List<RecurringRule> get visibleRecurringRules =>
      NaivesLedgerEngine.filterRecurringRulesForLens(
        rules: snapshot.recurringRules,
        visibleAccountIds: {for (final a in visibleAccounts) a.id},
        lens: _activeLens,
        currentUserId: currentUserId,
      );

  List<RecurringRule> get writableRecurringRules => snapshot.recurringRules
      .where((r) => !r.isDeleted && isOwnedByCurrentUser(r.ownerUserId))
      .toList();

  void _assertCanWriteInLens() {
    if (isReadOnlyPartnerView) {
      throw StateError(partnerReadOnlyMessage);
    }
  }

  void _assertOwnsRecord(String? ownerUserId, String entityLabel) {
    _assertCanWriteInLens();
    if (!isOwnedByCurrentUser(ownerUserId)) {
      throw StateError(
        "Read-only: This $entityLabel belongs to ${identity.partnerName}.",
      );
    }
  }

  void _assertOwnsAccount(String accountId, {String role = 'account'}) {
    _assertCanWriteInLens();
    final acc = accountById(accountId);
    if (acc != null && !isOwnedByCurrentUser(acc.ownerUserId)) {
      throw StateError(
        "Read-only: Cannot use ${identity.partnerName}'s $role (${acc.name}).",
      );
    }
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
  bool get ledgerMonthOnly => _ledgerMonthOnly;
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

  /// Preferred `Main Cash Pool` master account for the current lens/user.
  /// Never falls back to partner's pool master outside `HouseholdLens.partner`.
  Account? get activePoolMaster {
    if (_activeLens != HouseholdLens.partner) return ownPoolMaster;
    final masters = visibleAccounts
        .where((a) => !a.isArchived && a.isPoolMaster)
        .toList();
    return masters.isEmpty ? null : masters.first;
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

  void _updateSyncBadge() {
    final enabled = (syncEngine.session?.hasHousehold ?? false) ||
        (_snapshot?.settings.householdSyncEnabled ?? false);
    syncBadgeNotifier.value = SyncBadgeState(
      enabled: enabled,
      pendingOps: _pendingOpsCount,
      failedOps: _failedOpsCount,
      syncing: syncEngine.state == SyncEngineState.syncing,
    );
  }

  Future<void> _refreshPendingOpsCount() async {
    try {
      _pendingOpsCount = await repository.countUnflushedOps();
      _failedOpsCount = await repository.countPendingOps(
        status: PendingOpStatus.failed,
      );
      _updateSyncBadge();
    } catch (_) {}
  }

  void _scheduleNotificationSync({bool checkAnomalies = false}) {
    if (!notifications.enabledForPlatform ||
        kIsWeb ||
        _snapshot == null ||
        _computed == null) {
      return;
    }
    _notifDebounceTimer?.cancel();
    _notifDebounceTimer = Timer(const Duration(milliseconds: 350), () {
      final snap = _snapshot;
      final comp = _computed;
      if (snap == null || comp == null) return;
      unawaited(notifications.syncSchedules(snapshot: snap, computed: comp));
      if (checkAnomalies) {
        unawaited(
          notifications.checkAndFireAnomalies(snapshot: snap, computed: comp),
        );
      }
    });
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
    _splashAutoDismiss = true;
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
    _syncThemeNotifier();
    notifyListeners();

    await notifications.init(onPayloadTap: _handleNotificationPayload);
    await notifications.syncSchedules(
      snapshot: _snapshot!,
      computed: _computed!,
    );
    _syncAutoCaptureBinding();
    await syncEngine.init();
    if (syncEngine.session?.hasHousehold == true && writableAccounts.isEmpty) {
      await ensureOwnCashPoolIfNeeded();
    }
    await _refreshPendingOpsCount();
    _syncThemeNotifier();
    notifyListeners();
  }

  void _syncThemeNotifier() {
    final dark = !_ready || settings.isSumiDark;
    if (isSumiDarkNotifier.value != dark) {
      isSumiDarkNotifier.value = dark;
    }
  }

  @override
  void dispose() {
    _notifDebounceTimer?.cancel();
    syncBadgeNotifier.dispose();
    isSumiDarkNotifier.dispose();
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
    final enabled = _snapshot!.settings.autoCaptureEnabled;
    autoCapture.attach(
      enabled: enabled,
      getCategories: () => _snapshot?.categories ?? const [],
      onAlert: (alert) async {
        await repository.ingestNotificationAlert(alert);
        await reload();
      },
    );
    if (enabled) {
      unawaited(drainQueuedAutoCaptureAlerts());
    }
  }

  /// Drains alerts buffered by the Android NotificationListenerService while Flutter was closed.
  Future<int> drainQueuedAutoCaptureAlerts() async {
    if (_snapshot == null || !_snapshot!.settings.autoCaptureEnabled) {
      return 0;
    }
    var count = 0;
    await autoCapture.drainQueuedAlerts(
      getCategories: () => _snapshot?.categories ?? const [],
      onAlert: (alert) async {
        await repository.ingestNotificationAlert(alert);
        count++;
      },
    );
    if (count > 0) {
      await reload();
    }
    return count;
  }

  void _recompute() {
    final snap = _snapshot;
    if (snap == null) return;
    final uid = currentUserId;
    final todayIso = clock.todayIso();
    _accountById = {for (final a in snap.accounts) a.id: a};
    _categoryById = {for (final c in snap.categories) c.id: c};
    _visibleAccountsCache = NaivesLedgerEngine.filterAccountsForLens(
      accounts: snap.accounts,
      lens: _activeLens,
      currentUserId: uid,
    );
    _visibleActiveAccountIdsCache = {
      for (final a in _visibleAccountsCache)
        if (!a.isArchived) a.id,
    };
    _visibleTransactionsCache = NaivesLedgerEngine.filterTransactionsForLens(
      transactions: snap.transactions,
      visibleAccountIds: _visibleActiveAccountIdsCache,
      lens: _activeLens,
      currentUserId: uid,
      accountById: _accountById,
    );
    final comp = NaivesLedgerEngine.compute(
      snapshot: snap,
      periodYm: _selectedYm,
      lens: _activeLens,
      currentUserId: uid,
      asOfDateIso: todayIso,
    );
    _computed = comp;
    final history = NaivesLedgerEngine.computeCashflowHistory(
      snapshot: snap,
      selectedYm: _selectedYm,
      lens: _activeLens,
      currentUserId: uid,
    );
    _cashflowHistory6m = history;
    _netWorthTrendFire = NaivesLedgerEngine.computeNetWorthTrend(
      snapshot: snap,
      current: comp,
      fullFamilyMode: false,
      todayIso: todayIso,
      currentUserId: uid,
      cachedHistory: history,
    );
    _netWorthTrendFamily = NaivesLedgerEngine.computeNetWorthTrend(
      snapshot: snap,
      current: comp,
      fullFamilyMode: true,
      todayIso: todayIso,
      currentUserId: uid,
      cachedHistory: history,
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
    _syncThemeNotifier();
    await _refreshPendingOpsCount();
    notifyListeners();
    _scheduleNotificationSync(checkAnomalies: checkAnomalies);
    if (scheduleRemotePush) {
      syncEngine.schedulePush();
    }
  }

  // --- HOUSEHOLD CLOUD SYNC & ONBOARDING ---
  Future<SyncRunReport> onAppResumed() async {
    final report = await syncEngine.onAppResumed();
    unawaited(drainQueuedAutoCaptureAlerts());
    await _refreshPendingOpsCount();
    notifyListeners();
    return report;
  }

  Future<SyncRunReport> syncHouseholdNow() async {
    final report = await syncEngine.syncNow(reason: 'manual_vault');
    if (syncEngine.session?.hasHousehold == true && writableAccounts.isEmpty) {
      await ensureOwnCashPoolIfNeeded();
    }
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
    if (s.hasHousehold && writableAccounts.isEmpty) {
      await ensureOwnCashPoolIfNeeded();
    }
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
    if (s.hasHousehold && writableAccounts.isEmpty) {
      await ensureOwnCashPoolIfNeeded();
    }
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
    if (s.hasHousehold && writableAccounts.isEmpty) {
      await ensureOwnCashPoolIfNeeded();
    }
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
    if (s.hasHousehold && writableAccounts.isEmpty) {
      await ensureOwnCashPoolIfNeeded();
    }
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
    _splashAutoDismiss = false;
    _showSplash = true;
    notifyListeners();
  }

  void setTab(int idx) {
    final next = idx.clamp(0, 3);
    if (_tabIndex == 1 && _cashSubIndex == 2 && next != 1) {
      unawaited(markPartnerActivitySeen());
    }
    _tabIndex = next;
    notifyListeners();
  }

  int get wealthSubIndex => _wealthSubIndex;
  bool get showFullFamilyNetWorth => _showFullFamilyNetWorth;

  void setCashSub(int idx) {
    final next = idx.clamp(0, 2);
    if (_tabIndex == 1 && _cashSubIndex == 2 && next != 2) {
      unawaited(markPartnerActivitySeen());
    }
    _cashSubIndex = next;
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
    _ledgerAuthorFilter = 'all';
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
    if (_ledgerSearch == q) return;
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

  void setLedgerMonthOnly(bool monthOnly) {
    if (_ledgerMonthOnly == monthOnly) return;
    _ledgerMonthOnly = monthOnly;
    notifyListeners();
  }

  void clearLedgerFilters() {
    final changed = _ledgerSearch.isNotEmpty ||
        _ledgerFilterAcc != 'all' ||
        _ledgerFilterType != 'all' ||
        _ledgerAuthorFilter != 'all' ||
        _ledgerFilterSourceTag != 'all';
    if (!changed) return;
    _ledgerSearch = '';
    _ledgerFilterAcc = 'all';
    _ledgerFilterType = 'all';
    _ledgerAuthorFilter = 'all';
    _ledgerFilterSourceTag = 'all';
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
    final cached = _categoryById[id];
    if (cached != null) return cached;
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
    final cached = _accountById[id];
    if (cached != null) return cached;
    for (final a in snapshot.accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  List<PendingCapture> get activePendingCaptures => snapshot.pendingCaptures
      .where((p) => p.status == PendingCaptureStatus.pending)
      .toList();

  List<RecurringRule> get unpostedRecurringForMonth => writableRecurringRules
      .where((r) => r.isActive && r.lastPostedYm != _selectedYm)
      .toList();

  void openLedgerForOverview({
    String? categoryName,
    String? txTypeFilter,
    bool monthOnly = true,
  }) {
    _ledgerSearch = categoryName ?? '';
    _ledgerFilterAcc = 'all';
    _ledgerFilterType = txTypeFilter ?? 'all';
    _ledgerAuthorFilter = 'all';
    _ledgerFilterSourceTag = 'all';
    _ledgerMonthOnly = monthOnly;
    _tabIndex = 1;
    _cashSubIndex = 2;
    notifyListeners();
  }

  void openLedgerFilteredByCategory(String categoryName) =>
      openLedgerForOverview(categoryName: categoryName, monthOnly: true);

  Future<void> setCoreMonthlyBudget(int budgetIdr) async {
    _assertCanWriteInLens();
    await updateSettings(
      settings.copyWith(coreMonthlyBudgetIdr: budgetIdr < 0 ? 0 : budgetIdr),
    );
  }

  // --- SETTINGS MUTATIONS ---
  Future<void> updateSettings(NaivesSettings next) async {
    final prev = settings;
    await repository.saveSettings(next);
    _snapshot = _snapshot!.copyWith(settings: next);

    final needsRecompute = prev.usdIdr != next.usdIdr ||
        prev.fireAnnualExpenseIdr != next.fireAnnualExpenseIdr ||
        prev.coreMonthlyBudgetIdr != next.coreMonthlyBudgetIdr ||
        prev.fireSwrBps != next.fireSwrBps ||
        prev.netWorthBasis != next.netWorthBasis ||
        prev.portfolioBenchmarkBps != next.portfolioBenchmarkBps ||
        prev.sharedPotMode != next.sharedPotMode ||
        prev.sharedPotRatioPct != next.sharedPotRatioPct ||
        prev.sharedPotMonthlyTargetIdr != next.sharedPotMonthlyTargetIdr ||
        prev.ipsTargetsJson != next.ipsTargetsJson ||
        prev.ipsInflowPlanIdr != next.ipsInflowPlanIdr ||
        prev.excludeFamilyFromFire != next.excludeFamilyFromFire ||
        prev.householdId != next.householdId ||
        prev.ownerUserId != next.ownerUserId ||
        prev.actorDisplayName != next.actorDisplayName;

    if (needsRecompute) {
      _recompute();
    }
    if (prev.autoCaptureEnabled != next.autoCaptureEnabled) {
      _syncAutoCaptureBinding();
    }
    if (prev.notificationsEnabled != next.notificationsEnabled) {
      _scheduleNotificationSync();
    }
    _updateSyncBadge();
    _syncThemeNotifier();
    notifyListeners();
    if (prev.lastSeenPartnerTxMs == next.lastSeenPartnerTxMs) {
      syncEngine.schedulePush();
    }
  }

  /// Advances the local partner-activity watermark without reload or remote push.
  Future<void> markPartnerActivitySeen() async {
    if (_snapshot == null) return;
    var maxMs = settings.lastSeenPartnerTxMs;
    for (final t in _snapshot!.transactions) {
      if (t.isDeleted) continue;
      if (isOwnedByCurrentUser(t.ownerUserId)) continue;
      if (t.updatedAtMs > maxMs) maxMs = t.updatedAtMs;
    }
    if (maxMs <= settings.lastSeenPartnerTxMs) return;
    final next = settings.copyWith(lastSeenPartnerTxMs: maxMs);
    await repository.saveSettings(next);
    _snapshot = _snapshot!.copyWith(settings: next);
    notifyListeners();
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
    _assertCanWriteInLens();
    LedgerTransaction? existing;
    for (final t in snapshot.transactions) {
      if (t.id == tx.id) {
        existing = t;
        break;
      }
    }
    if (existing != null) {
      _assertOwnsRecord(existing.ownerUserId, 'transaction');
    } else if (tx.ownerUserId != null && tx.ownerUserId!.isNotEmpty) {
      _assertOwnsRecord(tx.ownerUserId, 'transaction');
    }
    _assertOwnsAccount(tx.accountId, role: 'account');
    for (final sp in tx.splits) {
      _assertOwnsAccount(sp.accountId, role: 'split account');
    }
    if (tx.toAccountId != null &&
        tx.toAccountId!.isNotEmpty &&
        tx.txType != TxType.spouseTransfer) {
      _assertOwnsAccount(tx.toAccountId!, role: 'destination account');
    }
    _assertPeriodUnlocked(tx.txDate);
    final effectiveTx = (existing == null &&
            (tx.ownerUserId == null || tx.ownerUserId!.isEmpty) &&
            currentUserId != null &&
            currentUserId!.isNotEmpty)
        ? tx.copyWith(ownerUserId: currentUserId)
        : tx;
    await repository.upsertTransaction(effectiveTx);

    // ACID-safe in-memory patch avoids 14-table reload after every Quick Record save.
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final actorName = effectiveActorName;
    final stampedSplits = effectiveTx.splits
        .map(
          (sp) => sp.copyWith(
            householdId: sp.householdId ??
                effectiveTx.householdId ??
                repository.householdId,
            ownerUserId:
                sp.ownerUserId ?? effectiveTx.ownerUserId ?? currentUserId,
            createdByUserId:
                sp.createdByUserId ?? existing?.createdByUserId ?? currentUserId,
            createdByName: sp.createdByName.isNotEmpty
                ? sp.createdByName
                : ((existing != null && existing.createdByName.isNotEmpty)
                    ? existing.createdByName
                    : (effectiveTx.createdByName.isNotEmpty
                        ? effectiveTx.createdByName
                        : actorName)),
            updatedByUserId: currentUserId,
            updatedByName: actorName,
            updatedAtMs: nowMs,
            clearDeletedAtMs: true,
          ),
        )
        .toList();
    final patchedTx = effectiveTx.copyWith(
      householdId: effectiveTx.householdId ?? repository.householdId,
      ownerUserId: effectiveTx.ownerUserId ?? currentUserId,
      createdByUserId: existing?.createdByUserId ?? currentUserId,
      createdByName: (existing != null && existing.createdByName.isNotEmpty)
          ? existing.createdByName
          : (effectiveTx.createdByName.isNotEmpty
              ? effectiveTx.createdByName
              : actorName),
      updatedByUserId: currentUserId,
      updatedByName: actorName,
      updatedAtMs: nowMs,
      clearDeletedAtMs: true,
      splits: stampedSplits,
    );
    final nextTxs = List<LedgerTransaction>.of(_snapshot!.transactions);
    final existingIdx = nextTxs.indexWhere((t) => t.id == patchedTx.id);
    if (existingIdx >= 0) {
      nextTxs[existingIdx] = patchedTx;
    } else {
      nextTxs.add(patchedTx);
    }
    nextTxs.sort((a, b) {
      final byDate = b.txDate.compareTo(a.txDate);
      if (byDate != 0) return byDate;
      final byCreated = b.createdAt.compareTo(a.createdAt);
      if (byCreated != 0) return byCreated;
      return b.updatedAtMs.compareTo(a.updatedAtMs);
    });
    _snapshot = _snapshot!.copyWith(transactions: nextTxs);
    _recompute();
    await _refreshPendingOpsCount();
    notifyListeners();
    _scheduleNotificationSync(checkAnomalies: true);
    syncEngine.schedulePush();
  }

  Future<void> deleteTransaction(LedgerTransaction tx) async {
    _assertOwnsRecord(tx.ownerUserId, 'transaction');
    _assertPeriodUnlocked(tx.txDate);
    await repository.deleteTransaction(tx.id);
    final nextTxs = _snapshot!.transactions
        .where((t) => t.id != tx.id)
        .toList(growable: false);
    _snapshot = _snapshot!.copyWith(transactions: nextTxs);
    _recompute();
    await _refreshPendingOpsCount();
    notifyListeners();
    _scheduleNotificationSync();
    syncEngine.schedulePush();
  }

  // --- ACCOUNTS CRUD ---
  Future<void> saveAccount(Account account) async {
    _assertCanWriteInLens();
    final existing = accountById(account.id);
    if (existing != null) {
      _assertOwnsRecord(existing.ownerUserId, 'account');
    } else if (account.ownerUserId != null && account.ownerUserId!.isNotEmpty) {
      _assertOwnsRecord(account.ownerUserId, 'account');
    }
    final effectiveAcc = (existing == null &&
            (account.ownerUserId == null || account.ownerUserId!.isEmpty) &&
            currentUserId != null &&
            currentUserId!.isNotEmpty)
        ? account.copyWith(ownerUserId: currentUserId)
        : account;
    await repository.upsertAccount(effectiveAcc);
    await reload();
  }

  Future<bool> deleteAccountIfUnlinked(String accountId) async {
    _assertOwnsAccount(accountId, role: 'account');
    final ok = await repository.deleteAccountIfUnlinked(accountId);
    if (ok) await reload();
    return ok;
  }

  Future<void> archiveAccount(String accountId, {bool archived = true}) async {
    _assertOwnsAccount(accountId, role: 'account');
    await repository.archiveAccount(accountId, archived: archived);
    await reload();
  }

  // --- CATEGORIES & RECURRING CRUD ---
  Future<void> saveCategory(CategoryItem category) async {
    _assertCanWriteInLens();
    await repository.upsertCategory(category);
    await reload();
  }

  Future<bool> deleteCategoryIfUnused(String categoryId) async {
    _assertCanWriteInLens();
    final ok = await repository.deleteCategoryIfUnused(categoryId);
    if (ok) await reload();
    return ok;
  }

  Future<void> saveRecurringRule(RecurringRule rule) async {
    _assertCanWriteInLens();
    RecurringRule? existing;
    for (final r in snapshot.recurringRules) {
      if (r.id == rule.id) {
        existing = r;
        break;
      }
    }
    if (existing != null) {
      _assertOwnsRecord(existing.ownerUserId, 'recurring rule');
    } else if (rule.ownerUserId != null && rule.ownerUserId!.isNotEmpty) {
      _assertOwnsRecord(rule.ownerUserId, 'recurring rule');
    }
    _assertOwnsAccount(rule.accountId, role: 'account');
    if (rule.toAccountId != null &&
        rule.toAccountId!.isNotEmpty &&
        rule.txType != TxType.spouseTransfer) {
      _assertOwnsAccount(rule.toAccountId!, role: 'destination account');
    }
    final effectiveRule = (existing == null &&
            (rule.ownerUserId == null || rule.ownerUserId!.isEmpty) &&
            currentUserId != null &&
            currentUserId!.isNotEmpty)
        ? rule.copyWith(ownerUserId: currentUserId)
        : rule;
    await repository.upsertRecurringRule(effectiveRule);
    await reload();
  }

  Future<void> deleteRecurringRule(String ruleId) async {
    _assertCanWriteInLens();
    for (final r in snapshot.recurringRules) {
      if (r.id == ruleId) {
        _assertOwnsRecord(r.ownerUserId, 'recurring rule');
        break;
      }
    }
    await repository.deleteRecurringRule(ruleId);
    await reload();
  }

  Future<List<LedgerTransaction>> postAllDueRecurring() async {
    _assertCanWriteInLens();
    _assertPeriodUnlocked(_selectedYm);
    final dueOwnIds = writableRecurringRules
        .where((r) => r.isActive && r.lastPostedYm != _selectedYm)
        .where((r) {
          final acc = accountById(r.accountId);
          return acc == null || isOwnedByCurrentUser(acc.ownerUserId);
        })
        .map((r) => r.id)
        .toSet();
    if (dueOwnIds.isEmpty) return const [];
    final posted = await repository.postDueRecurringRules(
      _selectedYm,
      onlyRuleIds: dueOwnIds,
    );
    if (posted.isNotEmpty) {
      await reload(checkAnomalies: true);
    }
    return posted;
  }

  // --- ATOMIC CICILAN CRUD ---
  Future<void> saveCicilan(CicilanPlan plan) async {
    _assertCanWriteInLens();
    CicilanPlan? existing;
    for (final c in snapshot.cicilanPlans) {
      if (c.id == plan.id) {
        existing = c;
        break;
      }
    }
    if (existing != null) {
      _assertOwnsRecord(existing.ownerUserId, 'cicilan plan');
    } else if (plan.ownerUserId != null && plan.ownerUserId!.isNotEmpty) {
      _assertOwnsRecord(plan.ownerUserId, 'cicilan plan');
    }
    _assertOwnsAccount(plan.ccAccountId, role: 'credit card');
    final effectivePlan = (existing == null &&
            (plan.ownerUserId == null || plan.ownerUserId!.isEmpty) &&
            currentUserId != null &&
            currentUserId!.isNotEmpty)
        ? plan.copyWith(ownerUserId: currentUserId)
        : plan;
    await repository.upsertCicilan(effectivePlan);
    await reload();
  }

  Future<void> deleteCicilan(String planId) async {
    _assertCanWriteInLens();
    for (final c in snapshot.cicilanPlans) {
      if (c.id == planId) {
        _assertOwnsRecord(c.ownerUserId, 'cicilan plan');
        _assertOwnsAccount(c.ccAccountId, role: 'credit card');
        break;
      }
    }
    await repository.deleteCicilan(planId);
    await reload();
  }

  Future<LedgerTransaction?> postCicilan(String planId) async {
    _assertCanWriteInLens();
    for (final c in snapshot.cicilanPlans) {
      if (c.id == planId) {
        _assertOwnsRecord(c.ownerUserId, 'cicilan plan');
        _assertOwnsAccount(c.ccAccountId, role: 'credit card');
        break;
      }
    }
    final tx = await repository.postCicilanInstallment(cicilanId: planId);
    await reload(checkAnomalies: true);
    return tx;
  }

  Future<LedgerTransaction?> undoCicilan(String planId) async {
    _assertCanWriteInLens();
    for (final c in snapshot.cicilanPlans) {
      if (c.id == planId) {
        _assertOwnsRecord(c.ownerUserId, 'cicilan plan');
        _assertOwnsAccount(c.ccAccountId, role: 'credit card');
        break;
      }
    }
    final removed = await repository.undoCicilanInstallment(planId);
    await reload();
    return removed;
  }

  Future<LedgerTransaction?> earlyPayoffCicilan(String planId) async {
    _assertCanWriteInLens();
    for (final c in snapshot.cicilanPlans) {
      if (c.id == planId) {
        _assertOwnsRecord(c.ownerUserId, 'cicilan plan');
        _assertOwnsAccount(c.ccAccountId, role: 'credit card');
        break;
      }
    }
    final tx = await repository.earlyPayoffCicilan(planId);
    await reload();
    return tx;
  }

  // --- PORTFOLIO HOLDINGS & ACTIVITIES CRUD ---
  Future<void> saveHolding(PortfolioHolding holding) async {
    _assertCanWriteInLens();
    PortfolioHolding? existing;
    for (final h in snapshot.holdings) {
      if (h.id == holding.id) {
        existing = h;
        break;
      }
    }
    if (existing != null) {
      _assertOwnsRecord(existing.ownerUserId, 'holding');
    } else if (holding.ownerUserId != null && holding.ownerUserId!.isNotEmpty) {
      _assertOwnsRecord(holding.ownerUserId, 'holding');
    }
    final effectiveHolding = (existing == null &&
            (holding.ownerUserId == null || holding.ownerUserId!.isEmpty) &&
            currentUserId != null &&
            currentUserId!.isNotEmpty)
        ? holding.copyWith(ownerUserId: currentUserId)
        : holding;
    await repository.upsertHolding(effectiveHolding);
    await reload();
  }

  Future<void> deleteHolding(String holdingId) async {
    _assertCanWriteInLens();
    for (final h in snapshot.holdings) {
      if (h.id == holdingId) {
        _assertOwnsRecord(h.ownerUserId, 'holding');
        break;
      }
    }
    await repository.deleteHolding(holdingId);
    await reload();
  }

  List<Account> get visibleRdnAccounts => visibleAccounts
      .where((a) => !a.isArchived && a.accountType == AccountType.rdn)
      .toList();

  List<Account> get writableRdnAccounts => writableAccounts
      .where((a) => a.accountType == AccountType.rdn)
      .toList();

  Future<PortfolioActivity> addPortfolioActivity(
    PortfolioActivity activity, {
    bool syncRdnCash = false,
    String? rdnAccountId,
  }) async {
    _assertCanWriteInLens();
    for (final h in snapshot.holdings) {
      if (h.id == activity.holdingId) {
        _assertOwnsRecord(h.ownerUserId, 'holding');
        break;
      }
    }
    if (syncRdnCash) {
      if (rdnAccountId != null && rdnAccountId.isNotEmpty) {
        _assertOwnsAccount(rdnAccountId, role: 'RDN account');
      }
      _assertPeriodUnlocked(activity.activityDate);
    }
    final effectiveAct =
        ((activity.ownerUserId == null || activity.ownerUserId!.isEmpty) &&
                currentUserId != null &&
                currentUserId!.isNotEmpty)
            ? activity.copyWith(ownerUserId: currentUserId)
            : activity;
    final saved = await repository.recordPortfolioActivityAndUpdateHolding(
      activity: effectiveAct,
      liveUsdIdr: settings.usdIdr,
      syncRdnCash: syncRdnCash,
      rdnAccountId: rdnAccountId,
    );
    await reload();
    return saved;
  }

  Future<void> deletePortfolioActivityAndReplay(String activityId) async {
    _assertCanWriteInLens();
    for (final a in snapshot.activities) {
      if (a.id == activityId) {
        _assertOwnsRecord(a.ownerUserId, 'portfolio activity');
        for (final h in snapshot.holdings) {
          if (h.id == a.holdingId) {
            _assertOwnsRecord(h.ownerUserId, 'holding');
            break;
          }
        }
        break;
      }
    }
    await repository.deletePortfolioActivityAndReplay(
      activityId: activityId,
      liveUsdIdr: settings.usdIdr,
    );
    await reload();
  }

  Future<int> batchUpdateHoldingPrices(
    Map<String, double> pricesByHoldingId,
  ) async {
    _assertCanWriteInLens();
    for (final hId in pricesByHoldingId.keys) {
      for (final h in snapshot.holdings) {
        if (h.id == hId) {
          _assertOwnsRecord(h.ownerUserId, 'holding');
          break;
        }
      }
    }
    final count = await repository.batchUpdateHoldingPrices(
      pricesByHoldingId: pricesByHoldingId,
      asOfDateIso: clock.todayIso(),
    );
    await reload();
    return count;
  }

  // --- v5.1 POOLED CASH, FIXED ASSETS, LOAN PAYABLES & SAVINGS GOALS ---
  Future<Account> ensureMainCashPoolAccount() async {
    _assertCanWriteInLens();
    final pool = await repository.ensureMainCashPoolAccount(
      userKey: currentUserId ?? identity.selfName,
      ownerUserId: currentUserId,
    );
    await reload();
    return pool;
  }

  /// Auto-provisions a personal `Main Cash Pool` for a signed-in spouse who has
  /// zero own active accounts (e.g. second household member joining after the
  /// first member adopted all default banks). Idempotent and safe to call on
  /// household sync or right before opening Quick Record.
  Future<Account?> ensureOwnCashPoolIfNeeded() async {
    if (isReadOnlyPartnerView || _autoProvisioningPool) return null;
    final uid = currentUserId;
    if (uid == null || uid.isEmpty) return null;
    if (writableAccounts.isNotEmpty) return ownPoolMaster;
    _autoProvisioningPool = true;
    try {
      final pool = await repository.ensureMainCashPoolAccount(
        userKey: uid,
        ownerUserId: uid,
      );
      await reload();
      return pool;
    } finally {
      _autoProvisioningPool = false;
    }
  }

  Future<void> saveFixedAsset(FixedAsset asset) async {
    _assertCanWriteInLens();
    FixedAsset? existing;
    for (final a in snapshot.fixedAssets) {
      if (a.id == asset.id) {
        existing = a;
        break;
      }
    }
    if (existing != null) {
      _assertOwnsRecord(existing.ownerUserId, 'fixed asset');
    } else if (asset.ownerUserId != null && asset.ownerUserId!.isNotEmpty) {
      _assertOwnsRecord(asset.ownerUserId, 'fixed asset');
    }
    final effectiveAsset = (existing == null &&
            (asset.ownerUserId == null || asset.ownerUserId!.isEmpty) &&
            currentUserId != null &&
            currentUserId!.isNotEmpty)
        ? asset.copyWith(ownerUserId: currentUserId)
        : asset;
    await repository.upsertFixedAsset(effectiveAsset);
    await reload();
  }

  Future<void> deleteFixedAsset(String assetId) async {
    _assertCanWriteInLens();
    for (final a in snapshot.fixedAssets) {
      if (a.id == assetId) {
        _assertOwnsRecord(a.ownerUserId, 'fixed asset');
        break;
      }
    }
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
    _assertCanWriteInLens();
    if (paymentAccountId != null && paymentAccountId.isNotEmpty) {
      _assertOwnsAccount(paymentAccountId, role: 'payment account');
    }
    if (mode != FixedAssetAcquisitionMode.alreadyOwned) {
      _assertPeriodUnlocked(asset.purchaseDate);
    }
    final effectiveAsset =
        ((asset.ownerUserId == null || asset.ownerUserId!.isEmpty) &&
                currentUserId != null &&
                currentUserId!.isNotEmpty)
            ? asset.copyWith(ownerUserId: currentUserId)
            : asset;
    final effectiveLoan = loan == null
        ? null
        : (((loan.ownerUserId == null || loan.ownerUserId!.isEmpty) &&
                currentUserId != null &&
                currentUserId!.isNotEmpty)
            ? loan.copyWith(ownerUserId: currentUserId)
            : loan);
    final result = await repository.createFixedAssetWithAcquisition(
      asset: effectiveAsset,
      mode: mode,
      paymentAccountId: paymentAccountId,
      paymentSourceTag: paymentSourceTag,
      loan: effectiveLoan,
      downPaymentIdr: downPaymentIdr,
    );
    await reload();
    return result;
  }

  Future<void> saveLoanPayable(LoanPayable loan) async {
    _assertCanWriteInLens();
    LoanPayable? existing;
    for (final l in snapshot.loanPayables) {
      if (l.id == loan.id) {
        existing = l;
        break;
      }
    }
    if (existing != null) {
      _assertOwnsRecord(existing.ownerUserId, 'loan');
    } else if (loan.ownerUserId != null && loan.ownerUserId!.isNotEmpty) {
      _assertOwnsRecord(loan.ownerUserId, 'loan');
    }
    if (loan.linkedAssetId != null && loan.linkedAssetId!.isNotEmpty) {
      for (final a in snapshot.fixedAssets) {
        if (a.id == loan.linkedAssetId) {
          _assertOwnsRecord(a.ownerUserId, 'linked asset');
          break;
        }
      }
    }
    final effectiveLoan = (existing == null &&
            (loan.ownerUserId == null || loan.ownerUserId!.isEmpty) &&
            currentUserId != null &&
            currentUserId!.isNotEmpty)
        ? loan.copyWith(ownerUserId: currentUserId)
        : loan;
    await repository.upsertLoanPayable(effectiveLoan);
    await reload();
  }

  Future<void> deleteLoanPayable(String loanId) async {
    _assertCanWriteInLens();
    for (final l in snapshot.loanPayables) {
      if (l.id == loanId) {
        _assertOwnsRecord(l.ownerUserId, 'loan');
        break;
      }
    }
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
    _assertCanWriteInLens();
    _assertOwnsAccount(fromAccountId, role: 'account');
    for (final l in snapshot.loanPayables) {
      if (l.id == loanId) {
        final allowedSharedPay = _activeLens == HouseholdLens.household &&
            l.visibility == RecordVisibility.shared;
        if (!isOwnedByCurrentUser(l.ownerUserId) && !allowedSharedPay) {
          throw StateError(
            "Read-only: This loan belongs to ${identity.partnerName}.",
          );
        }
        break;
      }
    }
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
    _assertCanWriteInLens();
    SavingsGoal? existing;
    for (final g in snapshot.savingsGoals) {
      if (g.id == goal.id) {
        existing = g;
        break;
      }
    }
    if (existing != null) {
      _assertOwnsRecord(existing.ownerUserId, 'savings goal');
    } else if (goal.ownerUserId != null && goal.ownerUserId!.isNotEmpty) {
      _assertOwnsRecord(goal.ownerUserId, 'savings goal');
    }
    final effectiveGoal = (existing == null &&
            (goal.ownerUserId == null || goal.ownerUserId!.isEmpty) &&
            currentUserId != null &&
            currentUserId!.isNotEmpty)
        ? goal.copyWith(ownerUserId: currentUserId)
        : goal;
    await repository.upsertSavingsGoal(effectiveGoal);
    await reload();
  }

  Future<void> deleteSavingsGoal(String goalId) async {
    _assertCanWriteInLens();
    for (final g in snapshot.savingsGoals) {
      if (g.id == goalId) {
        _assertOwnsRecord(g.ownerUserId, 'savings goal');
        break;
      }
    }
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
    _assertOwnsAccount(accountId, role: 'account');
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
    _assertOwnsRecord(account.ownerUserId, 'account');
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
    _assertOwnsRecord(poolMaster.ownerUserId, 'cash pool');
    _assertPeriodUnlocked(clock.todayIso());
    final ownIds = {for (final a in ownPooledAccounts) a.id};
    final filteredActuals = <String, int>{
      for (final entry in actualBalancesByAccountId.entries)
        if (ownIds.contains(entry.key)) entry.key: entry.value,
    };
    final ownBookTotal = ownPooledAccounts.fold<int>(
      0,
      (sum, a) => sum + (computed.positions[a.id]?.balanceIdr ?? 0),
    );
    final adj = await repository.recordPoolCheckpoint(
      poolMaster: poolMaster,
      bookTotalPoolIdr: ownBookTotal,
      actualTotalPoolIdr: actualTotalPoolIdr,
      actualBalancesByAccountId: filteredActuals,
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
    _assertOwnsAccount(accountId, role: 'account');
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
    _assertCanWriteInLens();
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
    _assertCanWriteInLens();
    final tx = await repository.approvePendingCapture(id);
    await reload(checkAnomalies: true);
    return tx;
  }

  Future<void> dismissPendingCapture(String id) async {
    _assertCanWriteInLens();
    await repository.dismissPendingCapture(id);
    await reload();
  }

  Future<void> undoApprovePendingCapture({
    required String captureId,
    required String txId,
  }) async {
    _assertCanWriteInLens();
    await repository.deleteTransaction(txId);
    await repository.restorePendingCapture(captureId);
    await reload();
  }

  // --- MONTHLY CLOSING & SNAPSHOT (Always computed on Household lens!) ---
  Future<MonthlyClosing> closeAndLockCurrentMonth() async {
    _assertCanWriteInLens();
    final c = NaivesLedgerEngine.compute(
      snapshot: snapshot,
      periodYm: _selectedYm,
      lens: HouseholdLens.household,
      currentUserId: currentUserId,
      asOfDateIso: clock.todayIso(),
    );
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
    _assertCanWriteInLens();
    final c = NaivesLedgerEngine.compute(
      snapshot: snapshot,
      periodYm: _selectedYm,
      lens: HouseholdLens.household,
      currentUserId: currentUserId,
      asOfDateIso: clock.todayIso(),
    );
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
    _assertCanWriteInLens();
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
