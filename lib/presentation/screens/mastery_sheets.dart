import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../../domain/uuid_v7.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/idr_input_formatter.dart';
import 'quick_record_sheet.dart';

/// 1. Recurring Rules Manager Sheet (CRUD + Post All Due).
Future<void> showRecurringManagerSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => ListenableBuilder(
      listenable: store,
      builder: (ctx, _) {
        final c = NaivesColors.of(ctx);
        final rules = store.visibleRecurringRules
            .where((r) => !r.isDeleted)
            .toList()
          ..sort((a, b) => a.dayOfMonth.compareTo(b.dayOfMonth));
        final unposted = store.unpostedRecurringForMonth;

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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Handle(c: c),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Recurring Rules',
                        style: NaivesTypography.display(
                          ctx,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!store.isReadOnlyPartnerView)
                      TextButton(
                        onPressed: () => _showRecurringEditor(
                          ctx,
                          store: store,
                          onToast: onToast,
                        ),
                        child: Text(
                          '+ Rule',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: c.sage,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: rules.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            'No recurring rules yet. Add rent, internet, or monthly subscriptions.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: c.ink2),
                          ),
                        )
                      : Material(
                          type: MaterialType.transparency,
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: rules.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, color: c.border),
                            itemBuilder: (_, i) {
                              final r = rules[i];
                              final posted = r.lastPostedYm == store.selectedYm;
                              return ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                title: Text(
                                  r.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NaivesTypography.uiText(
                                    ctx,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  'Day ${r.dayOfMonth} • ${r.txType.label}${r.isActive ? '' : ' • Paused'}',
                                  style: TextStyle(fontSize: 11, color: c.ink2),
                                ),
                                trailing: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      IdrFormatters.formatCompactRp(r.amountIdr),
                                      style: NaivesTypography.money(
                                        ctx,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    NaivesPill(
                                      text: posted ? 'Posted' : 'Due',
                                      color: posted ? c.sage : c.ochre,
                                      background: posted ? c.sageBg : c.ochreBg,
                                    ),
                                  ],
                                ),
                                onTap: () => _showRecurringEditor(
                                  ctx,
                                  store: store,
                                  onToast: onToast,
                                  editing: r,
                                ),
                              );
                            },
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Close'),
                      ),
                    ),
                    if (unposted.isNotEmpty && !store.isReadOnlyPartnerView) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: () async {
                            try {
                              final posted = await store.postAllDueRecurring();
                              onToast(
                                'Posted ${posted.length} recurring bill${posted.length == 1 ? '' : 's'}',
                              );
                            } catch (e) {
                              onToast('$e');
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: c.onPrimary,
                          ),
                          child: Text(
                            'Post ${unposted.length} Due',
                            style: const TextStyle(fontWeight: FontWeight.w800),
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
      },
    ),
  );
}

Future<void> _showRecurringEditor(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  RecurringRule? editing,
}) {
  if (editing == null && store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  if (editing != null && !store.canEditOwnedRecord(editing.ownerUserId)) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _RecurringEditorBody(
      store: store,
      onToast: onToast,
      editing: editing,
    ),
  );
}

class _RecurringEditorBody extends StatefulWidget {
  const _RecurringEditorBody({
    required this.store,
    required this.onToast,
    this.editing,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final RecurringRule? editing;

  @override
  State<_RecurringEditorBody> createState() => _RecurringEditorBodyState();
}

class _RecurringEditorBodyState extends State<_RecurringEditorBody> {
  late final TextEditingController titleCtrl;
  late final TextEditingController amtCtrl;
  late final TextEditingController dayCtrl;
  late TxType txType;
  late String accId;
  String? toAccId;
  late String catId;
  late bool isActive;

  static const _supportedTypes = [
    TxType.expense,
    TxType.income,
    TxType.transfer,
    TxType.spouseTransfer,
  ];

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    final accs =
        widget.store.writableAccounts.where((a) => !a.isArchived).toList();
    final cats = widget.store.snapshot.categories
        .where((c) => !c.isArchived && !c.isDeleted)
        .toList();
    titleCtrl = TextEditingController(text: editing?.title ?? '');
    amtCtrl = TextEditingController(
      text: editing != null ? IdrFormatters.formatInt(editing.amountIdr) : '',
    );
    dayCtrl = TextEditingController(
      text: (editing?.dayOfMonth ?? 5).toString(),
    );
    txType = _supportedTypes.contains(editing?.txType)
        ? editing!.txType
        : TxType.expense;
    accId = editing?.accountId ??
        widget.store.ownPoolMaster?.id ??
        (accs.isNotEmpty ? accs.first.id : 'cash');
    toAccId = editing?.toAccountId ??
        accs.where((a) => a.id != accId).firstOrNull?.id;
    catId = editing?.categoryId ?? (cats.isNotEmpty ? cats.first.id : 'meals');
    isActive = editing?.isActive ?? true;
  }

  @override
  void dispose() {
    titleCtrl.dispose();
    amtCtrl.dispose();
    dayCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final onToast = widget.onToast;
    final editing = widget.editing;
    final c = NaivesColors.of(context);
    final accs = store.writableAccounts.where((a) => !a.isArchived).toList();
    final cats = store.snapshot.categories
        .where((x) => !x.isArchived && !x.isDeleted)
        .toList();
    final needsTo =
        txType == TxType.transfer || txType == TxType.spouseTransfer;
    final toAccs = accs.where((a) => a.id != accId).toList();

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
              _Handle(c: c),
              Text(
                editing != null ? 'Edit Recurring Rule' : 'Add Recurring Rule',
                style: NaivesTypography.display(
                  context,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Bill / Rule Title',
                  hintText: 'e.g. Biznet Wifi / Salary / Monthly Allowance',
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<TxType>(
                isExpanded: true,
                initialValue: txType,
                decoration: const InputDecoration(labelText: 'Rule Type'),
                items: _supportedTypes
                    .map((t) => DropdownMenuItem(
                          value: t,
                          child: Text(t.label),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => txType = v);
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: TextField(
                      controller: amtCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [IdrThousandsInputFormatter()],
                      decoration:
                          const InputDecoration(labelText: 'Amount (Rp)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: dayCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Due Day'),
                    ),
                  ),
                ],
              ),
              if (accs.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue:
                      accs.any((a) => a.id == accId) ? accId : accs.first.id,
                  decoration: InputDecoration(
                    labelText: needsTo ? 'From Account' : 'Account',
                  ),
                  items: accs
                      .map((a) => DropdownMenuItem(
                            value: a.id,
                            child: Text(
                              a.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        accId = v;
                        if (toAccId == v) {
                          toAccId =
                              accs.where((a) => a.id != v).firstOrNull?.id;
                        }
                      });
                    }
                  },
                ),
              ],
              if (needsTo && toAccs.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: toAccs.any((a) => a.id == toAccId)
                      ? toAccId
                      : toAccs.first.id,
                  decoration: const InputDecoration(labelText: 'To Account'),
                  items: toAccs
                      .map((a) => DropdownMenuItem(
                            value: a.id,
                            child: Text(
                              a.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => toAccId = v);
                  },
                ),
              ],
              if (!needsTo && cats.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue:
                      cats.any((x) => x.id == catId) ? catId : cats.first.id,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: cats
                      .map((x) => DropdownMenuItem(
                            value: x.id,
                            child: Text(
                              '${x.emoticon} ${x.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => catId = v);
                  },
                ),
              ],
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Active'),
                  value: isActive,
                  activeThumbColor: c.sage,
                  onChanged: (v) => setState(() => isActive = v),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (editing != null) ...[
                    OutlinedButton(
                      onPressed: () async {
                        await store.deleteRecurringRule(editing.id);
                        if (!context.mounted) return;
                        Navigator.of(context).pop();
                        onToast(
                          'Deleted ${editing.title}',
                          onUndo: () => store.saveRecurringRule(editing),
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
                        final amt =
                            IdrFormatters.readFormattedInt(amtCtrl.text);
                        if (title.isEmpty || amt <= 0) {
                          onToast('Enter title and amount > 0');
                          return;
                        }
                        if (needsTo && (toAccId == null || toAccId == accId)) {
                          onToast('Pick a different destination account');
                          return;
                        }
                        final day =
                            (int.tryParse(dayCtrl.text.trim()) ?? 5)
                                .clamp(1, 31);
                        final rule = RecurringRule(
                          id: editing?.id ?? UuidV7.generate(),
                          title: title,
                          txType: txType,
                          accountId: accId,
                          toAccountId: needsTo ? toAccId : null,
                          amountIdr: amt,
                          categoryId: needsTo ? 'transfer' : catId,
                          dayOfMonth: day,
                          lastPostedYm: editing?.lastPostedYm,
                          isActive: isActive,
                          householdId: editing?.householdId,
                          ownerUserId: editing?.ownerUserId,
                          visibility:
                              editing?.visibility ?? RecordVisibility.shared,
                        );
                        await store.saveRecurringRule(rule);
                        if (!context.mounted) return;
                        Navigator.of(context).pop();
                        onToast(
                          '${editing != null ? 'Updated' : 'Added'} $title',
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.sage,
                        foregroundColor: c.onPrimary,
                      ),
                      child: Text(
                        editing != null ? 'Save Rule' : 'Create Rule',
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
  }
}

/// 2. Full Category Manager CRUD (Create, Rename, Emoji, Cap, Regex, Needs/Wants & Core Living flags).
Future<void> showCategoryManagerSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => ListenableBuilder(
      listenable: store,
      builder: (ctx, _) {
        final c = NaivesColors.of(ctx);
        final cats = store.snapshot.categories
            .where((x) => !x.isDeleted && !x.isArchived)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Handle(c: c),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Category Manager',
                        style: NaivesTypography.display(
                          ctx,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!store.isReadOnlyPartnerView)
                      TextButton(
                        onPressed: () => _showCategoryEditor(
                          ctx,
                          store: store,
                          onToast: onToast,
                        ),
                        child: Text(
                          '+ Category',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: c.sage,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: cats.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: c.border),
                      itemBuilder: (_, i) {
                        final cat = cats[i];
                        return ListTile(
                          dense: true,
                          leading: Text(
                            cat.emoticon,
                            style: const TextStyle(fontSize: 20),
                          ),
                          title: Text(
                            cat.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NaivesTypography.uiText(
                              ctx,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            '${cat.categoryGroup.dbValue} • ${cat.isEssential ? 'Need' : 'Want'}${cat.isCoreLiving ? ' • Core' : ''}',
                            style: TextStyle(fontSize: 10.5, color: c.ink2),
                          ),
                          trailing: cat.monthlyBudgetIdr != null &&
                                  cat.monthlyBudgetIdr! > 0
                              ? Text(
                                  IdrFormatters.formatCompactRp(
                                    cat.monthlyBudgetIdr!,
                                  ),
                                  style: NaivesTypography.money(
                                    ctx,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.sage,
                                  ),
                                )
                              : Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: c.ink3,
                                ),
                          onTap: () => _showCategoryEditor(
                            ctx,
                            store: store,
                            onToast: onToast,
                            editing: cat,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> _showCategoryEditor(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  CategoryItem? editing,
}) {
  if (store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _CategoryEditorBody(
      store: store,
      onToast: onToast,
      editing: editing,
    ),
  );
}

class _CategoryEditorBody extends StatefulWidget {
  const _CategoryEditorBody({
    required this.store,
    required this.onToast,
    this.editing,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final CategoryItem? editing;

  @override
  State<_CategoryEditorBody> createState() => _CategoryEditorBodyState();
}

class _CategoryEditorBodyState extends State<_CategoryEditorBody> {
  static const _systemIds = {'transfer', 'fees', 'reconcile', 'income'};

  late final TextEditingController nameCtrl;
  late final TextEditingController emoCtrl;
  late final TextEditingController capCtrl;
  late final TextEditingController regexCtrl;
  late CategoryGroup group;
  late bool isEssential;
  late bool isCoreLiving;

  bool get _isSystemCat {
    final ed = widget.editing;
    if (ed == null) return false;
    return _systemIds.contains(ed.id) ||
        (ed.categoryGroup != CategoryGroup.expense &&
            ed.categoryGroup != CategoryGroup.income);
  }

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    nameCtrl = TextEditingController(text: editing?.name ?? '');
    emoCtrl = TextEditingController(text: editing?.emoticon ?? '🏷️');
    capCtrl = TextEditingController(
      text: (editing?.monthlyBudgetIdr ?? 0) > 0
          ? IdrFormatters.formatInt(editing!.monthlyBudgetIdr!)
          : '',
    );
    regexCtrl = TextEditingController(text: editing?.regexPattern ?? '');
    group = editing?.categoryGroup ?? CategoryGroup.expense;
    isEssential = editing?.isEssential ?? true;
    isCoreLiving = editing?.isCoreLiving ?? true;
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    emoCtrl.dispose();
    capCtrl.dispose();
    regexCtrl.dispose();
    super.dispose();
  }

  String _groupLabel(CategoryGroup g) => switch (g) {
        CategoryGroup.expense => 'Expense',
        CategoryGroup.income => 'Income',
        CategoryGroup.transfer => 'Transfer (System)',
        CategoryGroup.fee => 'Fee (System)',
        CategoryGroup.reconciliation => 'Reconciliation (System)',
      };

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final onToast = widget.onToast;
    final editing = widget.editing;
    final c = NaivesColors.of(context);
    final isSys = _isSystemCat;
    final groupItems = isSys
        ? CategoryGroup.values
        : const [CategoryGroup.expense, CategoryGroup.income];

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
              _Handle(c: c),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      editing != null ? 'Edit Category' : 'Add Category',
                      style: NaivesTypography.display(
                        context,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (isSys)
                    NaivesPill(
                      text: 'System (locked)',
                      color: c.indigo,
                      background: c.indigoBg,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    width: 68,
                    child: TextField(
                      controller: emoCtrl,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(labelText: 'Emoji'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Category Name',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<CategoryGroup>(
                      isExpanded: true,
                      initialValue: groupItems.contains(group)
                          ? group
                          : groupItems.first,
                      decoration: const InputDecoration(labelText: 'Group'),
                      items: groupItems
                          .map(
                            (g) => DropdownMenuItem(
                              value: g,
                              child: Text(
                                _groupLabel(g),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isSys
                          ? null
                          : (v) {
                              if (v != null) setState(() => group = v);
                            },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: capCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [IdrThousandsInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Monthly Cap (Rp)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: regexCtrl,
                decoration: const InputDecoration(
                  labelText: 'Auto-Match Keywords (optional regex)',
                  hintText: 'starbucks|kopi|fore',
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Need / Essential (50/30/20)'),
                  value: isEssential,
                  activeThumbColor: c.sage,
                  onChanged: (v) => setState(() => isEssential = v),
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Core Living (included in FIRE burn)'),
                  value: isCoreLiving,
                  activeThumbColor: c.sage,
                  onChanged: (v) => setState(() => isCoreLiving = v),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (editing != null && !isSys) ...[
                    OutlinedButton(
                      onPressed: () async {
                        final ok =
                            await store.deleteCategoryIfUnused(editing.id);
                        if (!context.mounted) return;
                        if (ok) {
                          Navigator.of(context).pop();
                          onToast(
                            'Deleted ${editing.name}',
                            onUndo: () => store.saveCategory(editing),
                          );
                        } else {
                          await store.saveCategory(
                            editing.copyWith(isArchived: true),
                          );
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                          onToast(
                            'In use — archived ${editing.name} instead',
                            onUndo: () => store.saveCategory(editing),
                          );
                        }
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
                        if (name.isEmpty) {
                          onToast('Category name required');
                          return;
                        }
                        final cap =
                            IdrFormatters.readFormattedInt(capCtrl.text);
                        final cat = CategoryItem(
                          id: editing?.id ?? UuidV7.generate(),
                          name: name,
                          emoticon: emoCtrl.text.trim().isEmpty
                              ? '🏷️'
                              : emoCtrl.text.trim(),
                          categoryGroup: isSys ? editing!.categoryGroup : group,
                          monthlyBudgetIdr: cap > 0 ? cap : null,
                          regexPattern: regexCtrl.text.trim().isEmpty
                              ? null
                              : regexCtrl.text.trim(),
                          isEssential: isEssential,
                          isCoreLiving: isCoreLiving,
                          sortOrder: editing?.sortOrder ?? 90,
                          isArchived: isSys
                              ? false
                              : (editing?.isArchived ?? false),
                          householdId: editing?.householdId,
                          ownerUserId: editing?.ownerUserId,
                          visibility:
                              editing?.visibility ?? RecordVisibility.shared,
                        );
                        await store.saveCategory(cat);
                        if (!context.mounted) return;
                        Navigator.of(context).pop();
                        onToast(
                          '${editing != null ? 'Updated' : 'Added'} ${cat.name}',
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.sage,
                        foregroundColor: c.onPrimary,
                      ),
                      child: Text(
                        editing != null ? 'Save Category' : 'Create Category',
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
  }
}

/// 3. Sinking Funds & Savings Goals Manager Sheet (`savings_goals`).
Future<void> showSavingsGoalsSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => ListenableBuilder(
      listenable: store,
      builder: (ctx, _) {
        final c = NaivesColors.of(ctx);
        final goals = store.visibleSavingsGoals
            .where((g) => !g.isDeleted && !g.isArchived)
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Handle(c: c),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Sinking Funds & Goals',
                        style: NaivesTypography.display(
                          ctx,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!store.isReadOnlyPartnerView)
                      TextButton(
                        onPressed: () => _showGoalEditor(
                          ctx,
                          store: store,
                          onToast: onToast,
                        ),
                        child: Text(
                          '+ Goal',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: c.sage,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: goals.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            'Create sinking funds (Annual Tax, Car Service, Holiday, Emergency) so monthly reserves are automatically deducted from Safe-to-Spend Today.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: c.ink2),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: goals.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final g = goals[i];
                            final pct = g.targetIdr > 0
                                ? (g.currentSavedIdr / g.targetIdr)
                                    .clamp(0.0, 1.0)
                                : 0.0;
                            return NaivesSemanticCard(
                              stripColor: c.indigo,
                              padding: const EdgeInsets.all(11),
                              onTap: () => _showGoalEditor(
                                ctx,
                                store: store,
                                onToast: onToast,
                                editing: g,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        g.emoticon,
                                        style: const TextStyle(fontSize: 18),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          g.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: NaivesTypography.uiText(
                                            ctx,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${(pct * 100).round()}%',
                                        style: NaivesTypography.money(
                                          ctx,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: c.sage,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: pct,
                                      minHeight: 6,
                                      backgroundColor: c.elevated,
                                      color: c.indigo,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    '${IdrFormatters.formatCompactRp(g.currentSavedIdr)} / ${IdrFormatters.formatCompactRp(g.targetIdr)}${g.monthlyAutoIdr > 0 ? ' • ${IdrFormatters.formatCompactRp(g.monthlyAutoIdr)}/mo' : ''}${g.targetDate != null && g.targetDate!.isNotEmpty ? ' • Due ${g.targetDate}' : ''}',
                                    style: NaivesTypography.money(
                                      ctx,
                                      fontSize: 10.5,
                                      color: c.ink2,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> _showGoalEditor(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  SavingsGoal? editing,
}) {
  if (editing == null && store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  if (editing != null && !store.canEditOwnedRecord(editing.ownerUserId)) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _GoalEditorBody(
      store: store,
      onToast: onToast,
      editing: editing,
    ),
  );
}

class _GoalEditorBody extends StatefulWidget {
  const _GoalEditorBody({
    required this.store,
    required this.onToast,
    this.editing,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final SavingsGoal? editing;

  @override
  State<_GoalEditorBody> createState() => _GoalEditorBodyState();
}

class _GoalEditorBodyState extends State<_GoalEditorBody> {
  late final TextEditingController nameCtrl;
  late final TextEditingController emoCtrl;
  late final TextEditingController targetCtrl;
  late final TextEditingController savedCtrl;
  late final TextEditingController monthlyCtrl;
  late final TextEditingController noteCtrl;
  String? targetDate;
  String? linkedAccountId;
  late RecordVisibility visibility;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    nameCtrl = TextEditingController(text: editing?.name ?? '');
    emoCtrl = TextEditingController(text: editing?.emoticon ?? '🎯');
    targetCtrl = TextEditingController(
      text: editing != null ? IdrFormatters.formatInt(editing.targetIdr) : '',
    );
    savedCtrl = TextEditingController(
      text: editing != null && editing.currentSavedIdr > 0
          ? IdrFormatters.formatInt(editing.currentSavedIdr)
          : '0',
    );
    monthlyCtrl = TextEditingController(
      text: editing != null && editing.monthlyAutoIdr > 0
          ? IdrFormatters.formatInt(editing.monthlyAutoIdr)
          : '0',
    );
    noteCtrl = TextEditingController(text: editing?.note ?? '');
    targetDate = editing?.targetDate;
    linkedAccountId = editing?.linkedAccountId;
    visibility = editing?.visibility ?? RecordVisibility.shared;
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    emoCtrl.dispose();
    targetCtrl.dispose();
    savedCtrl.dispose();
    monthlyCtrl.dispose();
    noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final onToast = widget.onToast;
    final editing = widget.editing;
    final c = NaivesColors.of(context);
    final liquidAccs = store.writableAccounts
        .where((a) => !a.isArchived && a.accountType.isLiquid)
        .toList();
    final validLinkedAcc =
        liquidAccs.any((a) => a.id == linkedAccountId) ? linkedAccountId : null;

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
              _Handle(c: c),
              Text(
                editing != null ? 'Edit Goal' : 'Add Sinking Fund / Goal',
                style: NaivesTypography.display(
                  context,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    width: 68,
                    child: TextField(
                      controller: emoCtrl,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(labelText: 'Emoji'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Goal Name',
                        hintText: 'e.g. Pajak Tahunan / Liburan Jepang',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: targetCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [IdrThousandsInputFormatter()],
                      decoration:
                          const InputDecoration(labelText: 'Target (Rp)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: savedCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [IdrThousandsInputFormatter()],
                      decoration:
                          const InputDecoration(labelText: 'Saved Now (Rp)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: monthlyCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [IdrThousandsInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Monthly Reserve (Rp — deducted from Safe-to-Spend)',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: (targetDate != null
                                  ? DateTime.tryParse(targetDate!)
                                  : null) ??
                              store.clock.nowWib(),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2045),
                        );
                        if (picked != null && mounted) {
                          setState(() {
                            targetDate =
                                '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                          });
                        }
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Target Date (opt)',
                        ),
                        child: Text(
                          targetDate ?? 'Not set',
                          style: NaivesTheme.tabular(
                            context,
                            fontSize: 12,
                            color: targetDate != null ? c.ink : c.ink3,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (targetDate != null)
                    IconButton(
                      icon: Icon(Icons.clear_rounded, size: 18, color: c.ink2),
                      onPressed: () => setState(() => targetDate = null),
                    ),
                ],
              ),
              if (liquidAccs.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: validLinkedAcc,
                  decoration: const InputDecoration(
                    labelText: 'Linked Reserve Account (optional)',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('None'),
                    ),
                    ...liquidAccs.map(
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
                  onChanged: (v) => setState(() => linkedAccountId = v),
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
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
              const SizedBox(height: 12),
              Row(
                children: [
                  if (editing != null) ...[
                    OutlinedButton(
                      onPressed: () async {
                        await store.deleteSavingsGoal(editing.id);
                        if (!context.mounted) return;
                        Navigator.of(context).pop();
                        onToast(
                          'Deleted goal ${editing.name}',
                          onUndo: () => store.saveSavingsGoal(editing),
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
                        final target =
                            IdrFormatters.readFormattedInt(targetCtrl.text);
                        if (name.isEmpty || target <= 0) {
                          onToast('Enter goal name and target > 0');
                          return;
                        }
                        final nowTs = store.clock.nowIsoTimestamp();
                        final goal = SavingsGoal(
                          id: editing?.id ?? UuidV7.generate(),
                          name: name,
                          emoticon: emoCtrl.text.trim().isEmpty
                              ? '🎯'
                              : emoCtrl.text.trim(),
                          targetIdr: target,
                          currentSavedIdr:
                              IdrFormatters.readFormattedInt(savedCtrl.text),
                          monthlyAutoIdr: IdrFormatters.readFormattedInt(
                            monthlyCtrl.text,
                          ),
                          targetDate: targetDate,
                          linkedAccountId: validLinkedAcc,
                          note: noteCtrl.text.trim(),
                          createdAt: editing?.createdAt ?? nowTs,
                          updatedAt: nowTs,
                          householdId: editing?.householdId,
                          ownerUserId: editing?.ownerUserId,
                          visibility: visibility,
                        );
                        await store.saveSavingsGoal(goal);
                        if (!context.mounted) return;
                        Navigator.of(context).pop();
                        onToast(
                          '${editing != null ? 'Updated' : 'Added'} $name',
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.sage,
                        foregroundColor: c.onPrimary,
                      ),
                      child: Text(
                        editing != null ? 'Save Goal' : 'Create Goal',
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
  }
}

class _Handle extends StatelessWidget {
  const _Handle({required this.c});
  final NaivesColors c;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: c.borderStrong,
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}
