import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../mascot/naives_mascot.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/idr_input_formatter.dart';
import '../motion/naives_motion.dart';
import 'quick_record_sheet.dart';

/// 30-second Main Cash Pool checkpoint sheet.
/// Defaults to **Combined Total** (ONE signed balance field for all real pooled
/// banks/wallets combined) and also offers **Per-Bank Sum** (lists ONLY real
/// bank/e-wallet/cash accounts — NEVER the virtual `isPoolMaster` delta account).
Future<void> showPoolCheckpointSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
}) {
  if (store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future<void>.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _PoolCheckpointSheetBody(
      store: store,
      onToast: onToast,
    ),
  );
}

class _PoolCheckpointSheetBody extends StatefulWidget {
  const _PoolCheckpointSheetBody({
    required this.store,
    required this.onToast,
  });

  final NaivesStore store;
  final ToastCallback onToast;

  @override
  State<_PoolCheckpointSheetBody> createState() =>
      _PoolCheckpointSheetBodyState();
}

class _PoolCheckpointSheetBodyState extends State<_PoolCheckpointSheetBody> {
  final Map<String, TextEditingController> _accCtrls = {};
  late final TextEditingController _combinedCtrl;
  final _noteCtrl = TextEditingController();
  late final List<Account> _realPooledAccounts;
  int _modeIndex = 0; // 0 = Combined Total, 1 = Per-Bank Sum
  bool _saving = false;

  int get _ownBookTotal {
    final positions = widget.store.computed.positions;
    var total = 0;
    for (final a in widget.store.ownPooledAccounts) {
      total += positions[a.id]?.balanceIdr ?? 0;
    }
    return total;
  }

  @override
  void initState() {
    super.initState();
    final bookTotal = _ownBookTotal;
    _combinedCtrl = TextEditingController(
      text: IdrFormatters.formatSignedInt(bookTotal),
    );
    // Exclude virtual `isPoolMaster` delta account and partner-owned accounts.
    _realPooledAccounts = widget.store.ownPooledAccounts
        .where((a) => !a.isPoolMaster)
        .toList();
    final positions = widget.store.computed.positions;
    for (final a in _realPooledAccounts) {
      final bal = positions[a.id]?.balanceIdr ?? 0;
      _accCtrls[a.id] = TextEditingController(
        text: IdrFormatters.formatSignedInt(bal),
      );
    }
    if (_realPooledAccounts.isEmpty) {
      _modeIndex = 0;
    }
  }

  @override
  void dispose() {
    _combinedCtrl.dispose();
    for (final ctrl in _accCtrls.values) {
      ctrl.dispose();
    }
    _noteCtrl.dispose();
    super.dispose();
  }

  int _readSignedInt(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == '-') return 0;
    final isNeg = trimmed.startsWith('-');
    final mag = IdrFormatters.readFormattedInt(trimmed);
    return isNeg ? -mag : mag;
  }

  int get _actualTotalPoolIdr {
    if (_modeIndex == 0 || _realPooledAccounts.isEmpty) {
      return _readSignedInt(_combinedCtrl.text);
    }
    var total = 0;
    for (final a in _realPooledAccounts) {
      total += _readSignedInt(_accCtrls[a.id]?.text ?? '');
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final bookTotal = _ownBookTotal;
    final actualTotal = _actualTotalPoolIdr;
    final drift = actualTotal - bookTotal;
    final isZeroDrift = drift == 0;
    final driftColor = isZeroDrift
        ? c.sage
        : drift > 0
            ? c.sage
            : c.vermilion;
    final driftPrefix = drift > 0 ? '+' : '';

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: c.borderStrong)),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          18 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: c.borderStrong,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '30s Pool Checkpoint',
                        style: NaivesTypography.display(
                          context,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        "Reconciling ${widget.store.effectiveActorName}'s cash pool. Enter your real combined pooled cash (or per-bank balances).",
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 11,
                          color: c.ink2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                NaivesMascot(
                  mood: isZeroDrift
                      ? MascotMood.vaultZen
                      : MascotMood.importDetective,
                  persona: widget.store.activeMascotPersona,
                  size: 46,
                  preferLineSticker: widget.store.settings.preferLineSticker,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_realPooledAccounts.isNotEmpty) ...[
              NaivesSegmentBar(
                labels: const ['Combined Total', 'Per-Bank Sum'],
                selectedIndex: _modeIndex,
                onChanged: (i) => setState(() => _modeIndex = i),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    label: 'BOOK POOL',
                    value: IdrFormatters.formatRp(bookTotal),
                    valueColor: c.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MetricTile(
                    label: 'ACTUAL SUM',
                    value: IdrFormatters.formatRp(actualTotal),
                    valueColor: c.sage,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MetricTile(
                    label: 'DRIFT',
                    value: isZeroDrift
                        ? 'Rp 0'
                        : '$driftPrefix${IdrFormatters.formatCompactRp(drift)}',
                    valueColor: driftColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_modeIndex == 0 || _realPooledAccounts.isEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: c.elevated,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: c.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Actual Total Across All Pooled Banks & Wallets',
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Sum your m-banking/e-wallet apps right now (supports leading - if overdrawn). Virtual Main Cash Pool delta is netted automatically.',
                              style: TextStyle(fontSize: 10.5, color: c.ink2),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _combinedCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                signed: true,
                              ),
                              inputFormatters: [
                                SignedIdrThousandsInputFormatter(),
                              ],
                              textAlign: TextAlign.right,
                              style: NaivesTypography.money(
                                context,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Combined Actual Pool (Rp)',
                                prefixText: 'Rp ',
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      if ((widget.store.ownPoolMaster != null
                              ? (widget.store.computed
                                      .positions[
                                          widget.store.ownPoolMaster!.id]
                                      ?.balanceIdr ??
                                  0)
                              : 0) !=
                          0) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: c.ochreBg,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: c.ochre.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            'Main Cash Pool unallocated delta: ${IdrFormatters.formatRp(widget.store.computed.positions[widget.store.ownPoolMaster!.id]?.balanceIdr ?? 0)}. Enter each bank\'s real current balance below to compare their sum against Book Pool.',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: c.ochre,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                      for (final a in _realPooledAccounts)
                        Builder(
                          builder: (context) {
                            final book = widget
                                    .store.computed.positions[a.id]?.balanceIdr ??
                                0;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: c.elevated,
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(color: c.border),
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      a.accountType == AccountType.ewallet
                                          ? '📱'
                                          : a.accountType == AccountType.cash
                                              ? '💵'
                                              : '🏦',
                                      style: const TextStyle(fontSize: 16),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            a.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: NaivesTypography.uiText(
                                              context,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            'Ledger ${IdrFormatters.formatRp(book)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: NaivesTypography.money(
                                              context,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w500,
                                              color: c.ink2,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      width: 136,
                                      child: TextField(
                                        controller: _accCtrls[a.id],
                                        keyboardType: const TextInputType
                                            .numberWithOptions(
                                          signed: true,
                                        ),
                                        inputFormatters: [
                                          SignedIdrThousandsInputFormatter(),
                                        ],
                                        textAlign: TextAlign.right,
                                        style: NaivesTypography.money(
                                          context,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        decoration: const InputDecoration(
                                          prefixText: 'Rp ',
                                          isDense: true,
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 9,
                                          ),
                                        ),
                                        onChanged: (_) => setState(() {}),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      Text(
                        'Note: Virtual Main Cash Pool spending offset is already included in Book Pool.',
                        style: TextStyle(fontSize: 10, color: c.ink3),
                      ),
                    ],
                    const SizedBox(height: 8),
                    TextField(
                      controller: _noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Checkpoint Note (optional)',
                        hintText: 'e.g. Monthly m-banking check',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            setState(() => _saving = true);
                            try {
                              final poolMaster =
                                  widget.store.ownPoolMaster ??
                                      await widget.store
                                          .ensureMainCashPoolAccount();
                              final actualByAcc = _modeIndex == 1
                                  ? <String, int>{
                                      for (final a in _realPooledAccounts)
                                        a.id: _readSignedInt(
                                          _accCtrls[a.id]?.text ?? '',
                                        ),
                                    }
                                  : const <String, int>{};
                              final adj =
                                  await widget.store.commitPoolCheckpoint(
                                poolMaster: poolMaster,
                                actualTotalPoolIdr: actualTotal,
                                actualBalancesByAccountId: actualByAcc,
                                note: _noteCtrl.text.trim(),
                              );
                              if (!context.mounted) return;
                              HapticFeedback.mediumImpact();
                              Navigator.of(context).pop();
                              if (adj != null) {
                                widget.onToast(
                                  'Pool checkpoint saved ($driftPrefix${IdrFormatters.formatCompactRp(drift)} drift traced)',
                                  onUndo: () =>
                                      widget.store.deleteTransaction(adj),
                                );
                              } else {
                                HapticFeedback.lightImpact();
                                widget.onToast(
                                  'Pool verified — Rp 0 drift!',
                                );
                              }
                            } catch (e) {
                              if (mounted) setState(() => _saving = false);
                              widget.onToast('Checkpoint failed: $e');
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.sage,
                      foregroundColor: c.onPrimary,
                    ),
                    child: Text(
                      isZeroDrift ? 'Confirm Rp 0 Drift' : 'Save Checkpoint',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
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

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NaivesTypography.uiText(
              context,
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: c.ink3,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: NaivesTypography.money(
                context,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
