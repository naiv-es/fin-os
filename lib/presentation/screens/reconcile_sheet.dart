import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../mascot/naives_mascot.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../widgets/idr_input_formatter.dart';
import 'quick_record_sheet.dart';

/// Milestone 3 — Automatic Missing-Data Reconciliation Drawer ("Trace Gap Detector").
Future<void> showReconcileSheet(
  BuildContext context, {
  required NaivesStore store,
  required String accountId,
  required ToastCallback onToast,
}) {
  final acc = store.accountById(accountId);
  if (acc == null) return Future.value();
  if (store.isReadOnlyPartnerView || !store.canEditOwnedRecord(acc.ownerUserId)) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ReconcileSheetBody(
      store: store,
      account: acc,
      onToast: onToast,
    ),
  );
}

class _ReconcileSheetBody extends StatefulWidget {
  const _ReconcileSheetBody({
    required this.store,
    required this.account,
    required this.onToast,
  });

  final NaivesStore store;
  final Account account;
  final ToastCallback onToast;

  @override
  State<_ReconcileSheetBody> createState() => _ReconcileSheetBodyState();
}

class _ReconcileSheetBodyState extends State<_ReconcileSheetBody> {
  late final TextEditingController _actualCtrl;
  late final TextEditingController _noteCtrl;
  late int _actualIdr;

  @override
  void initState() {
    super.initState();
    final pos = widget.store.computed.positions[widget.account.id]!;
    _actualIdr = widget.account.accountType == AccountType.cc
        ? pos.statementDebtIdr
        : pos.balanceIdr;
    _actualCtrl = TextEditingController(
      text: IdrFormatters.formatInt(_actualIdr),
    );
    _noteCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _actualCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final diag = widget.store.diagnoseAccount(widget.account.id, _actualIdr);
    final isZeroDrift = diag.driftIdr == 0;

    return SafeArea(
      top: false,
      child: Container(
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
        child: SingleChildScrollView(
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
                          'Reconcile: ${widget.account.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Trace Gap Detector • Last checked ${widget.account.lastReconciledAt ?? 'never'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: c.ink2),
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
                    size: 48,
                    preferLineSticker: widget.store.settings.preferLineSticker,
                  ),
                ],
              ),
              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.elevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.account.accountType == AccountType.cc
                                ? 'BOOK STMT BILL'
                                : 'BOOK BALANCE',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: c.ink2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              IdrFormatters.formatRp(diag.bookBalanceIdr),
                              style: NaivesTheme.tabular(
                                context,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.elevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'COMPUTED DRIFT',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: c.ink2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              IdrFormatters.formatRp(
                                diag.driftIdr,
                                showPlus: true,
                              ),
                              style: NaivesTheme.tabular(
                                context,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: isZeroDrift ? c.sage : c.vermilion,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _actualCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [IdrThousandsInputFormatter()],
                style: NaivesTheme.tabular(
                  context,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
                decoration: const InputDecoration(
                  labelText: 'Actual Balance in Bank App (IDR)',
                ),
                onChanged: (v) {
                  setState(() => _actualIdr = IdrFormatters.readFormattedInt(v));
                },
              ),
              const SizedBox(height: 10),

              if (!isZeroDrift)
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: c.ochreBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.manage_search_rounded,
                            size: 15,
                            color: c.ochre,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'Missing-Data Detective Clues',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: c.ochre,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      if (diag.clues.isEmpty)
                        Text(
                          'No unposted recurring/cicilan/inbox matches found. Log missing entries or post an audited untraced drift plug.',
                          style: TextStyle(fontSize: 11.5, color: c.ink),
                        )
                      else
                        ...diag.clues.map(
                          (cl) => Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              '• ${cl.message}',
                              style: TextStyle(fontSize: 11.5, color: c.ink),
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: c.sageBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 16,
                        color: c.sage,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Zero drift! Books match bank statement to the exact rupiah.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: c.sage,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              if (!isZeroDrift) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Audit Note (optional)',
                    hintText: 'e.g. Unrecorded parking / cash snack',
                  ),
                ),
              ],
              const SizedBox(height: 14),

              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: c.ink,
                          side: BorderSide(color: c.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Close'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton(
                        onPressed: () async {
                          final adjTx = await widget.store.commitReconciliation(
                            accountId: widget.account.id,
                            actualBalanceIdr: _actualIdr,
                            note: _noteCtrl.text.trim(),
                          );
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                          if (adjTx == null) {
                            widget.onToast(
                              '${widget.account.name} verified at ${IdrFormatters.formatRp(_actualIdr)} (0 drift)',
                            );
                          } else {
                            widget.onToast(
                              'Reconciled ${widget.account.name} with audited drift plug (${IdrFormatters.formatRp(diag.driftIdr, showPlus: true)})',
                              onUndo: () => widget.store.deleteTransaction(adjTx),
                            );
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: c.sage,
                          foregroundColor: c.onPrimary,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          isZeroDrift
                              ? 'Mark Reconciled'
                              : 'Post Audited Drift Plug',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
