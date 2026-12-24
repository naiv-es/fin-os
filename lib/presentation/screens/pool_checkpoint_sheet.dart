import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../mascot/naives_mascot.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/idr_input_formatter.dart';
import 'quick_record_sheet.dart';

/// 30-second Main Cash Pool checkpoint sheet.
/// Lets users enter real balances from their pooled banks/wallets, previews
/// book vs actual drift, and posts at most ONE audited `reconciliation_adj`
/// row on the pool master account. Header KPIs and action buttons stay pinned
/// above and below the scrollable account list for effortless one-hand use.
Future<void> showPoolCheckpointSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
}) {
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
  final _noteCtrl = TextEditingController();
  late final List<Account> _pooledAccounts;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _pooledAccounts = widget.store.visiblePooledAccounts;
    final positions = widget.store.computed.positions;
    for (final a in _pooledAccounts) {
      final bal = positions[a.id]?.balanceIdr ?? 0;
      _accCtrls[a.id] = TextEditingController(
        text: bal == 0 ? '0' : IdrFormatters.formatInt(bal),
      );
    }
  }

  @override
  void dispose() {
    for (final ctrl in _accCtrls.values) {
      ctrl.dispose();
    }
    _noteCtrl.dispose();
    super.dispose();
  }

  int _readSignedInt(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    final isNeg = trimmed.startsWith('-');
    final mag = IdrFormatters.readFormattedInt(trimmed);
    return isNeg ? -mag : mag;
  }

  int get _actualTotalPoolIdr {
    var total = 0;
    for (final a in _pooledAccounts) {
      total += _readSignedInt(_accCtrls[a.id]?.text ?? '');
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final bookTotal = widget.store.computed.pooledCashIdr;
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
                        'Enter real balances across your pooled cash accounts. Any net gap posts one audited drift entry.',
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
            const SizedBox(height: 12),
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
                    if (_pooledAccounts.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.elevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: c.border),
                        ),
                        child: Text(
                          'No pooled liquid accounts yet. Tap + Pool Setup or enable "Include in Main Cash Pool" on a bank/wallet.',
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 12,
                            color: c.ink2,
                          ),
                        ),
                      )
                    else
                      for (final a in _pooledAccounts)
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
                                      a.isPoolMaster
                                          ? '💧'
                                          : a.accountType == AccountType.ewallet
                                              ? '📱'
                                              : a.accountType ==
                                                      AccountType.cash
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
                                            'Book ${IdrFormatters.formatRp(book)}',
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
                                      width: 132,
                                      child: TextField(
                                        controller: _accCtrls[a.id],
                                        keyboardType: const TextInputType
                                            .numberWithOptions(
                                          signed: true,
                                        ),
                                        inputFormatters: [
                                          IdrThousandsInputFormatter(),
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
                    const SizedBox(height: 4),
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
                                  widget.store.activePoolMaster ??
                                      await widget.store
                                          .ensureMainCashPoolAccount();
                              final actualByAcc = <String, int>{
                                for (final a in _pooledAccounts)
                                  a.id: _readSignedInt(
                                    _accCtrls[a.id]?.text ?? '',
                                  ),
                              };
                              final total = _pooledAccounts.isEmpty
                                  ? bookTotal
                                  : actualTotal;
                              final adj =
                                  await widget.store.commitPoolCheckpoint(
                                poolMaster: poolMaster,
                                actualTotalPoolIdr: total,
                                actualBalancesByAccountId: actualByAcc,
                                note: _noteCtrl.text.trim(),
                              );
                              if (!context.mounted) return;
                              Navigator.of(context).pop();
                              if (adj != null) {
                                widget.onToast(
                                  'Pool checkpoint saved ($driftPrefix${IdrFormatters.formatCompactRp(drift)} drift traced)',
                                  onUndo: () =>
                                      widget.store.deleteTransaction(adj),
                                );
                              } else {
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
