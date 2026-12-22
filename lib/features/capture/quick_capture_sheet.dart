import 'package:material_ui/material_ui.dart';
import '../../core/models/finance_models.dart';
import '../../core/money/money_math.dart';
import '../../core/state/fin_os_store.dart';

/// Thumb-zone <5s Quick Capture sheet (bottom-35% Xiaomi 15T ergonomics).
Future<void> showQuickCaptureModal(
  BuildContext context,
  FinOsStore store,
) async {
  final accounts = store.snapshot.accounts;
  if (accounts.isEmpty) return;

  final merchantCtrl = TextEditingController();
  final amountCtrl = TextEditingController();
  var txType = CashTxType.expense;
  var accountId = accounts.first.id;
  var toAccountId = accounts.length > 1 ? accounts[1].id : accounts.first.id;
  var category = 'Food & Dining';

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Quick Capture',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            SegmentedButton<CashTxType>(
              segments: const [
                ButtonSegment(
                  value: CashTxType.expense,
                  label: Text('Spend'),
                ),
                ButtonSegment(
                  value: CashTxType.income,
                  label: Text('Income'),
                ),
                ButtonSegment(
                  value: CashTxType.transfer,
                  label: Text('Move'),
                ),
                ButtonSegment(
                  value: CashTxType.investmentFunding,
                  label: Text('Invest'),
                ),
              ],
              selected: {txType},
              onSelectionChanged: (s) => setModalState(() {
                txType = s.first;
                if (txType == CashTxType.income) {
                  category = 'Salary';
                } else if (txType == CashTxType.investmentFunding) {
                  category = 'Investment Funding';
                } else if (txType == CashTxType.transfer) {
                  category = 'Transfer';
                } else {
                  category = 'Food & Dining';
                }
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountCtrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount (IDR)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: merchantCtrl,
              decoration: InputDecoration(
                labelText: txType == CashTxType.investmentFunding
                    ? 'Broker / RDN (e.g. Stockbit RDN)'
                    : 'Merchant / Note',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: accountId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: txType == CashTxType.income
                          ? 'To Account'
                          : 'Account',
                    ),
                    items: accounts
                        .map(
                          (a) => DropdownMenuItem(
                            value: a.id,
                            child: Text(a.name, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => accountId = v);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                if (txType == CashTxType.transfer)
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: toAccountId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'To Account'),
                      items: accounts
                          .map(
                            (a) => DropdownMenuItem(
                              value: a.id,
                              child: Text(
                                a.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setModalState(() => toAccountId = v);
                      },
                    ),
                  )
                else
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: category,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: (txType == CashTxType.income
                              ? const ['Salary', 'Freelance', 'Dividend', 'Bonus']
                              : txType == CashTxType.investmentFunding
                                  ? const ['Investment Funding']
                                  : const [
                                      'Food & Dining',
                                      'Transport',
                                      'Bills & Utilities',
                                      'Gadgets',
                                      'Shopping',
                                      'Health',
                                      'General',
                                    ])
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(c, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setModalState(() => category = v);
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: () async {
                  final amt =
                      MoneyMath.parseToMinor(amountCtrl.text, CurrencyCode.idr);
                  if (amt == null || amt <= 0) return;
                  final merchant = merchantCtrl.text.trim().isEmpty
                      ? category
                      : merchantCtrl.text.trim();
                  await store.addTransaction(
                    accountId: accountId,
                    toAccountId:
                        txType == CashTxType.transfer ? toAccountId : null,
                    type: txType,
                    amountMinor: amt,
                    currency: CurrencyCode.idr,
                    category: category,
                    merchant: merchant,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save Entry'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
