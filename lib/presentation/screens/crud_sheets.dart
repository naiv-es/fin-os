import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../../domain/uuid_v7.dart';
import '../../domain/wib_clock.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../widgets/idr_input_formatter.dart';
import '../widgets/kakeibo_pickers.dart';
import 'quick_record_sheet.dart';

/// 1. Live USD/IDR FX Editor Sheet (preserves historical frozen trade_fx_rate).
Future<void> showFxRateSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
}) {
  final ctrl = TextEditingController(
    text: IdrFormatters.formatInt(store.settings.usdIdr),
  );
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final c = NaivesColors.of(ctx);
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
            16,
            16,
            18 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Edit Live USD / IDR Rate',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Updates live valuation & FX P&L. Historical IDR cost basis stays frozen at trade-date FX!',
                style: TextStyle(fontSize: 11.5, color: c.ink2),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                inputFormatters: [IdrThousandsInputFormatter()],
                decoration: const InputDecoration(labelText: '1 USD in IDR'),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: () async {
                        final v = IdrFormatters.readFormattedInt(ctrl.text);
                        if (v < 5000) {
                          onToast('Enter a valid IDR rate (>= 5.000)');
                          return;
                        }
                        await store.setUsdIdr(v);
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        onToast(
                          'Live FX updated: 1 USD = Rp ${IdrFormatters.formatInt(v)} (Historical cost preserved)',
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.sage,
                        foregroundColor: c.onPrimary,
                      ),
                      child: const Text(
                        'Update Live FX',
                        style: TextStyle(fontWeight: FontWeight.w800),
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
  );
}

/// 2. Full Account & Credit Card CRUD Sheet (with opening_balance_date + safe delete/archive).
Future<void> showAccountCrudSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  Account? editing,
}) {
  if (editing == null && store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  if (editing != null && !store.canEditOwnedRecord(editing.ownerUserId)) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  final nameCtrl = TextEditingController(text: editing?.name ?? '');
  final instCtrl = TextEditingController(text: editing?.institution ?? '');
  final openCtrl = TextEditingController(
    text: IdrFormatters.formatInt(editing?.openingBalanceIdr ?? 0),
  );
  final limCtrl = TextEditingController(
    text: IdrFormatters.formatInt(editing?.creditLimitIdr ?? 15000000),
  );
  final stmtCtrl = TextEditingController(
    text: (editing?.statementDay ?? 18).toString(),
  );
  final dueCtrl = TextEditingController(
    text: (editing?.dueDay ?? 5).toString(),
  );
  var type = editing?.accountType ?? AccountType.bank;
  var isInCashPool = editing?.isInCashPool ?? type.isLiquid;
  var openDate = editing?.openingBalanceDate ?? store.clock.todayIso();
  var fundAccId = editing?.defaultFundingAccountId;
  var visibility = editing?.visibility ?? RecordVisibility.shared;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = NaivesColors.of(ctx);
        final banks = store.writableAccounts
            .where((a) => !a.isArchived && a.accountType == AccountType.bank)
            .toList();
        return SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: c.borderStrong)),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              14,
              16,
              18 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    editing != null ? 'Edit Account' : 'Add Account / Card',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Account Name',
                      hintText: 'e.g. SeaBank / OVO / Hyundai',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: instCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Institution',
                            hintText: 'Bank / App',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<AccountType>(
                          isExpanded: true,
                          initialValue: type,
                          decoration: const InputDecoration(labelText: 'Type'),
                          items: AccountType.values
                              .map((t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(
                                      t.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                type = v;
                                if (!v.isLiquid) {
                                  isInCashPool = false;
                                } else if (editing == null) {
                                  isInCashPool = true;
                                }
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: TextField(
                          controller: openCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [IdrThousandsInputFormatter()],
                          decoration: const InputDecoration(
                            labelText: 'Opening Balance (IDR)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 5,
                        child: InkWell(
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate:
                                  DateTime.tryParse(openDate) ??
                                      store.clock.nowWib(),
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setState(() {
                                openDate = WibClock.formatIsoDate(picked);
                              });
                            }
                          },
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'As-Of Cutoff',
                            ),
                            child: Text(
                              openDate,
                              style: NaivesTheme.tabular(ctx, fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                    ],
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
                  if (type.isLiquid) ...[
                    const SizedBox(height: 6),
                    Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          'Include in Main Cash Pool',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        subtitle: Text(
                          (editing?.isPoolMaster ?? false)
                              ? 'Primary pool master account'
                              : 'Turn off for protected reserves (emergency / sinking fund).',
                          style: TextStyle(fontSize: 10.5, color: c.ink2),
                        ),
                        value: (editing?.isPoolMaster ?? false) || isInCashPool,
                        activeThumbColor: c.sage,
                        onChanged: (editing?.isPoolMaster ?? false)
                            ? null
                            : (v) => setState(() => isInCashPool = v),
                      ),
                    ),
                  ],
                  if (type == AccountType.cc) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: TextField(
                            controller: limCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [IdrThousandsInputFormatter()],
                            decoration: const InputDecoration(
                              labelText: 'Credit Limit',
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: stmtCtrl,
                            keyboardType: TextInputType.number,
                            decoration:
                                const InputDecoration(labelText: 'Stmt Day'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: dueCtrl,
                            keyboardType: TextInputType.number,
                            decoration:
                                const InputDecoration(labelText: 'Due Day'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (banks.isNotEmpty)
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: banks.any((b) => b.id == fundAccId)
                            ? fundAccId
                            : banks.first.id,
                        decoration: const InputDecoration(
                          labelText: 'Default Funding Bank',
                        ),
                        items: banks
                            .map((b) => DropdownMenuItem(
                                  value: b.id,
                                  child: Text(
                                    b.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => fundAccId = v);
                        },
                      ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (editing != null) ...[
                        OutlinedButton(
                          onPressed: () async {
                            final deleted =
                                await store.deleteAccountIfUnlinked(editing.id);
                            if (!ctx.mounted) return;
                            if (deleted) {
                              Navigator.of(ctx).pop();
                              onToast(
                                'Deleted ${editing.name}',
                                onUndo: () => store.saveAccount(editing),
                              );
                            } else {
                              await store.archiveAccount(editing.id);
                              if (!ctx.mounted) return;
                              Navigator.of(ctx).pop();
                              onToast(
                                'Account has linked ledger rows — archived ${editing.name} instead',
                                onUndo: () => store.archiveAccount(
                                  editing.id,
                                  archived: false,
                                ),
                              );
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: c.vermilion,
                            side: BorderSide(color: c.vermilion),
                          ),
                          child: const Text('Delete / Archive'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () async {
                            final name = nameCtrl.text.trim();
                            if (name.isEmpty) {
                              onToast('Account name required');
                              return;
                            }
                            final nowTs = store.clock.nowIsoTimestamp();
                            final resolvedFund = type == AccountType.cc
                                ? (banks.any((b) => b.id == fundAccId)
                                    ? fundAccId
                                    : (banks.isNotEmpty ? banks.first.id : null))
                                : null;
                            final obj = Account(
                              id: editing?.id ?? UuidV7.generate(),
                              name: name,
                              institution: instCtrl.text.trim().isEmpty
                                  ? name
                                  : instCtrl.text.trim(),
                              accountType: type,
                              currency: editing?.currency ?? Currency.idr,
                              openingBalanceIdr:
                                  IdrFormatters.readFormattedInt(openCtrl.text),
                              openingBalanceDate: openDate,
                              creditLimitIdr: type == AccountType.cc
                                  ? IdrFormatters.readFormattedInt(limCtrl.text)
                                  : null,
                              statementDay: type == AccountType.cc
                                  ? (int.tryParse(stmtCtrl.text) ?? 18)
                                      .clamp(1, 31)
                                  : null,
                              dueDay: type == AccountType.cc
                                  ? (int.tryParse(dueCtrl.text) ?? 5)
                                      .clamp(1, 31)
                                  : null,
                              defaultFundingAccountId: resolvedFund,
                              ownerScope: editing?.ownerScope ?? OwnerScope.personal,
                              lastReconciledAt: editing?.lastReconciledAt,
                              lastReconciledBalanceIdr:
                                  editing?.lastReconciledBalanceIdr,
                              isArchived: editing?.isArchived ?? false,
                              isInCashPool: (editing?.isPoolMaster ?? false) ||
                                  (type.isLiquid && isInCashPool),
                              isPoolMaster: editing?.isPoolMaster ?? false,
                              sortOrder: editing?.sortOrder ?? 50,
                              createdAt: editing?.createdAt ?? nowTs,
                              updatedAt: nowTs,
                              householdId: editing?.householdId,
                              ownerUserId: editing?.ownerUserId,
                              visibility: visibility,
                              createdByUserId: editing?.createdByUserId,
                              createdByName: editing?.createdByName ?? '',
                            );
                            await store.saveAccount(obj);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            onToast(
                              '${editing != null ? 'Updated' : 'Added'} ${obj.name}',
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: c.onPrimary,
                          ),
                          child: Text(
                            editing != null ? 'Save Changes' : 'Create Account',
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

/// 3. Cicilan Plan CRUD Sheet.
Future<void> showCicilanCrudSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  CicilanPlan? editing,
}) {
  if (editing == null && store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  if (editing != null && !store.canEditOwnedRecord(editing.ownerUserId)) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  final ccList = store.writableAccounts
      .where((a) => !a.isArchived && a.accountType == AccountType.cc)
      .toList();
  if (ccList.isEmpty) {
    onToast('Add a Credit Card account first before creating a Cicilan plan.');
    return Future.value();
  }

  final titleCtrl = TextEditingController(text: editing?.title ?? '');
  final principalCtrl = TextEditingController(
    text: editing != null ? IdrFormatters.formatInt(editing.principalIdr) : '',
  );
  final monthsCtrl = TextEditingController(
    text: (editing?.totalMonths ?? 12).toString(),
  );
  var ccId = editing?.ccAccountId ?? ccList.first.id;
  var catId = editing?.categoryId ?? 'lifestyle';

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = NaivesColors.of(ctx);
        final cats = store.snapshot.categories
            .where((x) => !x.isArchived && x.categoryGroup == CategoryGroup.expense)
            .toList();
        return SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: c.borderStrong)),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              14,
              16,
              18 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    editing != null ? 'Edit Cicilan Plan' : 'New 0% Cicilan Plan',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Plan Title',
                      hintText: 'e.g. Xiaomi 15T 0% Cicilan',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: ccList.any((a) => a.id == ccId)
                        ? ccId
                        : ccList.first.id,
                    decoration: const InputDecoration(labelText: 'Credit Card'),
                    items: ccList
                        .map((a) => DropdownMenuItem(
                              value: a.id,
                              child: Text(a.name),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => ccId = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: TextField(
                          controller: principalCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [IdrThousandsInputFormatter()],
                          decoration: const InputDecoration(
                            labelText: 'Total Principal (IDR)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 4,
                        child: TextField(
                          controller: monthsCtrl,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Tenor (Mo)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: cats.any((x) => x.id == catId)
                        ? catId
                        : cats.first.id,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: cats
                        .map((x) => DropdownMenuItem(
                              value: x.id,
                              child: Text('${x.emoticon} ${x.name}'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => catId = v);
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (editing != null) ...[
                        OutlinedButton(
                          onPressed: () async {
                            await store.deleteCicilan(editing.id);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            onToast(
                              'Deleted ${editing.title}',
                              onUndo: () => store.saveCicilan(editing),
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
                            final title = titleCtrl.text.trim();
                            final principal = IdrFormatters.readFormattedInt(
                              principalCtrl.text,
                            );
                            final months =
                                (int.tryParse(monthsCtrl.text) ?? 12)
                                    .clamp(1, 120);
                            if (title.isEmpty || principal <= 0) {
                              onToast('Enter title and valid principal');
                              return;
                            }
                            final monthly = principal ~/ months;
                            final rem = principal - (monthly * months);
                            final nowTs = store.clock.nowIsoTimestamp();
                            final today = store.clock.todayIso();
                            final plan = CicilanPlan(
                              id: editing?.id ?? UuidV7.generate(),
                              ccAccountId: ccId,
                              title: title,
                              categoryId: catId,
                              principalIdr: principal,
                              totalMonths: months,
                              paidMonths: editing?.paidMonths ?? 0,
                              monthlyIdr: monthly > 0 ? monthly : principal,
                              remainderIdr: rem,
                              startDate: editing?.startDate ?? today,
                              nextDueDate: editing?.nextDueDate ?? today,
                              isPaidOff: editing?.isPaidOff ?? false,
                              createdAt: editing?.createdAt ?? nowTs,
                              updatedAt: nowTs,
                              householdId: editing?.householdId,
                              ownerUserId: editing?.ownerUserId,
                              visibility: editing?.visibility ??
                                  RecordVisibility.shared,
                            );
                            await store.saveCicilan(plan);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            onToast(
                              '${editing != null ? 'Updated' : 'Created'} ${plan.title}',
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: c.onPrimary,
                          ),
                          child: Text(
                            editing != null ? 'Save Plan' : 'Create Cicilan',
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

/// 4. Portfolio Holding CRUD + Activity Logger Sheet (with frozen trade_fx_rate).
Future<void> showHoldingCrudSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  PortfolioHolding? editing,
}) {
  if (editing == null && store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  if (editing != null && !store.canEditOwnedRecord(editing.ownerUserId)) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  final symCtrl = TextEditingController(text: editing?.symbol ?? '');
  final nameCtrl = TextEditingController(text: editing?.name ?? '');
  var assetClass = editing?.assetClass ?? PortfolioAssetClass.idxStocks;
  var currency = editing?.currency ?? Currency.idr;
  var brokerTouched = editing != null;

  String defaultBrokerFor(PortfolioAssetClass cls) => switch (cls) {
        PortfolioAssetClass.deposito => 'Krom',
        PortfolioAssetClass.reksadana => 'Bibit',
        PortfolioAssetClass.sbnObligasi => 'Bibit',
        PortfolioAssetClass.reksadanaSbn => 'Bibit',
        PortfolioAssetClass.idxStocks => 'Stockbit',
        PortfolioAssetClass.usGlobal => 'IBKR',
        PortfolioAssetClass.gold => 'Pegadaian',
        PortfolioAssetClass.crypto => 'Pintu',
        PortfolioAssetClass.p2pLending => 'Amartha',
      };

  final brokerCtrl = TextEditingController(
    text: editing?.broker ?? defaultBrokerFor(assetClass),
  );
  final qtyCtrl = TextEditingController(
    text: editing != null
        ? (editing.quantity == editing.quantity.truncateToDouble()
            ? editing.quantity.round().toString()
            : editing.quantity.toString())
        : '',
  );
  String initialMoneyText(double v, bool isSingleIdr) {
    if (isSingleIdr) return IdrFormatters.formatInt(v.round());
    return v == v.truncateToDouble() ? v.round().toString() : v.toString();
  }

  final avgCtrl = TextEditingController(
    text: editing != null
        ? initialMoneyText(
            editing.avgCostNative,
            assetClass.isSingleUnitFixedValue && currency == Currency.idr,
          )
        : '',
  );
  final pxCtrl = TextEditingController(
    text: editing != null
        ? initialMoneyText(
            editing.currentPriceNative,
            assetClass.isSingleUnitFixedValue && currency == Currency.idr,
          )
        : '',
  );
  final tfxCtrl = TextEditingController(
    text: IdrFormatters.formatInt(
      editing?.tradeFxRate ?? (currency == Currency.usd ? store.settings.usdIdr : 1),
    ),
  );

  final availableClasses = editing != null && editing.assetClass.isLegacyCombined
      ? [editing.assetClass, ...PortfolioAssetClass.creatableValues]
      : PortfolioAssetClass.creatableValues;

  double parseSmartNumber(String raw, {required bool isWholeIdr}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    if (isWholeIdr) return IdrFormatters.readFormattedInt(trimmed).toDouble();
    if (trimmed.contains(',') && trimmed.contains('.')) {
      return double.tryParse(trimmed.replaceAll('.', '').replaceAll(',', '.')) ?? 0;
    }
    return double.tryParse(trimmed.replaceAll(',', '.')) ?? 0;
  }

  ({
    String symLabel,
    String symHint,
    String nameLabel,
    String nameHint,
    String brokerLabel,
    String qtyLabel,
    String avgLabel,
    String pxLabel,
  }) labelsFor(PortfolioAssetClass cls) => switch (cls) {
        PortfolioAssetClass.deposito => (
            symLabel: 'Code',
            symHint: 'KROM-DEP',
            nameLabel: 'Product / Tenor',
            nameHint: 'Krom Deposito 6M',
            brokerLabel: 'Bank / Platform',
            qtyLabel: 'Qty',
            avgLabel: 'Principal (Rp)',
            pxLabel: 'Current Value (Rp)',
          ),
        PortfolioAssetClass.p2pLending => (
            symLabel: 'Code',
            symHint: 'AMR-P2P',
            nameLabel: 'Product / Note',
            nameHint: 'Amartha UMKM',
            brokerLabel: 'Platform',
            qtyLabel: 'Qty',
            avgLabel: 'Principal (Rp)',
            pxLabel: 'Current Value (Rp)',
          ),
        PortfolioAssetClass.reksadana => (
            symLabel: 'Code',
            symHint: 'RDPU-SUC',
            nameLabel: 'Fund Name',
            nameHint: 'Sucorinvest Money Market',
            brokerLabel: 'Platform',
            qtyLabel: 'Units',
            avgLabel: 'Avg NAV',
            pxLabel: 'Current NAV',
          ),
        PortfolioAssetClass.sbnObligasi => (
            symLabel: 'Series',
            symHint: 'ORI026 / FR100',
            nameLabel: 'Bond Name',
            nameHint: 'ORI026 Fixed Coupon',
            brokerLabel: 'Custodian / App',
            qtyLabel: 'Units',
            avgLabel: 'Buy Price',
            pxLabel: 'Current Price',
          ),
        PortfolioAssetClass.gold => (
            symLabel: 'Label',
            symHint: 'ANTAM / PEGADAIAN',
            nameLabel: 'Gold Type',
            nameHint: 'Antam LM Fine Gold',
            brokerLabel: 'Vault / App',
            qtyLabel: 'Grams',
            avgLabel: 'Buy Rp/g',
            pxLabel: 'Spot Rp/g',
          ),
        PortfolioAssetClass.usGlobal => (
            symLabel: 'Ticker',
            symHint: 'VOO / QQQM',
            nameLabel: 'Name',
            nameHint: 'Vanguard S&P 500 ETF',
            brokerLabel: 'Broker',
            qtyLabel: 'Shares',
            avgLabel: 'Avg Cost',
            pxLabel: 'Live Price',
          ),
        PortfolioAssetClass.crypto => (
            symLabel: 'Coin',
            symHint: 'BTC / ETH',
            nameLabel: 'Asset Name',
            nameHint: 'Bitcoin',
            brokerLabel: 'Exchange / Wallet',
            qtyLabel: 'Units',
            avgLabel: 'Avg Cost',
            pxLabel: 'Spot Price',
          ),
        _ => (
            symLabel: 'Ticker',
            symHint: 'BBCA.JK / BMRI',
            nameLabel: 'Name',
            nameHint: 'Bank Central Asia',
            brokerLabel: 'Broker',
            qtyLabel: 'Shares',
            avgLabel: 'Avg Cost',
            pxLabel: 'Live Price',
          ),
      };

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = NaivesColors.of(ctx);
        final isSimpleFixed = assetClass.isSingleUnitFixedValue &&
            currency == Currency.idr &&
            (editing == null || editing.quantity == 1.0);
        final labels = labelsFor(assetClass);
        return SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: c.borderStrong)),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              14,
              16,
              18 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    editing != null ? 'Edit Holding' : 'Add Portfolio Asset',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: DropdownButtonFormField<PortfolioAssetClass>(
                          isExpanded: true,
                          initialValue: assetClass,
                          decoration: const InputDecoration(labelText: 'Class'),
                          items: availableClasses
                              .map((cls) => DropdownMenuItem(
                                    value: cls,
                                    child: Text(
                                      cls.dbValue,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              final prevSimple =
                                  assetClass.isSingleUnitFixedValue &&
                                      currency == Currency.idr &&
                                      (editing == null ||
                                          editing.quantity == 1.0);
                              assetClass = v;
                              if (editing == null && !brokerTouched) {
                                brokerCtrl.text = defaultBrokerFor(v);
                              }
                              if (editing == null) {
                                if (v == PortfolioAssetClass.usGlobal) {
                                  currency = Currency.usd;
                                  if (IdrFormatters.readFormattedInt(
                                          tfxCtrl.text) <=
                                      1) {
                                    tfxCtrl.text = IdrFormatters.formatInt(
                                      store.settings.usdIdr,
                                    );
                                  }
                                } else {
                                  currency = Currency.idr;
                                  tfxCtrl.text = '1';
                                }
                              }
                              final nextSimple =
                                  assetClass.isSingleUnitFixedValue &&
                                      currency == Currency.idr &&
                                      (editing == null ||
                                          editing.quantity == 1.0);
                              if (prevSimple != nextSimple) {
                                avgCtrl.clear();
                                pxCtrl.clear();
                              }
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 4,
                        child: TextField(
                          controller: brokerCtrl,
                          onChanged: (_) => brokerTouched = true,
                          decoration: InputDecoration(
                            labelText: labels.brokerLabel,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<Currency>(
                          key: ValueKey('holding_cur_${currency.name}'),
                          isExpanded: true,
                          initialValue: currency,
                          decoration: const InputDecoration(labelText: 'Cur'),
                          items: Currency.values
                              .map((cur) => DropdownMenuItem(
                                    value: cur,
                                    child: Text(cur.dbValue),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                currency = v;
                                if (v == Currency.usd &&
                                    IdrFormatters.readFormattedInt(
                                            tfxCtrl.text) <=
                                        1) {
                                  tfxCtrl.text = IdrFormatters.formatInt(
                                    store.settings.usdIdr,
                                  );
                                } else if (v == Currency.idr) {
                                  tfxCtrl.text = '1';
                                }
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: TextField(
                          controller: symCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            labelText: labels.symLabel,
                            hintText: labels.symHint,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 6,
                        child: TextField(
                          controller: nameCtrl,
                          decoration: InputDecoration(
                            labelText: labels.nameLabel,
                            hintText: labels.nameHint,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (isSimpleFixed) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: avgCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [IdrThousandsInputFormatter()],
                            decoration: InputDecoration(
                              labelText: labels.avgLabel,
                              hintText: '50.000.000',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: pxCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [IdrThousandsInputFormatter()],
                            decoration: InputDecoration(
                              labelText: labels.pxLabel,
                              hintText: 'Optional (= Principal)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Smart Simple Mode: Qty auto-sets to 1. Leave Current Value blank if equal to Principal.',
                      style: TextStyle(fontSize: 10.5, color: c.ink2),
                    ),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration:
                                InputDecoration(labelText: labels.qtyLabel),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: avgCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration:
                                InputDecoration(labelText: labels.avgLabel),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: pxCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration:
                                InputDecoration(labelText: labels.pxLabel),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (currency == Currency.usd) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: tfxCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [IdrThousandsInputFormatter()],
                      decoration: const InputDecoration(
                        labelText:
                            'Frozen Trade-Date FX (IDR per 1 USD, e.g. 16.000)',
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (editing != null) ...[
                        OutlinedButton(
                          onPressed: () async {
                            await store.deleteHolding(editing.id);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            onToast(
                              'Removed ${editing.symbol}',
                              onUndo: () => store.saveHolding(editing),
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
                            final brokerText = brokerCtrl.text.trim().isEmpty
                                ? defaultBrokerFor(assetClass)
                                : brokerCtrl.text.trim();
                            var sym = symCtrl.text.trim().toUpperCase();
                            if (sym.isEmpty && isSimpleFixed) {
                              final suffix =
                                  assetClass == PortfolioAssetClass.deposito
                                      ? 'DEP'
                                      : 'P2P';
                              final firstWord = RegExp(r'[A-Za-z0-9]+')
                                  .firstMatch(brokerText)
                                  ?.group(0)
                                  ?.toUpperCase();
                              if (firstWord != null && firstWord.isNotEmpty) {
                                final stem = firstWord.length > 8
                                    ? firstWord.substring(0, 8)
                                    : firstWord;
                                sym = '$stem-$suffix';
                              } else {
                                sym = suffix;
                              }
                            }
                            final rawAvg = parseSmartNumber(
                              avgCtrl.text,
                              isWholeIdr: isSimpleFixed,
                            );
                            final rawPx = parseSmartNumber(
                              pxCtrl.text,
                              isWholeIdr: isSimpleFixed,
                            );
                            final qty = isSimpleFixed
                                ? (editing != null && editing.quantity != 1.0
                                    ? editing.quantity
                                    : 1.0)
                                : parseSmartNumber(
                                    qtyCtrl.text,
                                    isWholeIdr: false,
                                  );
                            final px = isSimpleFixed
                                ? (rawPx > 0 ? rawPx : rawAvg)
                                : rawPx;
                            final avg = rawAvg > 0 ? rawAvg : px;
                            if (isSimpleFixed ? px <= 0 : (sym.isEmpty || qty <= 0 || px <= 0)) {
                              onToast(
                                isSimpleFixed
                                    ? 'Enter valid principal amount'
                                    : 'Enter valid ticker, qty, and price',
                              );
                              return;
                            }
                            final rawTfx =
                                IdrFormatters.readFormattedInt(tfxCtrl.text);
                            final tfx = currency == Currency.usd
                                ? (rawTfx >= 1000
                                    ? rawTfx
                                    : store.settings.usdIdr)
                                : 1;
                            final defaultName = isSimpleFixed
                                ? '$brokerText ${assetClass.shortLabel}'
                                : sym;
                            final obj = PortfolioHolding(
                              id: editing?.id ?? UuidV7.generate(),
                              symbol: sym,
                              name: nameCtrl.text.trim().isEmpty
                                  ? defaultName
                                  : nameCtrl.text.trim(),
                              assetClass: assetClass,
                              broker: brokerText,
                              currency: currency,
                              quantity: qty,
                              avgCostNative: avg,
                              currentPriceNative: px,
                              tradeFxRate: tfx,
                              updatedAt: store.clock.nowIsoTimestamp(),
                              rdnAccountId: editing?.rdnAccountId,
                              lastPriceUpdatedAt: editing?.lastPriceUpdatedAt,
                              householdId: editing?.householdId,
                              ownerUserId: editing?.ownerUserId,
                              visibility: editing?.visibility ??
                                  RecordVisibility.shared,
                            );
                            await store.saveHolding(obj);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            onToast(
                              '${editing != null ? 'Updated' : 'Added'} $sym',
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: c.onPrimary,
                          ),
                          child: Text(
                            editing != null ? 'Update Holding' : 'Add Holding',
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

/// 5. Category & Monthly Budget Manager Sheet.
Future<void> showCategoriesBudgetsSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = NaivesColors.of(ctx);
        final cats = store.snapshot.categories
            .where((x) => !x.isArchived && x.categoryGroup == CategoryGroup.expense)
            .toList();
        return SafeArea(
          top: false,
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.85,
            ),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: c.borderStrong)),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Categories & Monthly Caps',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(Icons.close_rounded, color: c.ink2),
                    ),
                  ],
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: cats.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final cat = cats[i];
                      return ListTile(
                        dense: true,
                        tileColor: c.elevated,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: c.border),
                        ),
                        leading: Text(
                          cat.emoticon,
                          style: const TextStyle(fontSize: 18),
                        ),
                        title: Text(
                          cat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        subtitle: Text(
                          cat.monthlyBudgetIdr != null &&
                                  cat.monthlyBudgetIdr! > 0
                              ? 'Cap ${IdrFormatters.formatRp(cat.monthlyBudgetIdr!)}'
                              : 'No cap',
                          style: NaivesTheme.tabular(
                            ctx,
                            fontSize: 11,
                            color: c.ink2,
                          ),
                        ),
                        trailing: Icon(
                          Icons.edit_rounded,
                          size: 16,
                          color: c.ink2,
                        ),
                        onTap: () async {
                          if (store.isReadOnlyPartnerView) {
                            onToast(store.partnerReadOnlyMessage);
                            return;
                          }
                          final capCtrl = TextEditingController(
                            text: IdrFormatters.formatInt(
                              cat.monthlyBudgetIdr ?? 0,
                            ),
                          );
                          final updated = await showKakeiboModalSheet<int>(
                            context: ctx,
                            title: '${cat.emoticon} ${cat.name} Cap',
                            subtitle: 'Optional monthly spending target',
                            onDispose: capCtrl.dispose,
                            builder: (dCtx) => Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: capCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    IdrThousandsInputFormatter(),
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'Monthly Cap (IDR)',
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: () =>
                                            Navigator.of(dCtx).pop(),
                                        child: const Text('Cancel'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: ElevatedButton(
                                        onPressed: () =>
                                            Navigator.of(dCtx).pop(
                                          IdrFormatters.readFormattedInt(
                                            capCtrl.text,
                                          ),
                                        ),
                                        child: const Text('Save'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                          if (updated != null) {
                            await store.saveCategory(
                              cat.copyWith(monthlyBudgetIdr: updated),
                            );
                            setState(() {});
                            onToast(
                              'Updated ${cat.name} cap to ${IdrFormatters.formatRp(updated)}',
                            );
                          }
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
