import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../../domain/uuid_v7.dart';
import '../../domain/wib_clock.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/idr_input_formatter.dart';
import 'quick_record_sheet.dart';

/// Create / Edit / Delete modal sheet for non-CC `LoanPayable` items
/// (KKB Car, Motorcycle, KPR Mortgage, Personal Payables).
/// Remaining principal is always derived from `loan_payment` ledger rows.
Future<void> showLoanPayableCrudSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  LoanPayable? editing,
}) {
  final nameCtrl = TextEditingController(text: editing?.name ?? '');
  final lenderCtrl = TextEditingController(text: editing?.lender ?? '');
  final principalCtrl = TextEditingController(
    text: editing != null
        ? IdrFormatters.formatInt(editing.initialPrincipalIdr)
        : '',
  );
  final monthlyCtrl = TextEditingController(
    text: (editing?.monthlyPaymentIdr ?? 0) > 0
        ? IdrFormatters.formatInt(editing!.monthlyPaymentIdr)
        : '',
  );
  final totalMonthsCtrl = TextEditingController(
    text: (editing?.totalMonths ?? 12).toString(),
  );
  final dueCtrl = TextEditingController(
    text: (editing?.dueDay ?? 10).toString(),
  );
  final aprCtrl = TextEditingController(
    text: (editing?.interestRateBps ?? 0) > 0
        ? (editing!.interestRateBps / 100.0).toStringAsFixed(2)
        : '',
  );
  final noteCtrl = TextEditingController(text: editing?.note ?? '');

  var loanType = editing?.loanType ?? LoanType.autoLoan;
  var maturityTier = editing?.maturityTier ?? MaturityTier.longTerm;
  var startDate = editing?.startDate ?? store.clock.todayIso();
  var linkedAssetId = editing?.linkedAssetId;
  var visibility = editing?.visibility ?? RecordVisibility.shared;
  var isPaidOff = editing?.isPaidOff ?? false;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = NaivesColors.of(ctx);
        final assets = store.visibleFixedAssets
            .where((a) => !a.isArchived)
            .toList();
        final validLinkedAssetId =
            assets.any((a) => a.id == linkedAssetId) ? linkedAssetId : null;

        return SafeArea(
          top: false,
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.90,
            ),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: c.borderStrong)),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              18 + MediaQuery.of(ctx).viewInsets.bottom,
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
                  Text(
                    editing != null ? 'Edit Loan / Payable' : 'Add Loan / Payable',
                    style: NaivesTypography.display(
                      ctx,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Remaining principal is automatically derived from your posted loan payments.',
                    style: NaivesTypography.uiText(
                      ctx,
                      fontSize: 11,
                      color: c.ink2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Loan / Payable Name',
                      hintText: 'e.g. KKB HRV / KPR Rumah / Pinjaman Keluarga',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: lenderCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Lender',
                            hintText: 'BCA Finance / Mandiri',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<LoanType>(
                          isExpanded: true,
                          initialValue: loanType,
                          decoration: const InputDecoration(labelText: 'Type'),
                          items: LoanType.values
                              .map(
                                (t) => DropdownMenuItem(
                                  value: t,
                                  child: Text(
                                    t.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => loanType = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: principalCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [IdrThousandsInputFormatter()],
                          decoration: const InputDecoration(
                            labelText: 'Initial Principal (Rp)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: monthlyCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [IdrThousandsInputFormatter()],
                          decoration: const InputDecoration(
                            labelText: 'Monthly Payment (Rp)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: totalMonthsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Tenor (mo)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: dueCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Due Day',
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 4,
                        child: TextField(
                          controller: aprCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'APR % (opt)',
                            hintText: '6.5',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<MaturityTier>(
                          isExpanded: true,
                          initialValue: maturityTier,
                          decoration:
                              const InputDecoration(labelText: 'Maturity'),
                          items: MaturityTier.values
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(
                                    m.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => maturityTier = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: DateTime.tryParse(startDate) ??
                                  store.clock.nowWib(),
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2040),
                            );
                            if (picked != null) {
                              setState(() {
                                startDate = WibClock.formatIsoDate(picked);
                              });
                            }
                          },
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Start Date',
                            ),
                            child: Text(
                              startDate,
                              style: NaivesTheme.tabular(ctx, fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (assets.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String?>(
                      isExpanded: true,
                      initialValue: validLinkedAssetId,
                      decoration: const InputDecoration(
                        labelText: 'Linked Collateral Asset (optional)',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('None (Unsecured Loan)'),
                        ),
                        ...assets.map(
                          (a) => DropdownMenuItem<String?>(
                            value: a.id,
                            child: Text(
                              a.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => linkedAssetId = v),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Note (optional)',
                      hintText: 'Contract ref, penalty info, etc.',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Visibility:',
                        style: TextStyle(fontSize: 11.5, color: c.ink2),
                      ),
                      for (final v in RecordVisibility.values)
                        ChoiceChip(
                          label: Text(
                            v.label,
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: visibility == v,
                          onSelected: (_) => setState(() => visibility = v),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                  if (editing != null)
                    Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          'Mark as Paid Off',
                          style: NaivesTypography.uiText(
                            ctx,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        value: isPaidOff,
                        activeThumbColor: c.sage,
                        onChanged: (v) => setState(() => isPaidOff = v),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (editing != null) ...[
                        OutlinedButton(
                          onPressed: () async {
                            await store.deleteLoanPayable(editing.id);
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                            onToast(
                              'Deleted loan ${editing.name}',
                              onUndo: () => store.saveLoanPayable(editing),
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: c.vermilion,
                            side: BorderSide(color: c.vermilion),
                          ),
                          child: const Text('Delete'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () async {
                            final name = nameCtrl.text.trim();
                            final principal = IdrFormatters.readFormattedInt(
                              principalCtrl.text,
                            );
                            if (name.isEmpty) {
                              onToast('Loan name required');
                              return;
                            }
                            if (principal <= 0) {
                              onToast('Enter initial principal > 0');
                              return;
                            }
                            final monthly = IdrFormatters.readFormattedInt(
                              monthlyCtrl.text,
                            );
                            final months =
                                (int.tryParse(totalMonthsCtrl.text.trim()) ??
                                        12)
                                    .clamp(1, 600);
                            final dueRaw = int.tryParse(dueCtrl.text.trim());
                            final dueDay = dueRaw?.clamp(1, 31);
                            final aprPct = double.tryParse(
                              aprCtrl.text.trim().replaceAll(',', '.'),
                            );
                            final aprBps = aprPct != null && aprPct >= 0
                                ? (aprPct * 100).round()
                                : 0;
                            final nowTs = store.clock.nowIsoTimestamp();

                            final obj = LoanPayable(
                              id: editing?.id ?? UuidV7.generate(),
                              name: name,
                              lender: lenderCtrl.text.trim(),
                              loanType: loanType,
                              maturityTier: maturityTier,
                              initialPrincipalIdr: principal,
                              monthlyPaymentIdr: monthly,
                              interestRateBps: aprBps,
                              totalMonths: months,
                              dueDay: dueDay,
                              startDate: startDate,
                              linkedAssetId: validLinkedAssetId,
                              note: noteCtrl.text.trim(),
                              isPaidOff: isPaidOff,
                              createdAt: editing?.createdAt ?? nowTs,
                              updatedAt: nowTs,
                              householdId: editing?.householdId,
                              ownerUserId: editing?.ownerUserId,
                              visibility: visibility,
                              createdByUserId: editing?.createdByUserId,
                              createdByName: editing?.createdByName ?? '',
                            );
                            await store.saveLoanPayable(obj);
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                            onToast(
                              '${editing != null ? 'Updated' : 'Added'} ${obj.name}',
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: c.onPrimary,
                          ),
                          child: Text(
                            editing != null ? 'Save Loan' : 'Create Loan',
                            style: const TextStyle(fontWeight: FontWeight.w800),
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
      },
    ),
  );
}
