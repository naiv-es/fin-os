import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/naives_auto_capture_service.dart';
import '../../data/naives_ocr_service.dart';
import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../../domain/sync_rules.dart';
import '../../domain/wib_clock.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../theme/web_safe_area.dart';
import '../widgets/household_lens_switcher.dart';
import '../widgets/household_sync_card.dart';
import '../widgets/kakeibo_pickers.dart';
import '../widgets/naives_wordmark.dart';
import 'crud_sheets.dart';
import 'mastery_sheets.dart';
import 'quick_record_sheet.dart';

/// Tab 4: Tools, Close & Identity —
/// [0] Close (Evaluation Scorecard, 5-Step Closing Ritual, MoM Drift, SPT 31 Dec Export)
/// [1] Import (Auto-Capture Approval Inbox, BYOK Gemini 2.5 Flash OCR, RFC-4180 CSV Importer)
/// [2] Vault (HyperOS 3.1 Notification & Battery Health, M4 Opt-In Auto-Capture & Household Sync,
///            Keystore OCR key, Biometric Lock, Categories/Caps, AES-256-GCM Backup/Restore, Theme/Privacy)
/// [3] Mascot (3D Floating Hero, 6 LINE WebP Stickers / v3 SVGs, Android Adaptive Icon)
class ToolsTab extends StatefulWidget {
  const ToolsTab({
    super.key,
    required this.store,
    required this.onToast,
    required this.onOpenQuickRecord,
    this.scrollController,
    this.onRefresh,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final void Function({TxType presetType}) onOpenQuickRecord;
  final ScrollController? scrollController;
  final Future<void> Function()? onRefresh;

  @override
  State<ToolsTab> createState() => _ToolsTabState();
}

class _ToolsTabState extends State<ToolsTab> with WidgetsBindingObserver {
  final TextEditingController _csvCtrl = TextEditingController(
    text:
        'Date,Description,Amount,Ref\n22/12/2026,"PLANET BAN, Ceger","-Rp 35.000,00",REF276482\n22/12/2026,"Fore Coffee Bintaro","-Rp 29.000,00",REF991122',
  );
  String _csvAccId = 'cc_bri';
  int? _sptTaxYearOverride;
  int? _sptFxOverride;
  AutoCaptureStatus? _listenerStatus;
  bool _dangerZoneExpanded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshAutoCaptureStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshAutoCaptureStatus();
    }
  }

  Future<void> _refreshAutoCaptureStatus({bool drain = false}) async {
    final status = await widget.store.autoCapture.getStatus();
    if (drain && widget.store.settings.autoCaptureEnabled) {
      await widget.store.drainQueuedAutoCaptureAlerts();
    }
    if (!mounted) return;
    setState(() => _listenerStatus = status);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _csvCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.store;
    final sub = st.toolsSubIndex;

    final c = NaivesColors.of(context);
    final scrollView = ListView(
      controller: widget.scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 100),
      children: [
          Text(
            'Tools, Close & Identity',
            style: NaivesTypography.display(
              context,
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          NaivesSegmentBar(
            labels: const ['Close', 'Import', 'Vault'],
            selectedIndex: sub.clamp(0, 2),
            onChanged: st.setToolsSub,
          ),
          if (st.isReadOnlyPartnerView) ...[
            const SizedBox(height: 10),
            PartnerReadOnlyBanner(
              partnerName: st.identity.partnerName,
              selfName: st.identity.selfName,
              onSwitchToMe: () => st.setLens(HouseholdLens.me),
              onSwitchToHousehold: () => st.setLens(HouseholdLens.household),
            ),
          ],
          const SizedBox(height: 12),
          if (sub == 0) _buildCloseSub(context),
          if (sub == 1) _buildImportSub(context),
          if (sub >= 2) _buildVaultSub(context),
      ],
    );
    return NaivesTabStage(
      key: ValueKey('tools_$sub'),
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

  Widget _buildCloseSub(BuildContext context) {
    final c = NaivesColors.of(context);
    final st = widget.store;
    final comp = st.computed;
    final masked = st.settings.privacyMode;
    final isLocked = st.isPeriodLocked(st.selectedYm);
    final unpostedRec = st.unpostedRecurringForMonth;
    final pendingCount = st.activePendingCaptures.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Evaluation Scorecard
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  KakeiboHankoStamp(
                    key: const ValueKey('close_scorecard_hanko'),
                    stamped: isLocked,
                    child: HankoSeal(
                      glyph: isLocked ? '済' : comp.grade,
                      size: 46,
                      color: isLocked ? c.vermilion : c.sage,
                      borderWidth: 1.5,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${WibClock.formatMonthLabel(st.selectedYm)} Scorecard',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isLocked
                              ? 'Period Closed & Locked'
                              : 'Draft Close • Ready for 5-Min Ritual',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: c.ink2),
                        ),
                      ],
                    ),
                  ),
                  NaivesMascot(
                    mood: comp.grade == 'A'
                        ? MascotMood.vaultZen
                        : comp.grade == 'B'
                            ? MascotMood.overviewCalm
                            : MascotMood.cashAlert,
                    persona: st.activeMascotPersona,
                    size: 50,
                    preferLineSticker: st.settings.preferLineSticker,
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    child: NaivesKpiBox(
                      label: 'Savings Rate',
                      value: IdrFormatters.formatBpsPercent(comp.savingsRateBps),
                      stripColor: c.sage,
                      valueColor: c.sage,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: NaivesKpiBox(
                      label: 'Trace Acc.',
                      value: IdrFormatters.formatBpsPercent(
                        comp.tracingAccuracyBps,
                      ),
                      stripColor: c.indigo,
                      valueColor: c.indigo,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: NaivesKpiBox(
                      label: 'Runway',
                      value: '${comp.runwayMonths.toStringAsFixed(1)} mo',
                      stripColor: c.sage,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(color: c.border, height: 1),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Exclude Family Support from FIRE Burn',
                      style: TextStyle(fontSize: 11.5, color: c.ink2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _ActionChip(
                    label: st.settings.excludeFamilyFromFire
                        ? 'ON (Personal)'
                        : 'OFF (All)',
                    onTap: st.toggleExcludeFamily,
                  ),
                ],
              ),
              if (comp.momDriftCallouts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: c.ochreBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MoM Category Drift (> +20% vs 3M avg)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: c.ochre,
                        ),
                      ),
                      ...comp.momDriftCallouts.take(3).map((d) {
                        final cat = st.categoryById(d.categoryId);
                        return Text(
                          '• ${cat.name}: +${d.deltaPct.round()}% (${IdrFormatters.formatCompactRp(d.currentIdr, masked: masked)})',
                          style: TextStyle(fontSize: 11, color: c.ink),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 5-Step Guided Monthly Closing Ritual
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '5-Minute Monthly Closing Ritual',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 10),
              _CloseStepRow(
                label: '1. Flip Clearing == Rp 0 & Inbox Empty',
                trailing: NaivesPill(
                  text: comp.flipClearingBalanceIdr == 0 && pendingCount == 0
                      ? 'Clear'
                      : '$pendingCount Pending',
                  color: comp.flipClearingBalanceIdr == 0 && pendingCount == 0
                      ? c.sage
                      : c.ochre,
                  background:
                      comp.flipClearingBalanceIdr == 0 && pendingCount == 0
                          ? c.sageBg
                          : c.ochreBg,
                ),
              ),
              _CloseStepRow(
                label:
                    '2. Recurring Bills Posted (${st.visibleRecurringRules.length - unpostedRec.length}/${st.visibleRecurringRules.length})',
                trailing: unpostedRec.isNotEmpty
                    ? (st.isReadOnlyPartnerView
                        ? NaivesPill(
                            text: 'Read-only',
                            color: c.sakura,
                            background: c.sakuraBg,
                          )
                        : _ActionChip(
                            label: 'Post ${unpostedRec.length} Due',
                            accent: c.sage,
                            onTap: () async {
                              final posted = await st.postAllDueRecurring();
                              widget.onToast(
                                'Posted ${posted.length} due recurring bill(s)',
                              );
                            },
                          ))
                    : NaivesPill(
                        text: 'Done',
                        color: c.sage,
                        background: c.sageBg,
                      ),
              ),
              _CloseStepRow(
                label: '3. Core Bank & CC Checkpoints',
                trailing: _ActionChip(
                  label: 'Reconcile',
                  onTap: () {
                    st.setTab(1);
                    st.setCashSub(0);
                  },
                ),
              ),
              _CloseStepRow(
                label:
                    '4. Mark-to-Market FX (${IdrFormatters.formatInt(st.settings.usdIdr)})',
                trailing: _ActionChip(
                  label: 'Edit FX',
                  onTap: () => showFxRateSheet(
                    context,
                    store: st,
                    onToast: widget.onToast,
                  ),
                ),
              ),
              _CloseStepRow(
                label: '5. Lock Period & Stamp Snapshot',
                trailing: st.isReadOnlyPartnerView
                    ? NaivesPill(
                        text: 'Switch to Household',
                        color: c.sakura,
                        background: c.sakuraBg,
                      )
                    : _ActionChip(
                        key: const ValueKey('close_lock_month_btn'),
                        label: isLocked ? 'Unlock Period' : 'Close & Lock',
                        accent: isLocked ? c.ochre : c.sage,
                        onTap: () async {
                          await st.toggleLockMonth(st.selectedYm);
                          final nowLocked = st.isPeriodLocked(st.selectedYm);
                          if (nowLocked) {
                            HapticFeedback.heavyImpact();
                          } else {
                            HapticFeedback.mediumImpact();
                          }
                          widget.onToast(
                            nowLocked
                                ? 'Closed & locked ${WibClock.formatMonthLabel(st.selectedYm)} (Grade ${comp.grade})'
                                : 'Unlocked ${WibClock.formatMonthLabel(st.selectedYm)}',
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Historical 31 Dec Coretax SPT (PER-11/PJ/2025) Export
        Builder(
          builder: (ctx) {
            final baseYear =
                int.tryParse(st.selectedYm.length >= 4 ? st.selectedYm.substring(0, 4) : '') ??
                    st.clock.nowWib().year;
            final yearOptions = [baseYear - 2, baseYear - 1, baseYear];
            final activeTaxYear = yearOptions.contains(_sptTaxYearOverride)
                ? _sptTaxYearOverride!
                : baseYear;
            final effectiveFx = _sptFxOverride ?? st.settings.usdIdr;
            final spt = st.buildCoretaxSptReport(
              taxYear: activeTaxYear,
              yearEndUsdIdr: effectiveFx,
            );
            return NaivesSemanticCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Coretax SPT 31 Dec $activeTaxYear',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: spt.csvContent),
                          );
                          widget.onToast(
                            'Copied PER-11/PJ/2025 Coretax $activeTaxYear CSV!',
                          );
                        },
                        child: Text(
                          'Copy CSV',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: c.sage,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: spt.markdownContent),
                          );
                          widget.onToast(
                            'Copied Coretax $activeTaxYear Markdown summary!',
                          );
                        },
                        child: Text(
                          'Copy MD',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: c.indigo,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      KakeiboOptionPill<int>(
                        pillKey: const ValueKey('spt_tax_year_pill'),
                        selectedValue: activeTaxYear,
                        sheetTitle: 'Coretax SPT Tax Year',
                        sheetSubtitle: 'Time-travels balances strictly to 31 Dec',
                        height: 30,
                        options: [
                          for (final y in yearOptions)
                            KakeiboOptionItem<int>(
                              value: y,
                              label: 'Tax Year $y',
                            ),
                        ],
                        onSelected: (y) =>
                            setState(() => _sptTaxYearOverride = y),
                      ),
                      GestureDetector(
                        onTap: () => _showSptFxDialog(ctx, effectiveFx),
                        child: NaivesPill(
                          text:
                              '31 Dec FX ${IdrFormatters.formatInt(effectiveFx)} ✎',
                          color: _sptFxOverride != null ? c.sage : c.indigo,
                          background: _sptFxOverride != null
                              ? c.sageBg
                              : c.indigoBg,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'PER-11/PJ/2025 Lampiran L-1 • Verify 31 Dec closing market prices & Kurs Tengah BI before Coretax upload.',
                    style: TextStyle(fontSize: 10, color: c.ink2),
                  ),
                  const SizedBox(height: 6),
                  _SptRow(
                    'Harta: Harga Perolehan (Cost Basis)',
                    IdrFormatters.formatRp(
                      spt.totalHargaPerolehanIdr,
                      masked: masked,
                    ),
                  ),
                  _SptRow(
                    'Harta: Nilai Saat Ini (31 Des $activeTaxYear)',
                    IdrFormatters.formatRp(
                      spt.totalNilaiSaatIniIdr,
                      masked: masked,
                    ),
                  ),
                  _SptRow(
                    'Kewajiban: CC, Cicilan & Pinjaman',
                    IdrFormatters.formatRp(
                      spt.totalKewajibanIdr,
                      masked: masked,
                    ),
                    color: c.vermilion,
                  ),
                  _SptRow(
                    'Kekayaan Bersih 31 Des',
                    IdrFormatters.formatRp(
                      spt.netWorth31DesIdr,
                      masked: masked,
                    ),
                    color: c.sage,
                  ),
                  if (spt.pooledOffsetAppliedIdr > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Pool offset netted: ${IdrFormatters.formatRp(spt.pooledOffsetAppliedIdr, masked: masked)} (0 negative bank rows)',
                        style: TextStyle(fontSize: 10, color: c.indigo),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildImportSub(BuildContext context) {
    final c = NaivesColors.of(context);
    final st = widget.store;
    final pending = st.activePendingCaptures;
    final activeAccs = st.writableAccounts
        .where((a) => !a.isArchived && a.accountType != AccountType.fixedAsset)
        .toList();
    if (!activeAccs.any((a) => a.id == _csvAccId) && activeAccs.isNotEmpty) {
      _csvAccId = activeAccs.first.id;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Pending Captures Approval Inbox
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Auto-Capture Approval Inbox (${pending.length})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                  ),
                  NaivesPill(
                    text: 'Never Auto-Posts',
                    color: c.indigo,
                    background: c.indigoBg,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (pending.isEmpty)
                Text(
                  'Inbox clear. Twin BRImo QRIS + Notification BRI alerts automatically merge here.',
                  style: TextStyle(fontSize: 11.5, color: c.ink2),
                )
              else
                ...pending.map((p) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.elevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  p.parsedMerchant,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '-${IdrFormatters.formatRp(p.parsedAmountIdr)}',
                                style: NaivesTheme.tabular(
                                  context,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: c.vermilion,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            p.rawBody,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: c.ink2),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: SizedBox(
                                  height: 36,
                                  child: ElevatedButton(
                                    onPressed: () async {
                                      if (st.isReadOnlyPartnerView) {
                                        widget.onToast(st.partnerReadOnlyMessage);
                                        return;
                                      }
                                      final tx =
                                          await st.approvePendingCapture(p.id);
                                      if (tx != null) {
                                        widget.onToast(
                                          'Approved ${p.parsedMerchant} (${IdrFormatters.formatRp(p.parsedAmountIdr)})',
                                          onUndo: () =>
                                              st.undoApprovePendingCapture(
                                            captureId: p.id,
                                            txId: tx.id,
                                          ),
                                        );
                                      }
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: c.sage,
                                      foregroundColor: c.onPrimary,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    child: const Text(
                                      'Approve to Ledger',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: SizedBox(
                                  height: 36,
                                  child: OutlinedButton(
                                    onPressed: () async {
                                      if (st.isReadOnlyPartnerView) {
                                        widget.onToast(st.partnerReadOnlyMessage);
                                        return;
                                      }
                                      await st.dismissPendingCapture(p.id);
                                      widget.onToast(
                                        'Dismissed pending capture',
                                      );
                                    },
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: c.ink,
                                      side: BorderSide(color: c.border),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    child: const Text(
                                      'Dismiss',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    )),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // BYOK AI Receipt Scanner + Twin-Alert Simulator
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'BYOK AI Receipt Scanner',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Model: ${st.settings.ocrModel} • OS Keystore',
                          style: TextStyle(fontSize: 11, color: c.ink2),
                        ),
                      ],
                    ),
                  ),
                  NaivesMascot(
                    mood: MascotMood.importDetective,
                    persona: st.activeMascotPersona,
                    size: 52,
                    preferLineSticker: st.settings.preferLineSticker,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        if (st.isReadOnlyPartnerView) {
                          widget.onToast(st.partnerReadOnlyMessage);
                          return;
                        }
                        widget.onOpenQuickRecord(presetType: TxType.expense);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.sage,
                        foregroundColor: c.onPrimary,
                        elevation: 0,
                      ),
                      icon: const Icon(
                        Icons.document_scanner_outlined,
                        size: 16,
                      ),
                      label: const Text(
                        'Scan Receipt',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        if (st.isReadOnlyPartnerView) {
                          widget.onToast(st.partnerReadOnlyMessage);
                          return;
                        }
                        final merged = await st.simulateTwinBriAlert();
                        if (merged != null) {
                          widget.onToast(
                            'Twin BRImo + KK BRI merged into 1 inbox item: ${merged.parsedMerchant}',
                          );
                        }
                      },
                      child: const Text(
                        'Test BRImo Dedupe',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // RFC-4180 Indonesian Bank / CC CSV Importer
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'RFC-4180 Indonesian CSV Importer',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Handles quoted commas ("PLANET BAN, Ceger"), trailing decimals (Rp 41.062,00), and SHA-256 UNIQUE dedupe.',
                style: TextStyle(fontSize: 11, color: c.ink2),
              ),
              const SizedBox(height: 10),
              AccountDropdownField(
                accounts: activeAccs,
                selectedId: _csvAccId,
                positions: st.computed.positions,
                masked: st.settings.privacyMode,
                label: 'Target Account',
                onSelected: (v) => setState(() => _csvAccId = v),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _csvCtrl,
                maxLines: 4,
                style: NaivesTheme.tabular(
                  context,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: c.ink2,
                ),
                decoration: const InputDecoration(
                  labelText: 'Paste Bank / CC CSV Rows',
                  contentPadding: EdgeInsets.fromLTRB(12, 16, 12, 12),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton(
                  onPressed: () async {
                    if (st.isReadOnlyPartnerView) {
                      widget.onToast(st.partnerReadOnlyMessage);
                      return;
                    }
                    final res = await st.importBankCsv(
                      rawCsv: _csvCtrl.text,
                      accountId: _csvAccId,
                    );
                    widget.onToast(
                      'Imported ${res.added} row(s), skipped ${res.skipped} duplicate(s)',
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: c.sage,
                    foregroundColor: c.onPrimary,
                    elevation: 0,
                  ),
                  child: const Text(
                    'Import & Dedupe CSV',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVaultSub(BuildContext context) {
    final c = NaivesColors.of(context);
    final st = widget.store;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _VaultSectionHeader('HOUSEHOLD & SYNC'),
        HouseholdSyncCard(
          store: st,
          onToast: widget.onToast,
        ),
        const SizedBox(height: 16),

        const _VaultSectionHeader('DEVICE & AUTOMATION'),
        // Device & Notifications Health Card
        NaivesSemanticCard(
          stripColor: c.sage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          kIsWeb
                              ? 'Web PWA • Device & Sync Health'
                              : 'Xiaomi 15T • HyperOS 3.1 Health',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          kIsWeb
                              ? 'Local-first Drift SQLite (Wasm) + instant cloud sync on focus.'
                              : '4 WIB reminders: CC Due, Sunday review, 1st Close, and Pace alerts.',
                          style: TextStyle(fontSize: 10.5, color: c.ink2),
                        ),
                      ],
                    ),
                  ),
                  NaivesMascot(
                    mood: MascotMood.vaultZen,
                    persona: st.activeMascotPersona,
                    size: 46,
                    preferLineSticker: st.settings.preferLineSticker,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  'WIB Local Reminders',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
                subtitle: Text(
                  kIsWeb
                      ? 'Browser focus sync & reminder preview'
                      : 'Android 16 inexactAllowWhileIdle + Boot restore',
                  style: TextStyle(fontSize: 10.5, color: c.ink2),
                ),
                value: st.settings.notificationsEnabled,
                onChanged: (v) async {
                  if (v) await st.notifications.requestPermission();
                  await st.updateSettings(
                    st.settings.copyWith(notificationsEnabled: v),
                  );
                },
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        await st.notifications.requestPermission();
                        await st.notifications.sendTestReminder();
                        widget.onToast('Sent test WIB notification');
                      },
                      child: const Text(
                        'Test Alert',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: kIsWeb
                          ? () async {
                              final report = await st.syncHouseholdNow();
                              widget.onToast(
                                report.errorMessage ??
                                    (report.failedOps > 0
                                        ? 'Synced ${report.pushedOps}↑ / ${report.appliedRows}↓ (${report.failedOps} quarantined)'
                                        : 'Sync check: ${report.pushedOps}↑ / ${report.appliedRows}↓ (${report.reason})'),
                              );
                            }
                          : () {
                              st.autoCapture.openAppDetailsSettings();
                              widget.onToast(
                                'HyperOS: Battery Saver -> No restrictions • Autostart -> ON',
                              );
                            },
                      child: Text(
                        kIsWeb ? 'Check Sync' : 'HyperOS Battery',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Bank Auto-Capture & Alerts (preserves Android 16 2-step guide & status pill)
        NaivesSemanticCard(
          stripColor: c.indigo,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Bank Auto-Capture & Alerts',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  () {
                    final stInfo = _listenerStatus;
                    final String label;
                    final Color fg;
                    final Color bg;
                    if (kIsWeb ||
                        defaultTargetPlatform != TargetPlatform.android) {
                      label = 'Android Only';
                      fg = c.ink2;
                      bg = c.elevated;
                    } else if (stInfo == null) {
                      label = 'Checking…';
                      fg = c.ink2;
                      bg = c.elevated;
                    } else if (!stInfo.declared) {
                      label = 'Not in Clean APK';
                      fg = c.vermilion;
                      bg = c.vermilionBg;
                    } else if (stInfo.granted && st.settings.autoCaptureEnabled) {
                      label = 'Active & Listening';
                      fg = c.sage;
                      bg = c.sageBg;
                    } else {
                      label = 'Permission Needed';
                      fg = c.ochre;
                      bg = c.ochreBg;
                    }
                    return Container(
                      key: const ValueKey('auto_capture_status_pill'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: fg.withValues(alpha: 0.45)),
                      ),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                    );
                  }(),
                ],
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  'Opt-In Bank Notification Listener',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
                subtitle: Text(
                  'Whitelisted: BRImo, myBCA, Livin\', Krom, Jago, SeaBank, GoPay, ShopeePay, OVO, DANA -> Approval Inbox only.',
                  style: TextStyle(fontSize: 10.5, color: c.ink2),
                ),
                value: st.settings.autoCaptureEnabled,
                onChanged: (v) async {
                  await st.updateSettings(
                    st.settings.copyWith(autoCaptureEnabled: v),
                  );
                  await _refreshAutoCaptureStatus(drain: v);
                  if (!mounted) return;
                  widget.onToast(
                    v
                        ? (kIsWeb
                            ? 'Auto-Capture preference saved (live notification listener runs on Android app)'
                            : 'Auto-Capture ON — follow the 2-step Android 16 / HyperOS guide below')
                        : 'Auto-Capture OFF (App remains 100% functional)',
                  );
                },
              ),
              if (st.settings.autoCaptureEnabled)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!kIsWeb &&
                          defaultTargetPlatform == TargetPlatform.android &&
                          (_listenerStatus?.declared == false))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            'This APK was built without the Notification Listener service. Install the standard release APK (auto-capture enabled) so "naives accountant" appears in Notification Access.',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: c.vermilion,
                            ),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            'Android 16 / HyperOS 3.1: (1) Open App Info -> ⋮ Menu -> Allow restricted settings. (2) Open Notification Access -> toggle "naives accountant" ON.${(_listenerStatus?.queuedCount ?? 0) > 0 ? ' (${_listenerStatus!.queuedCount} queued)' : ''}',
                            style: TextStyle(fontSize: 10.5, color: c.ink2),
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () =>
                                  st.autoCapture.openAppDetailsSettings(),
                              child: const Text(
                                '1. Allow Restricted (A16)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => st.autoCapture
                                  .openNotificationListenerSettings(),
                              child: const Text(
                                '2. Notification Access',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          onPressed: () async {
                            await _refreshAutoCaptureStatus(drain: true);
                            if (!mounted) return;
                            final info = _listenerStatus;
                            if (info == null || !info.supported) {
                              widget.onToast(
                                'Notification listener runs on the Android APK.',
                              );
                            } else if (!info.declared) {
                              widget.onToast(
                                'Listener service missing in this clean APK.',
                              );
                            } else if (info.granted) {
                              widget.onToast(
                                'Notification Access active & listening.',
                              );
                            } else {
                              widget.onToast(
                                'Still waiting for Notification Access toggle in Android Settings.',
                              );
                            }
                          },
                          icon: const Icon(Icons.refresh_rounded, size: 14),
                          label: const Text(
                            'Check Status',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        const _VaultSectionHeader('BOOKS, BACKUP & APPEARANCE'),
        // Security, BYOK Keystore & Encrypted Backup
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const HankoSeal(glyph: '印', size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Vault, Security & Appearance',
                      style: NaivesTypography.display(
                        context,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: () => _showBackupDialog(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: c.sage,
                          foregroundColor: c.onPrimary,
                          elevation: 0,
                        ),
                        icon: const Icon(Icons.lock_outline_rounded, size: 16),
                        label: const Text(
                          'Backup',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: () => _showRestoreDialog(context),
                        icon: const Icon(Icons.restore_rounded, size: 16),
                        label: const Text(
                          'Restore',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(color: c.border, height: 1),
              const SizedBox(height: 8),
              _PrefRow(
                'Biometric App Lock',
                _ActionChip(
                  label: st.settings.biometricLock ? 'ON' : 'OFF',
                  onTap: () => st.updateSettings(
                    st.settings.copyWith(
                      biometricLock: !st.settings.biometricLock,
                    ),
                  ),
                ),
              ),
              _PrefRow(
                'BYOK Vision OCR (${st.settings.ocrModel})',
                _ActionChip(
                  label: 'Configure',
                  onTap: () => _showOcrConfigDialog(context),
                ),
              ),
              _PrefRow(
                'Categories, Caps & Flags',
                _ActionChip(
                  label: 'Manage',
                  onTap: () => showCategoryManagerSheet(
                    context,
                    store: st,
                    onToast: widget.onToast,
                  ),
                ),
              ),
              _PrefRow(
                'Recurring Bills & Rules',
                _ActionChip(
                  label: 'Manage',
                  onTap: () => showRecurringManagerSheet(
                    context,
                    store: st,
                    onToast: widget.onToast,
                  ),
                ),
              ),
              _PrefRow(
                'Sinking Funds & Goals',
                _ActionChip(
                  label: 'Manage',
                  onTap: () => showSavingsGoalsSheet(
                    context,
                    store: st,
                    onToast: widget.onToast,
                  ),
                ),
              ),
              _PrefRow(
                'Theme (Washi / Sumi)',
                _ActionChip(
                  label: st.settings.isSumiDark ? 'Sumi Dark' : 'Washi Light',
                  onTap: st.toggleTheme,
                ),
              ),
              _PrefRow(
                'Mascot Style',
                _ActionChip(
                  label: st.settings.preferLineSticker
                      ? 'LINE Stickers'
                      : 'v3 SVG',
                  onTap: st.toggleMascotStyle,
                ),
              ),
              _PrefRow(
                'Privacy Mask',
                _ActionChip(
                  label: st.settings.privacyMode ? 'MASKED' : 'VISIBLE',
                  onTap: st.togglePrivacy,
                ),
              ),
              const SizedBox(height: 4),
              Divider(color: c.border, height: 1),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  'Legacy E2E Bundle Export',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
                subtitle: Text(
                  'Offline AES-256-GCM JSON export flag (separate from Supabase sync).',
                  style: TextStyle(fontSize: 10.5, color: c.ink2),
                ),
                value: st.settings.householdSyncEnabled,
                onChanged: (v) async {
                  await st.updateSettings(
                    st.settings.copyWith(householdSyncEnabled: v),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _buildMascotSub(context),
        const SizedBox(height: 16),

        const _VaultSectionHeader('DIAGNOSTICS & DANGER ZONE'),
        Builder(
          builder: (ctx) {
            final insets = readWebSafeAreaInsets();
            final mediaSize = MediaQuery.sizeOf(ctx);
            final modeLabel = !kIsWeb
                ? 'Native Mobile App'
                : (insets.isIosStandalone ? 'iOS Standalone PWA' : 'Web Browser');
            final diagLine = kIsWeb
                ? 'Web PWA: $modeLabel • Viewport ${insets.innerW}×${insets.innerH} (Screen ${insets.screenH}) • SafeArea T${insets.top.round()}/B${insets.bottom.round()}'
                : '$modeLabel • Viewport ${mediaSize.width.round()}×${mediaSize.height.round()}';
            return NaivesSemanticCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Build & Diagnostics',
                    style: NaivesTypography.uiText(
                      ctx,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: c.ink2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Version: v6.1.0+610 • Schema: v${st.cloudSchemaVersion > 0 ? st.cloudSchemaVersion : 'local'}',
                    style: NaivesTypography.money(
                      ctx,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    diagLine,
                    style: NaivesTypography.uiText(
                      ctx,
                      fontSize: 10,
                      color: c.ink3,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 12),

        // Protected Collapsible Danger Zone
        NaivesSemanticCard(
          stripColor: c.vermilion,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                key: const ValueKey('vault_danger_zone_toggle'),
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _dangerZoneExpanded = !_dangerZoneExpanded);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 19,
                        color: c.vermilion,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Danger Zone',
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: c.vermilion,
                              ),
                            ),
                            Text(
                              'Reset books or load sample data',
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 10.5,
                                color: c.ink2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        _dangerZoneExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: c.ink2,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
              if (_dangerZoneExpanded)
                Container(
                  key: const ValueKey('vault_danger_zone_content'),
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.only(top: 10),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final hasCloud =
                                st.householdSession?.hasHousehold == true;
                            final choice = await showKakeiboModalSheet<String>(
                              context: context,
                              title: 'Start Fresh from Zero?',
                              subtitle: hasCloud
                                  ? 'Choose whether to clear only this device or wipe ALL dummy/test data from the shared ${HouseholdIdentity.defaultHouseholdName} cloud database too (bumps ledger epoch so partner devices auto-clear).'
                                  : 'Clears all local transactions, cicilan, holdings, and resets all opening balances to Rp 0.',
                              isDanger: true,
                              builder: (dCtx) => Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (hasCloud) ...[
                                    ElevatedButton(
                                      onPressed: () =>
                                          Navigator.of(dCtx).pop('cloud'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: c.vermilion,
                                        foregroundColor: Colors.white,
                                      ),
                                      child: const Text('Local + Cloud'),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                  OutlinedButton(
                                    onPressed: () =>
                                        Navigator.of(dCtx).pop('local'),
                                    child: const Text('Local Only'),
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: () => Navigator.of(dCtx).pop(),
                                    child: const Text('Cancel'),
                                  ),
                                ],
                              ),
                            );
                            if (choice == 'local') {
                              await st.resetBooks(includeDemoData: false);
                              widget.onToast(
                                'Started fresh local books (Rp 0 opening balances)',
                              );
                            } else if (choice == 'cloud') {
                              try {
                                await st.resetBooks(
                                  includeDemoData: false,
                                  resetCloudHousehold: true,
                                );
                                widget.onToast(
                                  'Cleared local + cloud household cleanly (epoch #${st.ledgerEpoch})',
                                );
                              } catch (e) {
                                widget.onToast('Cloud reset failed: $e');
                              }
                            }
                          },
                          child: const Text('Start Fresh Books'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final confirm = await showKakeiboModalSheet<bool>(
                              context: context,
                              title: 'Load Dummy Demo Data?',
                              subtitle:
                                  'Replaces local books with sample Indonesian demo transactions. Do NOT use on your live household books.',
                              isDanger: true,
                              builder: (dCtx) => Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () =>
                                          Navigator.of(dCtx).pop(false),
                                      child: const Text('Cancel'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ElevatedButton(
                                      onPressed: () =>
                                          Navigator.of(dCtx).pop(true),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: c.vermilion,
                                        foregroundColor: Colors.white,
                                      ),
                                      child: const Text('Load Demo'),
                                    ),
                                  ),
                                ],
                              ),
                            );
                            if (confirm == true) {
                              await st.resetBooks(includeDemoData: true);
                              widget.onToast('Loaded local sample demo data');
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: c.vermilion,
                            backgroundColor: c.vermilionBg,
                            side: BorderSide(color: c.vermilion),
                          ),
                          child: const Text('Load Demo Data'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMascotSub(BuildContext context) {
    final c = NaivesColors.of(context);
    final st = widget.store;
    const stickers = [
      (MascotMood.overviewCalm, 'Overview'),
      (MascotMood.cashAlert, 'CC Alert'),
      (MascotMood.portfolioGrow, 'Portfolio'),
      (MascotMood.importDetective, 'OCR Scan'),
      (MascotMood.vaultZen, 'Vault Zen'),
      (MascotMood.quickLog, 'Quick Log'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NaivesSemanticCard(
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '3D FLOATING CHIBI HERO',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: c.ink2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: st.openSplash,
                    child: Text(
                      'Launch Splash',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: c.sage,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              NaivesSplashHero(
                persona: st.activeMascotPersona,
                size: 168,
              ),
              const SizedBox(height: 6),
              Text(
                switch (st.activeMascotPersona) {
                  MascotPersona.household =>
                    'Vian & Marshella • Household Duo (Consolidated)',
                  MascotPersona.marshella =>
                    'Marshella • Partner Persona (Web PWA)',
                  MascotPersona.vian =>
                    'Comma Hair • Right-Cheek Mole • One Rolled Sleeve',
                },
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: c.ink,
                ),
              ),
              Text(
                'Zero-gravity diagonal pose with swirling banknotes & gold coins',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10.5, color: c.ink2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '6 Functional LINE Stickers',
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
                  _ActionChip(
                    label: st.settings.preferLineSticker
                        ? 'LINE WebP'
                        : 'v3 SVG',
                    onTap: st.toggleMascotStyle,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.88,
                children: stickers.map((s) {
                  return Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: c.elevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.border),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        NaivesMascot(
                          mood: s.$1,
                          persona: st.activeMascotPersona,
                          size: 62,
                          preferLineSticker: st.settings.preferLineSticker,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        NaivesSemanticCard(
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: NaivesMascot(
                  mood: MascotMood.appIcon,
                  persona: st.activeMascotPersona,
                  size: 56,
                  preferLineSticker: false,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kIsWeb
                          ? 'PWA & Adaptive App Icon'
                          : 'Android Adaptive Icon (HyperOS 3.1)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      kIsWeb
                          ? '66% safe-zone centered bust on #0C0E11 Sumi canvas — crisp on iPhone Home Screen & desktop dock.'
                          : '66% safe-zone centered bust on #14161A Sumi ledger grid — zero squircle clipping on Xiaomi 15T.',
                      style: TextStyle(fontSize: 10.5, color: c.ink2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showSptFxDialog(BuildContext context, int currentFx) async {
    final fxCtrl = TextEditingController(
      text: IdrFormatters.formatInt(currentFx),
    );
    final result = await showKakeiboModalSheet<int?>(
      context: context,
      title: '31 Dec Kurs Tengah BI (USD/IDR)',
      subtitle: 'Override year-end exchange rate for SPT valuation',
      onDispose: fxCtrl.dispose,
      builder: (dCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: fxCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'USD / IDR Rate',
              hintText: 'e.g. 16.200',
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(dCtx).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    final v = IdrFormatters.readFormattedInt(fxCtrl.text);
                    Navigator.of(dCtx).pop(v > 0 ? v : null);
                  },
                  child: const Text('Apply'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(-1),
            child: const Text('Use Live FX'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    if (result == -1) {
      setState(() => _sptFxOverride = null);
      widget.onToast('Reset SPT FX rate to live USD/IDR');
    } else {
      setState(() => _sptFxOverride = result);
      widget.onToast(
        'Set 31 Dec SPT FX override: ${IdrFormatters.formatRp(result)}',
      );
    }
  }

  Future<void> _showBackupDialog(BuildContext context) async {
    final passCtrl = TextEditingController();
    final pass = await showKakeiboModalSheet<String>(
      context: context,
      title: 'Encrypted .naives.enc Backup',
      subtitle: 'AES-256-GCM envelope copied to clipboard',
      onDispose: passCtrl.dispose,
      builder: (dCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: passCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Backup Passphrase (>= 6 chars)',
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(dCtx).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(dCtx).pop(passCtrl.text),
                  child: const Text('Encrypt & Copy'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (pass == null || pass.trim().length < 6) return;
    final enc = await widget.store.exportEncryptedBackup(pass);
    await Clipboard.setData(ClipboardData(text: enc));
    widget.onToast(
      'Copied AES-256-GCM .naives.enc backup (${enc.length} chars) to clipboard!',
    );
  }

  Future<void> _showRestoreDialog(BuildContext context) async {
    final envCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final res = await showKakeiboModalSheet<({String env, String pass})>(
      context: context,
      title: 'Restore .naives.enc Backup',
      subtitle: 'Decrypts locally and replaces current device books',
      onDispose: () {
        envCtrl.dispose();
        passCtrl.dispose();
      },
      builder: (dCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: envCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Paste Encrypted JSON Envelope',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: passCtrl,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Passphrase'),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(dCtx).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(dCtx).pop(
                    (env: envCtrl.text, pass: passCtrl.text),
                  ),
                  child: const Text('Decrypt & Restore'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (res == null) return;
    try {
      await widget.store.restoreEncryptedBackup(res.env, res.pass);
      widget.onToast('Restored books cleanly from encrypted backup!');
    } catch (e) {
      widget.onToast('Restore failed: $e');
    }
  }

  Future<void> _showOcrConfigDialog(BuildContext context) async {
    final st = widget.store;
    final existingKey = await st.security.readOcrApiKey() ?? '';
    if (!context.mounted) return;
    final keyCtrl = TextEditingController(text: existingKey);
    final modelCtrl = TextEditingController(text: st.settings.ocrModel);
    var provider = st.settings.ocrProvider;

    await showKakeiboModalSheet<void>(
      context: context,
      title: 'BYOK Vision OCR (OS Keystore)',
      subtitle: 'API key stays strictly inside your device keystore',
      onDispose: () {
        keyCtrl.dispose();
        modelCtrl.dispose();
      },
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NaivesSegmentBar(
              labels: const ['Google Gemini', 'OpenRouter'],
              selectedIndex: provider == 'openrouter' ? 1 : 0,
              onChanged: (idx) => setState(
                () => provider = idx == 1 ? 'openrouter' : 'gemini',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: modelCtrl,
              decoration: const InputDecoration(
                labelText: 'Model ID',
                hintText: NaivesOcrService.defaultModel,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: keyCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'API Key (Stored in Keystore only)',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(dCtx).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () async {
                      await st.security.saveOcrApiKey(keyCtrl.text);
                      await st.updateSettings(st.settings.copyWith(
                        ocrProvider: provider,
                        ocrModel: modelCtrl.text.trim().isEmpty
                            ? NaivesOcrService.defaultModel
                            : modelCtrl.text.trim(),
                        ocrBaseUrl: provider == 'gemini'
                            ? 'https://generativelanguage.googleapis.com/v1beta'
                            : 'https://openrouter.ai/api/v1',
                      ));
                      if (dCtx.mounted) Navigator.of(dCtx).pop();
                      widget.onToast('Saved BYOK OCR settings to OS Keystore');
                    },
                    child: const Text('Save Key'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CloseStepRow extends StatelessWidget {
  const _CloseStepRow({required this.label, required this.trailing});
  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: c.ink),
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

class _SptRow extends StatelessWidget {
  const _SptRow(this.label, this.value, {this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: c.ink2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: NaivesTheme.tabular(
              context,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color ?? c.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _PrefRow extends StatelessWidget {
  const _PrefRow(this.label, this.trailing);
  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.ink),
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    super.key,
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
        height: 29,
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
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: accent ?? c.ink,
          ),
        ),
      ),
    );
  }
}

class _VaultSectionHeader extends StatelessWidget {
  const _VaultSectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 7),
      child: Text(
        title,
        style: NaivesTypography.uiText(
          context,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
          color: c.ink2,
        ),
      ),
    );
  }
}
