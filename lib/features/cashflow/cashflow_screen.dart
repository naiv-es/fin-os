import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/engine/ledger_engine.dart';
import '../../core/models/finance_models.dart';
import '../../core/money/money_math.dart';
import '../../core/state/fin_os_store.dart';
import '../../core/theme/fin_theme.dart';

class CashflowScreen extends StatefulWidget {
  const CashflowScreen({super.key, required this.store});

  final FinOsStore store;

  @override
  State<CashflowScreen> createState() => _CashflowScreenState();
}

class _CashflowScreenState extends State<CashflowScreen> {
  int _subTab = 0; // 0 = Wallets & CC, 1 = Cicilan, 2 = Ledger & Budgets

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final positions = store.accountPositions;
    final liquidAccounts =
        store.snapshot.accounts.where((a) => !a.type.isLiability).toList();
    final cardAccounts =
        store.snapshot.accounts.where((a) => a.type.isLiability).toList();

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: const Text(
            'Cashflow & Cards',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          actions: [
            if (_subTab == 0)
              TextButton.icon(
                onPressed: () => _showAddAccountSheet(context, store),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Account'),
              ),
            if (_subTab == 1)
              TextButton.icon(
                onPressed: cardAccounts.isEmpty
                    ? null
                    : () => _showAddCicilanSheet(context, store, cardAccounts),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Cicilan'),
              ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Wallets & CC')),
                  ButtonSegment(value: 1, label: Text('Cicilan')),
                  ButtonSegment(value: 2, label: Text('Ledger')),
                ],
                selected: {_subTab},
                onSelectionChanged: (s) => setState(() => _subTab = s.first),
              ),
              const SizedBox(height: 14),
              if (_subTab == 0) ...[
                const Text(
                  'Liquid Accounts',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                ...liquidAccounts.map((acc) {
                  final pos = positions[acc.id]!;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor:
                              FinColors.emerald.withValues(alpha: 0.14),
                          child: Icon(
                            acc.type == CashAccountType.bank
                                ? Icons.account_balance_outlined
                                : acc.type == CashAccountType.ewallet
                                    ? Icons.qr_code_2_rounded
                                    : Icons.payments_outlined,
                            color: FinColors.emerald,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          acc.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${acc.institution} • ${acc.type.label}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Text(
                          MoneyMath.format(pos.balanceMinor, acc.currency),
                          style: FinTextStyles.monoAmount(14),
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 12),
                const Text(
                  'Credit Cards & PayLater',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                ...cardAccounts.map((acc) {
                  final pos = positions[acc.id]!;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _CreditCardWidget(
                      pos: pos,
                      onPayCard: liquidAccounts.isEmpty
                          ? null
                          : () => _showPayCardSheet(
                                context,
                                store,
                                acc,
                                pos,
                                liquidAccounts,
                              ),
                    ),
                  );
                }),
              ] else if (_subTab == 1) ...[
                const Text(
                  'Active Cicilan / Installment Plans',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Full unpaid principal reduces CC limit & Net Worth immediately; posting each monthly bill charges your Monthly Budget without double-counting.',
                  style: TextStyle(fontSize: 12, color: FinColors.muted),
                ),
                const SizedBox(height: 12),
                if (store.snapshot.installments.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No active cicilan plans.'),
                    ),
                  )
                else
                  ...store.snapshot.installments.map((plan) {
                    final progress = plan.totalMonths > 0
                        ? (plan.paidMonths / plan.totalMonths).clamp(0.0, 1.0)
                        : 1.0;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      plan.title,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${plan.paidMonths}/${plan.totalMonths} mo',
                                    style: FinTextStyles.monoAmount(
                                      12,
                                      color: FinColors.cyan,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 7,
                                  color: FinColors.cyan,
                                  backgroundColor: FinColors.borderDark,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Remaining: ${MoneyMath.format(plan.remainingPrincipalMinor, CurrencyCode.idr)}',
                                        style: FinTextStyles.monoAmount(
                                          12,
                                          color: FinColors.coral,
                                        ),
                                      ),
                                      Text(
                                        '${MoneyMath.format(plan.monthlyPaymentMinor, CurrencyCode.idr)} / month',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: FinColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (plan.remainingMonths > 0)
                                    FilledButton.tonal(
                                      onPressed: () async {
                                        await store
                                            .postNextInstallment(plan.id);
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Posted monthly cicilan bill to statement & budget',
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      child: const Text('Post Next Bill'),
                                    )
                                  else
                                    const Chip(label: Text('Paid Off')),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
              ] else ...[
                // Budgets & Transactions
                const Text(
                  'Monthly Category Budgets',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: store.snapshot.budgets.map((b) {
                        final spent =
                            store.monthlyCategorySpend[b.category] ?? 0;
                        final ratio = b.monthlyLimitMinor > 0
                            ? (spent / b.monthlyLimitMinor).clamp(0.0, 1.0)
                            : 0.0;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    b.category,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  Text(
                                    '${MoneyMath.formatCompact(spent, CurrencyCode.idr)} / ${MoneyMath.formatCompact(b.monthlyLimitMinor, CurrencyCode.idr)}',
                                    style: FinTextStyles.monoAmount(12),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: ratio,
                                  minHeight: 6,
                                  color: ratio > 0.85
                                      ? FinColors.coral
                                      : FinColors.emerald,
                                  backgroundColor: FinColors.borderDark,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Recent Transactions',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (var i = 0;
                          i < store.snapshot.transactions.length;
                          i++) ...[
                        if (i > 0) const Divider(height: 1),
                        Builder(
                          builder: (context) {
                            final tx = store.snapshot.transactions[i];
                            final color = switch (tx.type) {
                              CashTxType.income => FinColors.emerald,
                              CashTxType.expense ||
                              CashTxType.installmentBill =>
                                FinColors.coral,
                              CashTxType.investmentFunding => FinColors.violet,
                              CashTxType.transfer ||
                              CashTxType.ccPayment =>
                                FinColors.cyan,
                            };
                            final prefix = tx.type == CashTxType.income
                                ? '+'
                                : (tx.type == CashTxType.expense ||
                                        tx.type == CashTxType.installmentBill)
                                    ? '-'
                                    : '';
                            return Dismissible(
                              key: ValueKey(tx.id),
                              direction: DismissDirection.endToStart,
                              onDismissed: (_) =>
                                  store.deleteTransaction(tx.id),
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 20),
                                color: FinColors.coral.withValues(alpha: 0.25),
                                child: const Icon(
                                  Icons.delete_outline,
                                  color: FinColors.coral,
                                ),
                              ),
                              child: ListTile(
                                title: Text(
                                  tx.merchant,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  '${tx.category} • ${tx.type.label} • ${DateFormat('dd MMM').format(tx.date)} • ${tx.source}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: Text(
                                  '$prefix${MoneyMath.format(tx.amountMinor, tx.currency)}',
                                  style:
                                      FinTextStyles.monoAmount(13, color: color),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ]),
          ),
        ),
      ],
    );
  }

  Future<void> _showAddAccountSheet(
    BuildContext context,
    FinOsStore store,
  ) async {
    final nameCtrl = TextEditingController();
    final instCtrl = TextEditingController();
    final balCtrl = TextEditingController(text: '0');
    final limitCtrl = TextEditingController(text: '20000000');
    var type = CashAccountType.bank;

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
                'Add Account / Card',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<CashAccountType>(
                isExpanded: true,
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Account Type'),
                items: CashAccountType.values
                    .map(
                      (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setModalState(() => type = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration:
                    const InputDecoration(labelText: 'Account Name (e.g. Mandiri)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: instCtrl,
                decoration: const InputDecoration(labelText: 'Institution'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: balCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: type.isLiability
                      ? 'Current Statement Debt (IDR)'
                      : 'Opening Balance (IDR)',
                ),
              ),
              if (type.isLiability) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: limitCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Credit Limit (IDR)'),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  if (nameCtrl.text.trim().isEmpty) return;
                  store.addAccount(
                    CashAccount(
                      id: 'acc_${DateTime.now().microsecondsSinceEpoch}',
                      name: nameCtrl.text.trim(),
                      institution: instCtrl.text.trim().isEmpty
                          ? type.label
                          : instCtrl.text.trim(),
                      type: type,
                      currency: CurrencyCode.idr,
                      openingBalanceMinor: MoneyMath.parseToMinor(
                            balCtrl.text,
                            CurrencyCode.idr,
                          ) ??
                          0,
                      creditLimitMinor: type.isLiability
                          ? (MoneyMath.parseToMinor(
                                limitCtrl.text,
                                CurrencyCode.idr,
                              ) ??
                              0)
                          : 0,
                    ),
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('Save Account'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAddCicilanSheet(
    BuildContext context,
    FinOsStore store,
    List<CashAccount> cards,
  ) async {
    final titleCtrl = TextEditingController();
    final totalCtrl = TextEditingController();
    final monthsCtrl = TextEditingController(text: '12');
    var cardId = cards.first.id;
    var category = 'Gadgets';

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
                'New Cicilan / Installment Plan',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: cardId,
                decoration: const InputDecoration(labelText: 'Card / PayLater'),
                items: cards
                    .map(
                      (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setModalState(() => cardId = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: titleCtrl,
                decoration:
                    const InputDecoration(labelText: 'Item (e.g. Laptop 0% 12x)'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: totalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Total Principal (IDR)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: monthsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Tenor (mo)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  final total = MoneyMath.parseToMinor(
                    totalCtrl.text,
                    CurrencyCode.idr,
                  );
                  final months = int.tryParse(monthsCtrl.text.trim()) ?? 0;
                  if (titleCtrl.text.trim().isEmpty ||
                      total == null ||
                      total <= 0 ||
                      months <= 0) {
                    return;
                  }
                  store.addInstallmentPlan(
                    accountId: cardId,
                    title: titleCtrl.text,
                    totalPrincipalMinor: total,
                    totalMonths: months,
                    category: category,
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('Create Cicilan Plan'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showPayCardSheet(
    BuildContext context,
    FinOsStore store,
    CashAccount card,
    AccountPosition pos,
    List<CashAccount> liquidAccounts,
  ) async {
    final amtCtrl =
        TextEditingController(text: pos.statementDebtMinor.toString());
    var fromId = liquidAccounts.first.id;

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
              Text(
                'Pay ${card.name}',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: fromId,
                decoration:
                    const InputDecoration(labelText: 'Pay From Bank/Wallet'),
                items: liquidAccounts
                    .map(
                      (a) => DropdownMenuItem(value: a.id, child: Text(a.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setModalState(() => fromId = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Payment Amount (IDR)'),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  final amt = MoneyMath.parseToMinor(
                    amtCtrl.text,
                    CurrencyCode.idr,
                  );
                  if (amt == null || amt <= 0) return;
                  store.payCreditCard(
                    fromLiquidAccountId: fromId,
                    toCardAccountId: card.id,
                    amountMinor: amt,
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('Record Card Payment'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreditCardWidget extends StatelessWidget {
  const _CreditCardWidget({required this.pos, required this.onPayCard});

  final AccountPosition pos;
  final VoidCallback? onPayCard;

  @override
  Widget build(BuildContext context) {
    final acc = pos.account;
    final util = pos.utilizationRatio;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      acc.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Statement day ${acc.statementDay} • Due day ${acc.dueDay}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: FinColors.muted,
                      ),
                    ),
                  ],
                ),
                if (onPayCard != null)
                  FilledButton.tonal(
                    onPressed: onPayCard,
                    child: const Text('Pay Card'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Used ${MoneyMath.formatCompact(pos.balanceMinor, acc.currency)}',
                  style: FinTextStyles.monoAmount(13, color: FinColors.coral),
                ),
                Text(
                  'Avail ${MoneyMath.formatCompact(pos.availableCreditMinor, acc.currency)} / ${MoneyMath.formatCompact(acc.creditLimitMinor, acc.currency)}',
                  style: FinTextStyles.monoAmount(12, color: FinColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: util,
                minHeight: 7,
                color: util > 0.7 ? FinColors.coral : FinColors.amber,
                backgroundColor: FinColors.borderDark,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Current bill: ${MoneyMath.format(pos.statementDebtMinor, acc.currency)}  •  Unbilled cicilan: ${MoneyMath.format(pos.cicilanPrincipalMinor, acc.currency)}',
              style: const TextStyle(fontSize: 11, color: FinColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
