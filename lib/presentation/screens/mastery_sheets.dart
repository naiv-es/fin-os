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
        final rules = store.snapshot.recurringRules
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
                    if (unposted.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: () async {
                            final posted = await store.postAllDueRecurring();
                            onToast(
                              'Posted ${posted.length} recurring bill${posted.length == 1 ? '' : 's'}',
                            );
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
  final titleCtrl = TextEditingController(text: editing?.title ?? '');
  final amtCtrl = TextEditingController(
    text: editing != null ? IdrFormatters.formatInt(editing.amountIdr) : '',
  );
  final dayCtrl = TextEditingController(
    text: (editing?.dayOfMonth ?? 5).toString(),
  );
  final accs = store.visibleAccounts.where((a) => !a.isArchived).toList();
  final cats = store.snapshot.categories
      .where((c) => !c.isArchived && !c.isDeleted)
      .toList();
  var accId = editing?.accountId ??
      store.activePoolMaster?.id ??
      (accs.isNotEmpty ? accs.first.id : 'cash');
  var catId = editing?.categoryId ?? (cats.isNotEmpty ? cats.first.id : 'meals');
  var isActive = editing?.isActive ?? true;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = NaivesColors.of(ctx);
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
              12,
              16,
              18 + MediaQuery.of(ctx).viewInsets.bottom,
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
                      ctx,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bill / Rule Title',
                      hintText: 'e.g. Biznet Wifi / Spotify / Kos',
                    ),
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
                          decoration:
                              const InputDecoration(labelText: 'Due Day'),
                        ),
                      ),
                    ],
                  ),
                  if (accs.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: accs.any((a) => a.id == accId)
                          ? accId
                          : accs.first.id,
                      decoration: const InputDecoration(labelText: 'Account'),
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
                        if (v != null) setState(() => accId = v);
                      },
                    ),
                  ],
                  if (cats.isNotEmpty) ...[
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
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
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
                            final day =
                                (int.tryParse(dayCtrl.text.trim()) ?? 5)
                                    .clamp(1, 31);
                            final rule = RecurringRule(
                              id: editing?.id ?? UuidV7.generate(),
                              title: title,
                              txType: editing?.txType ?? TxType.expense,
                              accountId: accId,
                              toAccountId: editing?.toAccountId,
                              amountIdr: amt,
                              categoryId: catId,
                              dayOfMonth: day,
                              lastPostedYm: editing?.lastPostedYm,
                              isActive: isActive,
                              householdId: editing?.householdId,
                              ownerUserId: editing?.ownerUserId,
                              visibility: editing?.visibility ??
                                  RecordVisibility.shared,
                            );
                            await store.saveRecurringRule(rule);
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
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
      },
    ),
  );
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
  final nameCtrl = TextEditingController(text: editing?.name ?? '');
  final emoCtrl = TextEditingController(text: editing?.emoticon ?? '🏷️');
  final capCtrl = TextEditingController(
    text: (editing?.monthlyBudgetIdr ?? 0) > 0
        ? IdrFormatters.formatInt(editing!.monthlyBudgetIdr!)
        : '',
  );
  final regexCtrl = TextEditingController(text: editing?.regexPattern ?? '');
  var group = editing?.categoryGroup ?? CategoryGroup.expense;
  var isEssential = editing?.isEssential ?? true;
  var isCoreLiving = editing?.isCoreLiving ?? true;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = NaivesColors.of(ctx);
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
              12,
              16,
              18 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Handle(c: c),
                  Text(
                    editing != null ? 'Edit Category' : 'Add Category',
                    style: NaivesTypography.display(
                      ctx,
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
                          decoration:
                              const InputDecoration(labelText: 'Emoji'),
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
                          initialValue: group,
                          decoration:
                              const InputDecoration(labelText: 'Group'),
                          items: const [
                            DropdownMenuItem(
                              value: CategoryGroup.expense,
                              child: Text('Expense'),
                            ),
                            DropdownMenuItem(
                              value: CategoryGroup.income,
                              child: Text('Income'),
                            ),
                          ],
                          onChanged: (v) {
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
                      if (editing != null) ...[
                        OutlinedButton(
                          onPressed: () async {
                            final ok =
                                await store.deleteCategoryIfUnused(editing.id);
                            if (!ctx.mounted) return;
                            if (ok) {
                              Navigator.of(ctx).pop();
                              onToast(
                                'Deleted ${editing.name}',
                                onUndo: () => store.saveCategory(editing),
                              );
                            } else {
                              await store.saveCategory(
                                editing.copyWith(isArchived: true),
                              );
                              if (!ctx.mounted) return;
                              Navigator.of(ctx).pop();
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
                              categoryGroup: group,
                              monthlyBudgetIdr: cap > 0 ? cap : null,
                              regexPattern: regexCtrl.text.trim().isEmpty
                                  ? null
                                  : regexCtrl.text.trim(),
                              isEssential: isEssential,
                              isCoreLiving: isCoreLiving,
                              sortOrder: editing?.sortOrder ?? 90,
                              isArchived: editing?.isArchived ?? false,
                              householdId: editing?.householdId,
                              ownerUserId: editing?.ownerUserId,
                              visibility: editing?.visibility ??
                                  RecordVisibility.shared,
                            );
                            await store.saveCategory(cat);
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                            onToast(
                              '${editing != null ? 'Updated' : 'Added'} ${cat.name}',
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: c.onPrimary,
                          ),
                          child: Text(
                            editing != null
                                ? 'Save Category'
                                : 'Create Category',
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
                                    '${IdrFormatters.formatCompactRp(g.currentSavedIdr)} / ${IdrFormatters.formatCompactRp(g.targetIdr)}${g.monthlyAutoIdr > 0 ? ' • ${IdrFormatters.formatCompactRp(g.monthlyAutoIdr)}/mo' : ''}',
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
  final nameCtrl = TextEditingController(text: editing?.name ?? '');
  final emoCtrl = TextEditingController(text: editing?.emoticon ?? '🎯');
  final targetCtrl = TextEditingController(
    text: editing != null ? IdrFormatters.formatInt(editing.targetIdr) : '',
  );
  final savedCtrl = TextEditingController(
    text: editing != null && editing.currentSavedIdr > 0
        ? IdrFormatters.formatInt(editing.currentSavedIdr)
        : '0',
  );
  final monthlyCtrl = TextEditingController(
    text: editing != null && editing.monthlyAutoIdr > 0
        ? IdrFormatters.formatInt(editing.monthlyAutoIdr)
        : '0',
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
            12,
            16,
            18 + MediaQuery.of(ctx).viewInsets.bottom,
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
                    ctx,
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (editing != null) ...[
                      OutlinedButton(
                        onPressed: () async {
                          await store.deleteSavingsGoal(editing.id);
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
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
                            createdAt: editing?.createdAt ?? nowTs,
                            updatedAt: nowTs,
                            householdId: editing?.householdId,
                            ownerUserId: editing?.ownerUserId,
                            visibility:
                                editing?.visibility ?? RecordVisibility.shared,
                          );
                          await store.saveSavingsGoal(goal);
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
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
    },
  );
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
