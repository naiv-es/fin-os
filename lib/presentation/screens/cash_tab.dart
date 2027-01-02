import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/ledger_engine.dart';
import '../../domain/models.dart';
import '../../domain/uuid_v7.dart';
import '../../domain/wib_clock.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/household_lens_switcher.dart';
import '../widgets/kakeibo_pickers.dart';
import 'crud_sheets.dart';
import 'loan_crud_sheet.dart';
import 'pool_checkpoint_sheet.dart';
import 'quick_record_sheet.dart';
import 'reconcile_sheet.dart';

/// Tab 2: Cashflow & Cards — Hero Contra-Liquidity Cash Pool, Collapsible Source Breakdown,
/// Protected Reserves & RDN, Credit Cards (Reconcile & Pay Bill), Active Loans & Payables,
/// Atomic Cicilan, and searchable/filterable Ledger.
class CashTab extends StatefulWidget {
  const CashTab({
    super.key,
    required this.store,
    required this.onToast,
    required this.onOpenQuickRecord,
    this.scrollController,
    this.onRefresh,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final void Function({
    TxType presetType,
    LedgerTransaction? editing,
    String? targetCcId,
    String? targetLoanId,
  }) onOpenQuickRecord;
  final ScrollController? scrollController;
  final Future<void> Function()? onRefresh;

  @override
  State<CashTab> createState() => _CashTabState();
}

class _CashTabState extends State<CashTab> {
  bool _sourceExpanded = false;
  bool _archivedExpanded = false;
  bool _ledgerFiltersExpanded = false;
  late final TextEditingController _ledgerSearchCtrl;

  @override
  void initState() {
    super.initState();
    _ledgerSearchCtrl = TextEditingController(text: widget.store.ledgerSearch);
  }

  @override
  void dispose() {
    _ledgerSearchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    if (_ledgerSearchCtrl.text != store.ledgerSearch) {
      _ledgerSearchCtrl.value = TextEditingValue(
        text: store.ledgerSearch,
        selection: TextSelection.collapsed(offset: store.ledgerSearch.length),
      );
    }
    final onToast = widget.onToast;
    final onOpenQuickRecord = widget.onOpenQuickRecord;
    final c = NaivesColors.of(context);
    final comp = store.computed;
    final masked = store.settings.privacyMode;
    final activeAccounts =
        store.visibleAccounts.where((a) => !a.isArchived).toList();
    final archivedAccounts = store.visibleArchivedAccounts;
    final pooledAccs = store.visiblePooledAccounts;
    final reserveAccs = store.visibleReserveAccounts;
    final ccAccs =
        activeAccounts.where((a) => a.accountType == AccountType.cc).toList();
    final ccUsedTotal = ccAccs.fold<int>(
      0,
      (s, a) => s + (comp.positions[a.id]?.balanceIdr ?? 0),
    );
    final transitAccs = activeAccounts
        .where((a) =>
            a.accountType == AccountType.clearing ||
            a.accountType == AccountType.rdn)
        .toList();
    final visibleLoans = store.visibleLoanPayables;
    final assetById = {for (final a in store.visibleFixedAssets) a.id: a};
    final totalLoansRemaining = visibleLoans.fold<int>(
      0,
      (sum, l) => sum + (comp.loanPositions[l.id]?.remainingPrincipalIdr ?? 0),
    );

    final scrollView = CustomScrollView(
      controller: widget.scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      key: PageStorageKey('cash_scroll_${store.cashSubIndex}'),
      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Cashflow & Cards',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.display(
                          context,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!store.isReadOnlyPartnerView)
                      TextButton(
                        onPressed: () {
                          if (store.cashSubIndex == 1) {
                            showCicilanCrudSheet(
                              context,
                              store: store,
                              onToast: onToast,
                            );
                          } else {
                            showAccountCrudSheet(
                              context,
                              store: store,
                              onToast: onToast,
                            );
                          }
                        },
                        child: Text(
                          store.cashSubIndex == 1 ? '+ Cicilan' : '+ Account',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: c.sage,
                          ),
                        ),
                      ),
                  ],
                ),
                if (store.isReadOnlyPartnerView) ...[
                  const SizedBox(height: 8),
                  PartnerReadOnlyBanner(
                    partnerName: store.identity.partnerName,
                    selfName: store.identity.selfName,
                    onSwitchToMe: () => store.setLens(HouseholdLens.me),
                    onSwitchToHousehold: () =>
                        store.setLens(HouseholdLens.household),
                  ),
                ] else
                  const SizedBox(height: 8),
                NaivesSegmentBar(
                  labels: const ['Cash & Bills', 'Cicilan', 'Ledger'],
                  selectedIndex: store.cashSubIndex,
                  onChanged: store.setCashSub,
                ),
              ],
            ),
          ),
        ),

          if (store.cashSubIndex == 2)
            ..._buildLedgerSlivers(
              context,
              store: store,
              onToast: onToast,
              searchController: _ledgerSearchCtrl,
              filtersExpanded: _ledgerFiltersExpanded,
              onToggleFilters: () => setState(
                () => _ledgerFiltersExpanded = !_ledgerFiltersExpanded,
              ),
              onEditTx: (tx) => store.canEditTransaction(tx)
                  ? onOpenQuickRecord(
                      presetType: tx.txType,
                      editing: tx,
                    )
                  : onToast(store.partnerReadOnlyMessage),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(15, 0, 15, 100),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (store.cashSubIndex == 0) ...[
            // Hero Contra-Liquidity Card: Cash Pool − Short-Term Bills = Net Free Spend Pool
            NaivesSemanticCard(
              stripColor:
                  comp.netFreePoolCashIdr >= 0 ? c.sage : c.vermilion,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'NET FREE SPEND POOL',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: c.ink2,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      if (store.activePoolMaster != null)
                        NaivesPill(
                          text: '💧 Pool Active',
                          color: c.sage,
                          background: c.sageBg,
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      IdrFormatters.formatRp(
                        comp.netFreePoolCashIdr,
                        masked: masked,
                      ),
                      style: NaivesTypography.money(
                        context,
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        color: comp.netFreePoolCashIdr >= 0
                            ? c.ink
                            : c.vermilion,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Divider(height: 1, color: c.border),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Cash Pool (${pooledAccs.length})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, color: c.ink2),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                IdrFormatters.formatRp(
                                  comp.pooledCashIdr,
                                  masked: masked,
                                ),
                                style: NaivesTypography.money(
                                  context,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: c.sage,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          '−',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.ink3,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'Short-Term Bills',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, color: c.ink2),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                IdrFormatters.formatRp(
                                  comp.shortTermDebtIdr,
                                  masked: masked,
                                ),
                                style: NaivesTypography.money(
                                  context,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: comp.shortTermDebtIdr > 0
                                      ? c.vermilion
                                      : c.ink2,
                                ),
                              ),
                            ),
                            if (comp.shortTermDebtIdr != 0) ...[
                              const SizedBox(height: 1),
                              Text(
                                comp.shortTermPersonalPayablesIdr > 0 &&
                                        ccUsedTotal != 0
                                    ? 'CC ${IdrFormatters.formatCompactRp(ccUsedTotal, masked: masked)} • ST ${IdrFormatters.formatCompactRp(comp.shortTermPersonalPayablesIdr, masked: masked)}'
                                    : (comp.shortTermPersonalPayablesIdr > 0
                                        ? 'ST Loans ${IdrFormatters.formatCompactRp(comp.shortTermPersonalPayablesIdr, masked: masked)}'
                                        : 'Credit Cards'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 9.5, color: c.ink3),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (comp.reserveCashIdr > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Protected reserves: ${IdrFormatters.formatRp(comp.reserveCashIdr, masked: masked)} • Total Net Liquid: ${IdrFormatters.formatRp(comp.netLiquidIdr, masked: masked)}',
                      style: NaivesTypography.money(
                        context,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: c.indigo,
                      ),
                    ),
                  ],
                  if (!store.isReadOnlyPartnerView) ...[
                    const SizedBox(height: 11),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (store.ownPoolMaster == null)
                          _SmallChipBtn(
                            label: '+ Pool Setup',
                            accent: c.sage,
                            onTap: () async {
                              final pool =
                                  await store.ensureMainCashPoolAccount();
                              onToast(
                                'Created ${pool.name} for fast daily logging',
                              );
                            },
                          ),
                        _SmallChipBtn(
                          label: '30s Pool Checkpoint',
                          accent: c.indigo,
                          onTap: () => showPoolCheckpointSheet(
                            context,
                            store: store,
                            onToast: onToast,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Collapsible Source Breakdown (collapsed by default)
            KakeiboPaperSheet(
              children: [
                InkWell(
                  onTap: () =>
                      setState(() => _sourceExpanded = !_sourceExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        const Text('💧', style: TextStyle(fontSize: 15)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Source Breakdown (${pooledAccs.length} pooled)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.ink,
                                ),
                              ),
                              Text(
                                _sourceExpanded
                                    ? 'Tap to collapse source accounts'
                                    : 'Tap to inspect or reconcile individual banks',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10, color: c.ink2),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          IdrFormatters.formatCompactRp(
                            comp.pooledCashIdr,
                            masked: masked,
                          ),
                          style: NaivesTypography.money(
                            context,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: c.sage,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          _sourceExpanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: c.ink2,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_sourceExpanded)
                  for (final a in pooledAccs)
                    _buildLiquidAccountRow(
                      context,
                      store: store,
                      account: a,
                      balanceIdr: comp.positions[a.id]?.balanceIdr ?? 0,
                      masked: masked,
                      onToast: onToast,
                    ),
              ],
            ),

            if (reserveAccs.isNotEmpty) ...[
              const SizedBox(height: 12),
              _SectionEyebrow(
                'PROTECTED RESERVES (${IdrFormatters.formatCompactRp(comp.reserveCashIdr, masked: masked)})',
              ),
              const SizedBox(height: 7),
              KakeiboPaperSheet(
                children: [
                  for (final a in reserveAccs)
                    _buildLiquidAccountRow(
                      context,
                      store: store,
                      account: a,
                      balanceIdr: comp.positions[a.id]?.balanceIdr ?? 0,
                      masked: masked,
                      onToast: onToast,
                      isReserve: true,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),

            const SizedBox(height: 6),
            _SectionEyebrow(
              'CREDIT CARDS (${IdrFormatters.formatCompactRp(ccAccs.fold<int>(0, (s, a) => s + (comp.positions[a.id]?.balanceIdr ?? 0)), masked: masked)} USED)',
            ),
            const SizedBox(height: 8),
            ...ccAccs.map((a) {
              final p = comp.positions[a.id]!;
              final canEdit = store.canEditOwnedRecord(a.ownerUserId);
              final ownerName = store.resolveAuthorName(
                createdByName: a.createdByName,
                createdByUserId: a.createdByUserId,
                ownerUserId: a.ownerUserId,
              );
              final barColor = p.utilizationPct >= 60
                  ? c.vermilion
                  : p.utilizationPct >= 30
                      ? c.ochre
                      : c.sage;
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: NaivesSemanticCard(
                  stripColor: c.vermilion,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => canEdit
                                  ? showAccountCrudSheet(
                                      context,
                                      store: store,
                                      onToast: onToast,
                                      editing: a,
                                    )
                                  : onToast(store.partnerReadOnlyMessage),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          a.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: c.ink,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        canEdit
                                            ? Icons.edit_outlined
                                            : Icons.lock_outline_rounded,
                                        size: 13,
                                        color: canEdit ? c.ink2 : c.sakura,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 3,
                                    children: [
                                      if (a.statementDay != null)
                                        NaivesPill(
                                          text: 'Stmt ${a.statementDay}',
                                        ),
                                      if (a.statementDay != null &&
                                          p.isStatementOverdue)
                                        NaivesPill(
                                          text: 'OVERDUE',
                                          color: c.vermilion,
                                          background: c.vermilionBg,
                                        )
                                      else if (a.statementDay != null &&
                                          p.billedDueIdr > 0 &&
                                          p.currentDueDateIso != null)
                                        NaivesPill(
                                          text:
                                              'Due ${_formatShortIsoDate(p.currentDueDateIso!)}',
                                          color: c.ochre,
                                          background: c.ochreBg,
                                        )
                                      else if (a.statementDay != null &&
                                          p.billedDueIdr == 0 &&
                                          (p.unbilledCycleIdr > 0 ||
                                              p.cicilanRemainingIdr > 0))
                                        NaivesPill(
                                          text: 'Stmt Paid ✓',
                                          color: c.sage,
                                          background: c.sageBg,
                                        )
                                      else if (a.dueDay != null)
                                        NaivesPill(
                                          text: 'Due ${a.dueDay}',
                                          color: c.ochre,
                                          background: c.ochreBg,
                                        ),
                                      if (!canEdit && ownerName.isNotEmpty)
                                        NaivesPill(
                                          text: 'View only • $ownerName',
                                          color: c.sakura,
                                          background: c.sakuraBg,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (canEdit) ...[
                            const SizedBox(width: 6),
                            _SmallChipBtn(
                              label: 'Check',
                              onTap: () => showReconcileSheet(
                                context,
                                store: store,
                                accountId: a.id,
                                onToast: onToast,
                              ),
                            ),
                            const SizedBox(width: 5),
                            _SmallChipBtn(
                              label: 'Pay Bill',
                              accent: c.sage,
                              onTap: () => onOpenQuickRecord(
                                presetType: TxType.ccPayment,
                                targetCcId: a.id,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'Used ${IdrFormatters.formatCompactRp(p.balanceIdr, masked: masked)} (${p.utilizationPct}%)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NaivesTheme.tabular(
                                context,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: c.vermilion,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Avail ${IdrFormatters.formatCompactRp(p.availableLimitIdr, masked: masked)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NaivesTheme.tabular(
                                context,
                                fontSize: 11,
                                color: c.ink2,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: (p.utilizationPct / 100.0).clamp(0.0, 1.0),
                          minHeight: 7,
                          backgroundColor: c.elevated,
                          color: barColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (a.statementDay != null) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                p.billedDueIdr > 0
                                    ? 'Billed due: ${IdrFormatters.formatRp(p.billedDueIdr, masked: masked)}'
                                    : 'Billed due: ${masked ? 'Rp •••' : 'Rp 0 (Paid)'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTheme.tabular(
                                  context,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.isStatementOverdue
                                      ? c.vermilion
                                      : (p.billedDueIdr > 0 ? c.ochre : c.sage),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                p.nextStatementDateIso != null
                                    ? 'Unbilled: ${IdrFormatters.formatCompactRp(p.unbilledCycleIdr, masked: masked)} (Cut ${_formatShortIsoDate(p.nextStatementDateIso!)})'
                                    : 'Unbilled: ${IdrFormatters.formatCompactRp(p.unbilledCycleIdr, masked: masked)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTheme.tabular(
                                  context,
                                  fontSize: 10,
                                  color: c.ink2,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (p.cicilanRemainingIdr > 0) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Unbilled cicilan: ${IdrFormatters.formatRp(p.cicilanRemainingIdr, masked: masked)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NaivesTheme.tabular(
                              context,
                              fontSize: 10,
                              color: c.ink2,
                            ),
                          ),
                        ],
                      ] else
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                'Current bill: ${IdrFormatters.formatRp(p.statementDebtIdr, masked: masked)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTheme.tabular(
                                  context,
                                  fontSize: 10,
                                  color: c.ink2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Unbilled cicilan: ${IdrFormatters.formatRp(p.cicilanRemainingIdr, masked: masked)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTheme.tabular(
                                  context,
                                  fontSize: 10,
                                  color: c.ink2,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            }),

            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _SectionEyebrow(
                    'ACTIVE LOANS & PAYABLES (${IdrFormatters.formatCompactRp(totalLoansRemaining, masked: masked)})',
                  ),
                ),
                if (!store.isReadOnlyPartnerView)
                  InkWell(
                    onTap: () => showLoanPayableCrudSheet(
                      context,
                      store: store,
                      onToast: onToast,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Text(
                        '+ Loan',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: c.sage,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            if (visibleLoans.isEmpty)
              NaivesSemanticCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                onTap: () => store.isReadOnlyPartnerView
                    ? onToast(store.partnerReadOnlyMessage)
                    : showLoanPayableCrudSheet(
                        context,
                        store: store,
                        onToast: onToast,
                      ),
                child: Row(
                  children: [
                    _IconBadge(Icons.account_balance_outlined, color: c.ink2),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'No non-CC loans yet',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: c.ink,
                            ),
                          ),
                          Text(
                            'Track KKB, KPR, or personal payables with derived P+I split.',
                            style: TextStyle(fontSize: 10.5, color: c.ink2),
                          ),
                        ],
                      ),
                    ),
                    if (!store.isReadOnlyPartnerView)
                      Icon(Icons.add_rounded, color: c.sage, size: 18),
                  ],
                ),
              )
            else
              for (final loan in visibleLoans) ...[
                Builder(
                  builder: (_) {
                    final lp = comp.loanPositions[loan.id];
                    final rem =
                        lp?.remainingPrincipalIdr ?? loan.initialPrincipalIdr;
                    final paid = lp?.principalPaidIdr ?? 0;
                    final interestPaid = lp?.interestPaidIdr ?? 0;
                    final pct = loan.initialPrincipalIdr > 0
                        ? (paid / loan.initialPrincipalIdr).clamp(0.0, 1.0)
                        : 0.0;
                    final paidOff =
                        loan.isPaidOff || (lp?.isEffectivelyPaidOff ?? false);
                    final linkedAsset = loan.linkedAssetId != null
                        ? assetById[loan.linkedAssetId!]
                        : null;
                    final canEditLoan =
                        store.canEditOwnedRecord(loan.ownerUserId);
                    final canPayLoan = !store.isReadOnlyPartnerView &&
                        (canEditLoan ||
                            (store.activeLens == HouseholdLens.household &&
                                loan.visibility == RecordVisibility.shared));
                    final ownerName = store.resolveAuthorName(
                      createdByName: loan.createdByName,
                      createdByUserId: loan.createdByUserId,
                      ownerUserId: loan.ownerUserId,
                    );
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: NaivesSemanticCard(
                        stripColor: paidOff ? c.sage : c.ochre,
                        onTap: () => canEditLoan
                            ? showLoanPayableCrudSheet(
                                context,
                                store: store,
                                onToast: onToast,
                                editing: loan,
                              )
                            : onToast(store.partnerReadOnlyMessage),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        loan.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: c.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Wrap(
                                        spacing: 5,
                                        runSpacing: 3,
                                        children: [
                                          NaivesPill(
                                            text: loan.lender.isNotEmpty
                                                ? loan.lender
                                                : loan.loanType.label,
                                          ),
                                          if (loan.dueDay != null)
                                            NaivesPill(
                                              text: 'Due ${loan.dueDay}',
                                              color: c.ochre,
                                              background: c.ochreBg,
                                            ),
                                          if (linkedAsset != null)
                                            NaivesPill(
                                              text: '🔗 ${linkedAsset.name}',
                                              color: c.indigo,
                                              background: c.indigoBg,
                                            ),
                                          if (!canEditLoan &&
                                              ownerName.isNotEmpty)
                                            NaivesPill(
                                              text: 'View only • $ownerName',
                                              color: c.sakura,
                                              background: c.sakuraBg,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                if (!paidOff && canPayLoan)
                                  _SmallChipBtn(
                                    label: 'Pay Installment',
                                    accent: c.sage,
                                    onTap: () => onOpenQuickRecord(
                                      presetType: TxType.loanPayment,
                                      targetLoanId: loan.id,
                                    ),
                                  )
                                else if (paidOff)
                                  NaivesPill(
                                    text: 'Paid Off',
                                    color: c.sage,
                                    background: c.sageBg,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 9),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: pct,
                                minHeight: 7,
                                backgroundColor: c.elevated,
                                color: paidOff ? c.sage : c.ochre,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(
                                    'Rem ${IdrFormatters.formatRp(rem, masked: masked)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NaivesTypography.money(
                                      context,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: paidOff ? c.sage : c.vermilion,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Paid P ${IdrFormatters.formatCompactRp(paid, masked: masked)} • I ${IdrFormatters.formatCompactRp(interestPaid, masked: masked)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NaivesTypography.money(
                                      context,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                      color: c.ink2,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],

            const SizedBox(height: 6),
            const _SectionEyebrow('CLEARING RAIL & INVESTMENT CUSTODY'),
            const SizedBox(height: 8),
            ...transitAccs.map((a) {
              final bal = comp.positions[a.id]?.balanceIdr ?? 0;
              final isRdn = a.accountType == AccountType.rdn;
              final isHangingFlip =
                  a.accountType == AccountType.clearing && bal != 0;
              final canEdit = store.canEditOwnedRecord(a.ownerUserId);
              final ownerName = store.resolveAuthorName(
                createdByName: a.createdByName,
                createdByUserId: a.createdByUserId,
                ownerUserId: a.ownerUserId,
              );
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: NaivesSemanticCard(
                  stripColor: isRdn ? c.indigo : c.neutralStrip,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 10,
                  ),
                  onTap: () => canEdit
                      ? showAccountCrudSheet(
                          context,
                          store: store,
                          onToast: onToast,
                          editing: a,
                        )
                      : onToast(store.partnerReadOnlyMessage),
                  child: Row(
                    children: [
                      _IconBadge(
                        isRdn
                            ? Icons.account_balance_wallet_outlined
                            : Icons.swap_horiz_rounded,
                        color: isRdn ? c.indigo : c.ink2,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              a.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Wrap(
                              spacing: 5,
                              runSpacing: 3,
                              children: [
                                NaivesPill(text: a.institution),
                                if (isHangingFlip)
                                  NaivesPill(
                                    text: 'Hanging Transfer!',
                                    color: c.vermilion,
                                    background: c.vermilionBg,
                                  ),
                                if (!canEdit && ownerName.isNotEmpty)
                                  NaivesPill(
                                    text: 'View only • $ownerName',
                                    color: c.sakura,
                                    background: c.sakuraBg,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            IdrFormatters.formatRp(bal, masked: masked),
                            style: NaivesTheme.tabular(
                              context,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (canEdit) ...[
                            const SizedBox(height: 2),
                            GestureDetector(
                              onTap: () => showReconcileSheet(
                                context,
                                store: store,
                                accountId: a.id,
                                onToast: onToast,
                              ),
                              child: Text(
                                'Reconcile',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.sage,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
            if (archivedAccounts.isNotEmpty) ...[
              const SizedBox(height: 10),
              KakeiboPaperSheet(
                children: [
                  InkWell(
                    onTap: () => setState(
                      () => _archivedExpanded = !_archivedExpanded,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.inventory_2_outlined,
                            size: 16,
                            color: c.ink2,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Archived Accounts (${archivedAccounts.length})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: c.ink2,
                                  ),
                                ),
                                Text(
                                  'Excluded from live totals • Tap to inspect or restore',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 9.5, color: c.ink3),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            _archivedExpanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 18,
                            color: c.ink2,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_archivedExpanded)
                    for (final a in archivedAccounts)
                      Builder(
                        builder: (_) {
                          final bal = comp.positions[a.id]?.balanceIdr ?? 0;
                          final canRestore =
                              store.canEditOwnedRecord(a.ownerUserId);
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        a.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: c.ink2,
                                        ),
                                      ),
                                      Text(
                                        '${a.institution} • ${a.accountType.label}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: c.ink3,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  IdrFormatters.formatRp(bal, masked: masked),
                                  style: NaivesTypography.money(
                                    context,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: c.ink2,
                                  ),
                                ),
                                if (canRestore) ...[
                                  const SizedBox(width: 8),
                                  _SmallChipBtn(
                                    label: 'Restore',
                                    accent: c.sage,
                                    onTap: () async {
                                      await store.archiveAccount(
                                        a.id,
                                        archived: false,
                                      );
                                      onToast('Restored ${a.name}');
                                    },
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                ],
              ),
            ],
          ] else if (store.cashSubIndex == 1) ...[
            // Atomic Cicilan Tab
            NaivesSemanticCard(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Atomic Cicilan Tracking (Zero Drift)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Post Bill stamps linked_cicilan_id; Atomic Undo deletes the linked ledger bill cleanly.',
                          style: TextStyle(fontSize: 10.5, color: c.ink2),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  NaivesMascot(
                    mood: MascotMood.cashAlert,
                    persona: store.activeMascotPersona,
                    size: 52,
                    preferLineSticker: store.settings.preferLineSticker,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            ...store.visibleCicilanPlans.map((ci) {
              final rem = ci.remainingPrincipalIdr;
              final pct = (ci.paidMonths / ci.totalMonths).clamp(0.0, 1.0);
              final canEditCi = store.canEditOwnedRecord(ci.ownerUserId);
              final ownerName = store.resolveAuthorName(
                createdByName: '',
                createdByUserId: ci.ownerUserId,
                ownerUserId: ci.ownerUserId,
              );
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: NaivesSemanticCard(
                  stripColor: c.indigo,
                  onTap: () => canEditCi
                      ? showCicilanCrudSheet(
                          context,
                          store: store,
                          onToast: onToast,
                          editing: ci,
                        )
                      : onToast(store.partnerReadOnlyMessage),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              ci.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: c.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (!canEditCi && ownerName.isNotEmpty) ...[
                            NaivesPill(
                              text: 'View only • $ownerName',
                              color: c.sakura,
                              background: c.sakuraBg,
                            ),
                            const SizedBox(width: 5),
                          ],
                          NaivesPill(
                            text: '${ci.paidMonths}/${ci.totalMonths} mo',
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: pct,
                          minHeight: 7,
                          backgroundColor: c.elevated,
                          color: c.indigo,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Rem ${IdrFormatters.formatRp(rem, masked: masked)}',
                                  style: NaivesTheme.tabular(
                                    context,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.vermilion,
                                  ),
                                ),
                                Text(
                                  '${IdrFormatters.formatRp(ci.monthlyIdr, masked: masked)} / mo',
                                  style: NaivesTheme.tabular(
                                    context,
                                    fontSize: 10.5,
                                    color: c.ink2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (canEditCi && ci.paidMonths > 0) ...[
                            _SmallChipBtn(
                              label: 'Atomic Undo',
                              onTap: () async {
                                final removed = await store.undoCicilan(ci.id);
                                onToast(
                                  'Atomically reverted ${ci.title} #${ci.paidMonths}${removed != null ? ' + deleted ledger bill' : ''}',
                                  onUndo: () => store.postCicilan(ci.id),
                                );
                              },
                            ),
                            const SizedBox(width: 5),
                          ],
                          if (canEditCi &&
                              !ci.isPaidOff &&
                              ci.paidMonths < ci.totalMonths)
                            _SmallChipBtn(
                              label: 'Post Bill',
                              accent: c.sage,
                              onTap: () async {
                                final tx = await store.postCicilan(ci.id);
                                if (tx != null) {
                                  onToast(
                                    'Posted ${ci.title} (${ci.paidMonths + 1}/${ci.totalMonths})',
                                    onUndo: () => store.undoCicilan(ci.id),
                                  );
                                }
                              },
                            )
                          else if (ci.isPaidOff ||
                              ci.paidMonths >= ci.totalMonths)
                            NaivesPill(
                              text: 'Paid Off',
                              color: c.sage,
                              background: c.sageBg,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
                ]),
              ),
            ),
        ],
    );
    return NaivesTabStage(
      key: ValueKey('cash_${store.cashSubIndex}_${store.activeLens.name}'),
      child: widget.onRefresh != null
          ? RefreshIndicator(
              color: c.sage,
              backgroundColor: c.surface,
              onRefresh: widget.onRefresh!,
              child: scrollView,
            )
          : scrollView,
    );
  }

  Widget _buildLiquidAccountRow(
    BuildContext context, {
    required NaivesStore store,
    required Account account,
    required int balanceIdr,
    required bool masked,
    required ToastCallback onToast,
    bool isReserve = false,
  }) {
    final c = NaivesColors.of(context);
    final canEdit = store.canEditOwnedRecord(account.ownerUserId);
    final ownerName = store.resolveAuthorName(
      createdByName: account.createdByName,
      createdByUserId: account.createdByUserId,
      ownerUserId: account.ownerUserId,
    );
    final iconData = account.accountType == AccountType.ewallet
        ? Icons.smartphone_rounded
        : account.accountType == AccountType.cash
            ? Icons.payments_outlined
            : Icons.account_balance_rounded;
    return InkWell(
      onTap: () => canEdit
          ? showAccountCrudSheet(
              context,
              store: store,
              onToast: onToast,
              editing: account,
            )
          : onToast(store.partnerReadOnlyMessage),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        child: Row(
          children: [
            account.isPoolMaster
                ? Container(
                    width: 35,
                    height: 35,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.sageBg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: c.sage),
                    ),
                    child: const Text('💧', style: TextStyle(fontSize: 16)),
                  )
                : _IconBadge(iconData, color: isReserve ? c.indigo : c.sage),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 5,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      NaivesPill(
                        text: account.isPoolMaster
                            ? 'Pool Master'
                            : isReserve
                                ? 'Reserve'
                                : account.institution,
                        color: account.isPoolMaster
                            ? c.sage
                            : isReserve
                                ? c.indigo
                                : c.ink2,
                        background: account.isPoolMaster
                            ? c.sageBg
                            : isReserve
                                ? c.indigoBg
                                : c.elevated,
                      ),
                      if (!canEdit && ownerName.isNotEmpty)
                        NaivesPill(
                          text: 'View only • $ownerName',
                          color: c.sakura,
                          background: c.sakuraBg,
                        ),
                      Text(
                        'Chk ${account.lastReconciledAt ?? '—'}',
                        style: TextStyle(fontSize: 9.5, color: c.ink2),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  IdrFormatters.formatRp(balanceIdr, masked: masked),
                  style: NaivesTheme.tabular(
                    context,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (canEdit) ...[
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!account.isPoolMaster) ...[
                        GestureDetector(
                          onTap: () async {
                            final next = !account.isInCashPool;
                            await store.toggleAccountPoolMembership(
                              account,
                              next,
                            );
                            onToast(
                              next
                                  ? 'Added ${account.name} to Main Cash Pool'
                                  : 'Moved ${account.name} to Protected Reserves',
                              onUndo: () => store.toggleAccountPoolMembership(
                                account,
                                !next,
                              ),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(
                              right: 8,
                              top: 2,
                              bottom: 2,
                            ),
                            child: Text(
                              isReserve ? '+ Pool' : 'Reserve',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: c.indigo,
                              ),
                            ),
                          ),
                        ),
                      ],
                      GestureDetector(
                        onTap: () => showReconcileSheet(
                          context,
                          store: store,
                          accountId: account.id,
                          onToast: onToast,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            'Reconcile',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: c.sage,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

List<Widget> _buildLedgerSlivers(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  required TextEditingController searchController,
  required bool filtersExpanded,
  required VoidCallback onToggleFilters,
  required ValueChanged<LedgerTransaction> onEditTx,
}) {
  final c = NaivesColors.of(context);
  final masked = store.settings.privacyMode;
  final q = store.ledgerSearch.trim().toLowerCase();
  final visibleAccs =
      store.visibleAccounts.where((a) => !a.isArchived).toList();
  final validAccIds = {for (final a in visibleAccs) a.id};
  final allAccountsById = store.accountMap.isNotEmpty
      ? store.accountMap
      : {for (final a in store.snapshot.accounts) a.id: a};
  final activeFilterAcc =
      store.ledgerFilterAcc == 'all' || validAccIds.contains(store.ledgerFilterAcc)
          ? store.ledgerFilterAcc
          : 'all';

  final authorOptions = <String>{
    store.identity.selfName,
    store.identity.partnerName,
    for (final n in store.memberNames.values)
      if (n.trim().isNotEmpty) n.trim(),
  }.toList();
  final isHouseholdLens = store.activeLens == HouseholdLens.household;
  final activeAuthor = (!isHouseholdLens ||
          store.ledgerAuthorFilter == 'all' ||
          !authorOptions.contains(store.ledgerAuthorFilter))
      ? 'all'
      : store.ledgerAuthorFilter;

  final filtered = store.visibleTransactions.where((t) {
    if (store.ledgerMonthOnly && !t.txDate.startsWith(store.selectedYm)) {
      return false;
    }
    if (activeFilterAcc != 'all' &&
        t.accountId != activeFilterAcc &&
        t.toAccountId != activeFilterAcc &&
        !t.splits.any((sp) => !sp.isDeleted && sp.accountId == activeFilterAcc)) {
      return false;
    }
    if (store.ledgerFilterType == 'untraced') {
      if (!t.isUntraced) return false;
    } else if (store.ledgerFilterType != 'all' &&
        t.txType.dbValue != store.ledgerFilterType) {
      return false;
    }
    if (activeAuthor != 'all') {
      final author = store.resolveAuthorName(
        createdByName: t.createdByName,
        createdByUserId: t.createdByUserId,
        ownerUserId: t.ownerUserId,
      );
      if (author.toLowerCase() != activeAuthor.toLowerCase()) {
        return false;
      }
    }
    if (store.ledgerFilterSourceTag != 'all') {
      final tag = t.paymentSourceTag?.trim() ?? '';
      if (tag.toLowerCase() != store.ledgerFilterSourceTag.toLowerCase()) {
        return false;
      }
    }
    if (q.isNotEmpty) {
      final catName = store.categoryById(t.categoryId).name.toLowerCase();
      final tag = t.paymentSourceTag?.toLowerCase() ?? '';
      final matchesSplitCat = t.splits.any(
        (sp) =>
            !sp.isDeleted &&
            sp.categoryId != null &&
            sp.categoryId!.isNotEmpty &&
            store.categoryById(sp.categoryId!).name.toLowerCase().contains(q),
      );
      if (!t.merchant.toLowerCase().contains(q) &&
          !catName.contains(q) &&
          !tag.contains(q) &&
          !matchesSplitCat) {
        return false;
      }
    }
    return true;
  }).toList();

  var sumInflow = 0;
  var sumSpend = 0;
  for (final t in filtered) {
    final isRdnPortfolioLeg =
        allAccountsById[t.accountId]?.accountType == AccountType.rdn &&
            (t.txType == TxType.assetPurchase ||
                (t.refNo?.startsWith('RDN_PORTFOLIO_') ?? false));
    if (t.txType == TxType.spouseTransfer) {
      if (isHouseholdLens) {
        if (t.feeIdr > 0) sumSpend += t.feeIdr;
      } else {
        final fromOwned = validAccIds.contains(t.accountId);
        final toOwned =
            t.toAccountId != null && validAccIds.contains(t.toAccountId);
        if (fromOwned && !toOwned) {
          sumSpend += t.amountIdr + t.feeIdr;
        } else if (toOwned && !fromOwned) {
          sumInflow += t.amountIdr;
        } else if (t.feeIdr > 0) {
          sumSpend += t.feeIdr;
        }
      }
      continue;
    }
    if (t.txType.isInflow) {
      sumInflow += t.amountIdr;
    } else if (t.txType == TxType.expense ||
        t.txType == TxType.installmentBill) {
      sumSpend += t.amountIdr;
    } else if (t.txType == TxType.loanPayment) {
      if (t.interestIdr > 0) sumSpend += t.interestIdr;
    } else if (t.txType == TxType.reconciliationAdj) {
      final signed = t.reconciliationSignedDeltaIdr;
      if (signed < 0) sumSpend += signed.abs();
    }
    if (!isRdnPortfolioLeg && t.feeIdr > 0) {
      sumSpend += t.feeIdr;
    }
  }

  final noExtraFilter = activeFilterAcc == 'all' &&
      store.ledgerFilterType == 'all' &&
      activeAuthor == 'all' &&
      store.ledgerFilterSourceTag == 'all' &&
      q.isEmpty;
  final matchesOverviewMonth = store.ledgerMonthOnly && noExtraFilter;
  final monthLabel = WibClock.formatMonthLabel(store.selectedYm);
  final profileLabel = store.activeLens == HouseholdLens.household
      ? 'Household'
      : (store.activeLens == HouseholdLens.me
          ? store.identity.selfName
          : store.identity.partnerName);

  final todayIso = store.clock.todayIso();
  final parsedToday = DateTime.tryParse(todayIso) ?? store.clock.nowWib();
  final yesterdayIso = WibClock.formatIsoDate(
    parsedToday.subtract(const Duration(days: 1)),
  );
  final groupedItems = NaivesLedgerEngine.groupTransactionsByDate(
    transactions: filtered,
    todayIso: todayIso,
    yesterdayIso: yesterdayIso,
    isHouseholdLens: isHouseholdLens,
    validAccountIds: validAccIds,
    allAccountsById: allAccountsById,
  );

  final headerSliver = SliverPadding(
    padding: const EdgeInsets.fromLTRB(15, 0, 15, 10),
    sliver: SliverToBoxAdapter(
      child: Column(
        children: [
          NaivesSemanticCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      label: Text(
                        monthLabel,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      selected: store.ledgerMonthOnly,
                      onSelected: (_) => store.setLedgerMonthOnly(true),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    ChoiceChip(
                      label: const Text(
                        'All Months',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      selected: !store.ledgerMonthOnly,
                      onSelected: (_) => store.setLedgerMonthOnly(false),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    if (matchesOverviewMonth)
                      NaivesPill(
                        text: '✓ Matches Overview ($profileLabel)',
                        color: c.sage,
                        background: c.sageBg,
                      )
                    else
                      NaivesPill(
                        text: '$profileLabel • ${filtered.length} entries',
                        color: c.indigo,
                        background: c.indigoBg,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Divider(height: 1, color: c.border),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${filtered.length} ${filtered.length == 1 ? 'entry' : 'entries'} • Inflow',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 9.5, color: c.ink2),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            IdrFormatters.formatRp(sumInflow, masked: masked),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NaivesTypography.money(
                              context,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: c.sage,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            store.ledgerMonthOnly
                                ? '$monthLabel Spend'
                                : 'Filtered Spend',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 9.5, color: c.ink2),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            IdrFormatters.formatRp(sumSpend, masked: masked),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NaivesTypography.money(
                              context,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: c.vermilion,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final activeFilterCount = (activeFilterAcc != 'all' ? 1 : 0) +
                  (store.ledgerFilterType != 'all' ? 1 : 0) +
                  (store.ledgerFilterSourceTag != 'all' ? 1 : 0) +
                  (activeAuthor != 'all' ? 1 : 0);
              final filtersHighlighted =
                  filtersExpanded || activeFilterCount > 0;
              final activeLabels = <String>[
                if (activeFilterAcc != 'all')
                  allAccountsById[activeFilterAcc]?.name ?? activeFilterAcc,
                if (store.ledgerFilterType != 'all') store.ledgerFilterType,
                if (store.ledgerFilterSourceTag != 'all')
                  '🏷 ${store.ledgerFilterSourceTag}',
                if (activeAuthor != 'all') 'By $activeAuthor',
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('ledger_search_field'),
                          controller: searchController,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon:
                                const Icon(Icons.search_rounded, size: 18),
                            hintText: 'Search merchant, category, tag...',
                            suffixIcon: store.ledgerSearch.isNotEmpty
                                ? IconButton(
                                    key: const ValueKey(
                                      'ledger_search_clear_btn',
                                    ),
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 17,
                                    ),
                                    tooltip: 'Clear search',
                                    onPressed: () {
                                      searchController.clear();
                                      store.setLedgerSearch('');
                                    },
                                  )
                                : null,
                          ),
                          onChanged: store.setLedgerSearch,
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        key: const ValueKey('ledger_filters_toggle_btn'),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onToggleFilters();
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          decoration: BoxDecoration(
                            color: filtersHighlighted ? c.indigoBg : c.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color:
                                  filtersHighlighted ? c.indigo : c.borderStrong,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.tune_rounded,
                                size: 16,
                                color: filtersHighlighted ? c.indigo : c.ink2,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                activeFilterCount > 0
                                    ? 'Filters ($activeFilterCount)'
                                    : 'Filters',
                                style: NaivesTypography.uiText(
                                  context,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: filtersHighlighted ? c.indigo : c.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!filtersExpanded && activeFilterCount > 0) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final lbl in activeLabels)
                          NaivesPill(
                            text: lbl,
                            color: c.indigo,
                            background: c.indigoBg,
                          ),
                        InkWell(
                          key: const ValueKey('ledger_filters_reset_btn'),
                          onTap: () {
                            searchController.clear();
                            store.clearLedgerFilters();
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            child: Text(
                              'Reset',
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: c.vermilion,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (filtersExpanded) ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const ValueKey('ledger_filters_drawer'),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: AccountDropdownField(
                                  accounts: visibleAccs,
                                  selectedId: activeFilterAcc,
                                  positions: store.computed.positions,
                                  masked: masked,
                                  label: 'Account',
                                  allowAllOption: true,
                                  height: 48,
                                  onSelected: store.setLedgerFilterAcc,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _LedgerTypePickerPill(
                                  selectedType: store.ledgerFilterType,
                                  onSelected: store.setLedgerFilterType,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          PaymentSourceTagDropdownField(
                            tags: store.availablePaymentSourceTags,
                            selectedTag: store.ledgerFilterSourceTag,
                            allowAllOption: true,
                            label: 'Source Rail',
                            height: 44,
                            onSelected: (v) =>
                                store.setLedgerSourceTagFilter(v ?? 'all'),
                          ),
                          if (isHouseholdLens) ...[
                            const SizedBox(height: 7),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final opt in ['all', ...authorOptions])
                                    ChoiceChip(
                                      label: Text(
                                        opt == 'all'
                                            ? 'All Entries'
                                            : 'By $opt',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      selected: activeAuthor == opt,
                                      onSelected: (_) =>
                                          store.setLedgerAuthorFilter(opt),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                ],
                              ),
                            ),
                          ],
                          if (activeFilterCount > 0 ||
                              store.ledgerSearch.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                key: const ValueKey(
                                  'ledger_filters_drawer_reset_btn',
                                ),
                                onPressed: () {
                                  searchController.clear();
                                  store.clearLedgerFilters();
                                },
                                icon: Icon(
                                  Icons.filter_alt_off_outlined,
                                  size: 16,
                                  color: c.vermilion,
                                ),
                                label: Text(
                                  'Reset all filters',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.vermilion,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    ),
  );

  if (groupedItems.isEmpty) {
    return [
      headerSliver,
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(15, 0, 15, 100),
        sliver: SliverToBoxAdapter(
          child: NaivesSemanticCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                NaivesMascot(
                  mood: MascotMood.quickLog,
                  persona: store.activeMascotPersona,
                  size: 68,
                  preferLineSticker: store.settings.preferLineSticker,
                ),
                const SizedBox(height: 8),
                Text(
                  'No matching entries',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  store.ledgerMonthOnly
                      ? 'No $profileLabel entries in $monthLabel — try All Months or clear filters.'
                      : 'Clear filters or tap + below to trace a rupiah.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: c.ink2),
                ),
                if (!noExtraFilter) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey('ledger_empty_reset_btn'),
                    onPressed: () {
                      searchController.clear();
                      store.clearLedgerFilters();
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Reset Filters'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ];
  }

  return [
    headerSliver,
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(15, 0, 15, 100),
      sliver: SliverList.builder(
        itemCount: groupedItems.length,
        itemBuilder: (ctx, idx) {
          final item = groupedItems[idx];
          if (item is LedgerDateHeaderItem) {
            return _LedgerDateHeaderWidget(
              item: item,
              masked: masked,
              topSpacing: idx == 0 ? 2 : 12,
            );
          }
          final row = item as LedgerTxRowItem;
          return _SwipeableLedgerRowWidget(
            store: store,
            row: row,
            todayIso: todayIso,
            masked: masked,
            validAccIds: validAccIds,
            allAccountsById: allAccountsById,
            onToast: onToast,
            onEditTx: onEditTx,
          );
        },
      ),
    ),
  ];
}

class _LedgerDateHeaderWidget extends StatelessWidget {
  const _LedgerDateHeaderWidget({
    required this.item,
    required this.masked,
    required this.topSpacing,
  });

  final LedgerDateHeaderItem item;
  final bool masked;
  final double topSpacing;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Padding(
      key: ValueKey('ledger_date_header_${item.dateIso}'),
      padding: EdgeInsets.fromLTRB(2, topSpacing, 2, 6),
      child: Row(
        children: [
          Flexible(
            child: Text(
              '${item.label} • ${item.count}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NaivesTypography.uiText(
                context,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: c.ink2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Divider(height: 1, thickness: 0.75, color: c.border),
          ),
          if (item.inflowIdr > 0) ...[
            const SizedBox(width: 8),
            Text(
              '+${IdrFormatters.formatRp(item.inflowIdr, masked: masked)}',
              style: NaivesTypography.money(
                context,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: c.sage,
              ),
            ),
          ],
          if (item.spendIdr > 0) ...[
            const SizedBox(width: 8),
            Text(
              '-${IdrFormatters.formatRp(item.spendIdr, masked: masked)}',
              style: NaivesTypography.money(
                context,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: c.vermilion,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SwipeableLedgerRowWidget extends StatelessWidget {
  const _SwipeableLedgerRowWidget({
    required this.store,
    required this.row,
    required this.todayIso,
    required this.masked,
    required this.validAccIds,
    required this.allAccountsById,
    required this.onToast,
    required this.onEditTx,
  });

  final NaivesStore store;
  final LedgerTxRowItem row;
  final String todayIso;
  final bool masked;
  final Set<String> validAccIds;
  final Map<String, Account> allAccountsById;
  final ToastCallback onToast;
  final ValueChanged<LedgerTransaction> onEditTx;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final t = row.tx;
    final cat = store.categoryById(t.categoryId);
    final acc = store.accountById(t.accountId);
    final authorName = store.resolveAuthorName(
      createdByName: t.createdByName,
      createdByUserId: t.createdByUserId,
      ownerUserId: t.ownerUserId,
    );
    final txOwnerId = NaivesLedgerEngine.resolveTransactionOwnerId(
      tx: t,
      accountById: allAccountsById,
    );
    final accOwnerId = acc?.ownerUserId?.trim() ?? '';
    final isCrossOwnerAccount = acc != null &&
        accOwnerId.isNotEmpty &&
        txOwnerId != null &&
        txOwnerId.isNotEmpty &&
        accOwnerId != txOwnerId;
    final accOwnerName = isCrossOwnerAccount
        ? store.resolveAuthorName(
            createdByName: acc.createdByName,
            createdByUserId: acc.createdByUserId,
            ownerUserId: acc.ownerUserId,
          )
        : '';
    final accountPillLabel = isCrossOwnerAccount && accOwnerName.isNotEmpty
        ? "via $accOwnerName's ${acc.institution}"
        : (acc?.institution ?? t.accountId);
    final isSpouse = t.txType == TxType.spouseTransfer;
    final isIn = t.txType.isInflow ||
        (isSpouse &&
            store.activeLens != HouseholdLens.household &&
            t.toAccountId != null &&
            validAccIds.contains(t.toAccountId) &&
            !validAccIds.contains(t.accountId));
    final isNeutral = t.txType.isBalanceSheetTransfer ||
        (isSpouse && store.activeLens == HouseholdLens.household);
    final strip = isIn
        ? c.sage
        : isNeutral
            ? c.indigo
            : t.isUntraced
                ? c.ochre
                : c.vermilion;
    final prefix = isIn
        ? '+'
        : isNeutral
            ? ''
            : (t.txType == TxType.reconciliationAdj &&
                    t.reconciliationSignedDeltaIdr > 0
                ? '+'
                : '-');
    final isMarshella = authorName.toLowerCase().contains('shella');
    final isPartnerUnread = !store.isOwnedByCurrentUser(t.ownerUserId) &&
        t.updatedAtMs > store.settings.lastSeenPartnerTxMs &&
        ((store.householdSession?.hasHousehold ?? false) ||
            store.settings.lastSeenPartnerTxMs > 0);

    final radius = BorderRadius.vertical(
      top: row.isFirstInGroup ? const Radius.circular(16) : Radius.zero,
      bottom: row.isLastInGroup ? const Radius.circular(16) : Radius.zero,
    );

    return Dismissible(
      key: ValueKey('ledger_row_${t.id}'),
      direction: DismissDirection.horizontal,
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 16),
        decoration: BoxDecoration(color: c.sageBg, borderRadius: radius),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.copy_rounded, size: 17, color: c.sage),
            const SizedBox(width: 6),
            Text(
              'Duplicate',
              style: NaivesTypography.uiText(
                context,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: c.sage,
              ),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        decoration: BoxDecoration(color: c.vermilionBg, borderRadius: radius),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Delete',
              style: NaivesTypography.uiText(
                context,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: c.vermilion,
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.delete_outline_rounded, size: 17, color: c.vermilion),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          if (store.isReadOnlyPartnerView) {
            onToast(store.partnerReadOnlyMessage);
            return false;
          }
          if (t.txType != TxType.expense && !t.txType.isInflow) {
            onToast('Swipe Duplicate supports expenses and inflows.');
            return false;
          }
          final todayYm = todayIso.substring(0, 7);
          if (store.isPeriodLocked(todayYm)) {
            onToast('Period $todayYm is locked. Unlock in Tools -> Close first.');
            return false;
          }
          try {
            final newId = UuidV7.generate();
            final compact = newId.replaceAll('-', '');
            final suffix = compact.length >= 8
                ? compact.substring(compact.length - 8).toUpperCase()
                : compact.toUpperCase();
            final nowTs = store.clock.nowIsoTimestamp();
            final actor = store.effectiveActorName;
            final targetAccId = store.isOwnedByCurrentUser(acc?.ownerUserId)
                ? t.accountId
                : (store.ownPoolMaster?.id ??
                    (store.ownPooledAccounts.isNotEmpty
                        ? store.ownPooledAccounts.first.id
                        : t.accountId));
            final dup = LedgerTransaction(
              id: newId,
              txDate: todayIso,
              txType: t.txType,
              accountId: targetAccId,
              amountIdr: t.amountIdr,
              feeIdr: t.feeIdr,
              categoryId: t.categoryId,
              merchant: t.merchant,
              note: t.note,
              refNo: 'DUP$suffix',
              source: TxSource.manual,
              paymentSourceTag: t.paymentSourceTag,
              ownerScope: t.ownerScope,
              visibility: t.visibility,
              ownerUserId: store.currentUserId,
              createdByUserId: store.currentUserId,
              createdByName: actor,
              updatedByName: actor,
              createdAt: nowTs,
              updatedAt: nowTs,
            );
            await store.saveTransaction(dup);
            HapticFeedback.mediumImpact();
            onToast(
              'Duplicated ${dup.merchant} to Today',
              onUndo: () => store.deleteTransaction(dup),
            );
          } catch (e) {
            onToast('Could not duplicate: $e');
          }
          return false;
        }

        // Swipe Left -> Delete (with ownership & lock guard + 5s Undo)
        if (!store.canEditTransaction(t)) {
          onToast(store.partnerReadOnlyMessage);
          return false;
        }
        final txYm = t.txDate.length >= 7 ? t.txDate.substring(0, 7) : store.selectedYm;
        if (store.isPeriodLocked(txYm)) {
          onToast('Period $txYm is locked. Unlock in Tools -> Close first.');
          return false;
        }
        try {
          await store.deleteTransaction(t);
          HapticFeedback.mediumImpact();
          onToast(
            'Deleted "${t.merchant}"',
            onUndo: () => store.saveTransaction(t),
          );
        } catch (e) {
          onToast('Could not delete: $e');
        }
        return false;
      },
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: radius,
          border: Border(
            left: BorderSide(color: c.border),
            right: BorderSide(color: c.border),
            top: row.isFirstInGroup
                ? BorderSide(color: c.border)
                : BorderSide(color: c.border, width: 0.7),
            bottom: row.isLastInGroup
                ? BorderSide(color: c.border)
                : BorderSide.none,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: radius,
            onTap: () => onEditTx(t),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  _EmoBadge(isSpouse ? '💞' : cat.emoticon),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                t.merchant,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTypography.uiText(
                                  context,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isPartnerUnread) ...[
                              const SizedBox(width: 5),
                              Container(
                                key: ValueKey('partner_unread_dot_${t.id}'),
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: isMarshella ? c.sakura : c.sage,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 5,
                          runSpacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            NaivesPill(
                              text: accountPillLabel,
                              color: isCrossOwnerAccount ? c.ochre : null,
                              background:
                                  isCrossOwnerAccount ? c.ochreBg : null,
                            ),
                            if (authorName.isNotEmpty)
                              NaivesPill(
                                text: authorName,
                                color: isMarshella ? c.sakura : c.sage,
                                background:
                                    isMarshella ? c.sakuraBg : c.sageBg,
                              ),
                            if (t.visibility == RecordVisibility.private)
                              NaivesPill(
                                text: 'Private',
                                color: c.ochre,
                                background: c.ochreBg,
                              ),
                            if (isSpouse)
                              NaivesPill(
                                text: store.activeLens ==
                                        HouseholdLens.household
                                    ? 'Spouse • Net Rp 0'
                                    : 'Spouse',
                                color: c.indigo,
                                background: c.indigoBg,
                              ),
                            if (t.splits.any((sp) => !sp.isDeleted))
                              Builder(
                                builder: (_) {
                                  final activeSplits =
                                      t.splits.where((sp) => !sp.isDeleted);
                                  final distinctCats = {
                                    for (final sp in activeSplits)
                                      if (sp.categoryId != null &&
                                          sp.categoryId!.isNotEmpty)
                                        sp.categoryId!,
                                  };
                                  final distinctAccs = {
                                    for (final sp in activeSplits) sp.accountId,
                                  };
                                  final label = distinctCats.length > 1
                                      ? 'Split ${distinctCats.length} cats'
                                      : (distinctAccs.length > 1
                                          ? 'Split ${distinctAccs.length} accs'
                                          : 'Split');
                                  return NaivesPill(
                                    text: label,
                                    color: c.indigo,
                                    background: c.indigoBg,
                                  );
                                },
                              ),
                            if (t.paymentSourceTag != null &&
                                t.paymentSourceTag!.trim().isNotEmpty)
                              NaivesPill(
                                text: '🏷 ${t.paymentSourceTag!.trim()}',
                                color: c.indigo,
                                background: c.indigoBg,
                              ),
                            if (t.txType == TxType.loanPayment &&
                                (t.principalIdr > 0 || t.interestIdr > 0))
                              NaivesPill(
                                text:
                                    'P ${IdrFormatters.formatCompactRp(t.principalIdr, masked: masked)} • I ${IdrFormatters.formatCompactRp(t.interestIdr, masked: masked)}',
                                color: c.ochre,
                                background: c.ochreBg,
                              ),
                            if (t.feeIdr > 0)
                              NaivesPill(
                                text:
                                    'Fee ${IdrFormatters.formatCompactRp(t.feeIdr, masked: masked)}',
                                color: c.ochre,
                                background: c.ochreBg,
                              ),
                            if (t.isUntraced)
                              NaivesPill(
                                text: 'Untraced',
                                color: c.ochre,
                                background: c.ochreBg,
                              ),
                          ],
                        ),
                        if (t.splits
                                .where(
                                  (sp) =>
                                      !sp.isDeleted &&
                                      (sp.categoryId?.isNotEmpty ?? false),
                                )
                                .map((sp) => sp.categoryId!)
                                .toSet()
                                .length >
                            1) ...[
                          const SizedBox(height: 3),
                          Text(
                            t.splits
                                .where((sp) => !sp.isDeleted)
                                .map(
                                  (sp) =>
                                      '${store.categoryById((sp.categoryId?.isNotEmpty ?? false) ? sp.categoryId! : t.categoryId).name} ${IdrFormatters.formatCompactRp(sp.amountIdr, masked: masked)}',
                                )
                                .join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NaivesTypography.uiText(
                              context,
                              fontSize: 10,
                              color: c.ink2,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$prefix${IdrFormatters.formatRp(t.amountIdr, masked: masked)}',
                    style: NaivesTypography.money(
                      context,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: strip,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(Icons.chevron_right_rounded, color: c.ink3, size: 18),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _formatShortIsoDate(String iso) {
  if (iso.length < 10) return iso;
  final ym = iso.substring(0, 7);
  final day = int.tryParse(iso.substring(8, 10)) ?? 1;
  return '$day ${WibClock.shortMonthName(ym)}';
}

class _SectionEyebrow extends StatelessWidget {
  const _SectionEyebrow(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: c.ink2,
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge(this.icon, {required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Container(
      width: 35,
      height: 35,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: c.border),
      ),
      child: Icon(icon, size: 17, color: color),
    );
  }
}

class _EmoBadge extends StatelessWidget {
  const _EmoBadge(this.emo);
  final String emo;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Container(
      width: 35,
      height: 35,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: c.border),
      ),
      child: Text(emo, style: const TextStyle(fontSize: 15)),
    );
  }
}

class _SmallChipBtn extends StatelessWidget {
  const _SmallChipBtn({
    required this.label,
    required this.onTap,
    this.accent,
  });

  final String label;
  final VoidCallback onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: accent ?? c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: accent ?? c.ink,
          ),
        ),
      ),
    );
  }
}

class _LedgerTypePickerPill extends StatelessWidget {
  const _LedgerTypePickerPill({
    required this.selectedType,
    required this.onSelected,
  });

  final String selectedType;
  final ValueChanged<String> onSelected;

  static const _options = <({String key, String label, String emoji})>[
    (key: 'all', label: 'All Types', emoji: '🗂'),
    (key: 'expense', label: 'Expenses', emoji: '🧾'),
    (key: 'income', label: 'Income', emoji: '💰'),
    (key: 'dividend', label: 'Dividends', emoji: '📈'),
    (key: 'p2p_yield', label: 'P2P Yield', emoji: '🏦'),
    (key: 'transfer', label: 'Transfers', emoji: '⇄'),
    (key: 'spouse_transfer', label: 'Spouse Transfers', emoji: '🤝'),
    (key: 'rdn_withdrawal', label: 'RDN Withdrawals', emoji: '🏧'),
    (key: 'cc_payment', label: 'CC Payments', emoji: '💳'),
    (key: 'loan_payment', label: 'Loan Payments', emoji: '🏛'),
    (key: 'asset_purchase', label: 'Asset Purchases (CapEx)', emoji: '🏡'),
    (key: 'untraced', label: 'Untraced Drift', emoji: '🔍'),
  ];

  ({String key, String label, String emoji}) _current() => _options.firstWhere(
        (o) => o.key == selectedType,
        orElse: () => _options.first,
      );

  Future<void> _openSheet(BuildContext context) async {
    HapticFeedback.selectionClick();
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _LedgerTypePickerSheet(
        options: _options,
        selectedType: selectedType,
      ),
    );
    if (picked != null) {
      onSelected(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final current = _current();
    return KakeiboPressScale(
      onTap: () => _openSheet(context),
      scale: 0.98,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: c.inputBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: c.borderStrong),
        ),
        child: Row(
          children: [
            Text(current.emoji, style: const TextStyle(fontSize: 15)),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Type',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NaivesTypography.uiText(
                      context,
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      color: c.ink3,
                    ),
                  ),
                  Text(
                    current.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NaivesTypography.uiText(
                      context,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: c.ink2,
            ),
          ],
        ),
      ),
    );
  }
}

class _LedgerTypePickerSheet extends StatelessWidget {
  const _LedgerTypePickerSheet({
    required this.options,
    required this.selectedType,
  });

  final List<({String key, String label, String emoji})> options;
  final String selectedType;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: c.borderStrong)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.borderStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Filter by Entry Type',
                style: NaivesTypography.display(
                  context,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: options.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: c.border),
                  itemBuilder: (ctx, i) {
                    final opt = options[i];
                    final active = opt.key == selectedType;
                    return InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(ctx).pop(opt.key);
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Text(
                              opt.emoji,
                              style: const TextStyle(fontSize: 16),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                opt.label,
                                style: NaivesTypography.uiText(
                                  context,
                                  fontSize: 13.5,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: active ? c.sage : c.ink,
                                ),
                              ),
                            ),
                            if (active)
                              Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: c.sage,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

