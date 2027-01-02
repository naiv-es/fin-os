import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/ledger_engine.dart';
import '../../domain/models.dart';
import '../../domain/wib_clock.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import 'naives_wordmark.dart';

/// Emoji icon helper mapped cleanly from [AccountType] with zero data-layer mutation.
String kakeiboAccountEmoticon(AccountType type) => switch (type) {
      AccountType.bank => '🏦',
      AccountType.ewallet => '📱',
      AccountType.cash => '💵',
      AccountType.cc => '💳',
      AccountType.clearing => '⇄',
      AccountType.rdn => '📈',
      AccountType.loan => '🧾',
      AccountType.fixedAsset => '🏡',
    };

/// Reusable tactile `48dp` Account Dropdown Pill opening a **Grouped Modal Bottom Sheet**:
/// *Liquid Banks* | *E-Wallets & Cash* | *Credit Cards (Avail Limit)* | *Custody & Clearing*.
/// Includes live IDR balances and an instant search bar whenever `accounts.length > 8`.
class AccountDropdownField extends StatelessWidget {
  const AccountDropdownField({
    super.key,
    required this.accounts,
    required this.selectedId,
    required this.onSelected,
    this.positions = const {},
    this.label,
    this.masked = false,
    this.allowAllOption = false,
    this.allLabel = 'All Accounts',
    this.height = 48,
    this.compact = false,
  });

  final List<Account> accounts;
  final String? selectedId;
  final ValueChanged<String> onSelected;
  final Map<String, AccountPosition> positions;
  final String? label;
  final bool masked;
  final bool allowAllOption;
  final String allLabel;
  final double height;
  final bool compact;

  String _summaryText() {
    if (allowAllOption && (selectedId == null || selectedId == 'all')) {
      return allLabel;
    }
    final match = accounts.where((a) => a.id == selectedId);
    if (match.isEmpty) return 'Select account';
    return match.first.name;
  }

  String _summaryEmoticon() {
    if (allowAllOption && (selectedId == null || selectedId == 'all')) {
      return '🗂';
    }
    final match = accounts.where((a) => a.id == selectedId);
    if (match.isEmpty) return '🏦';
    if (match.first.isPoolMaster) return '💧';
    return kakeiboAccountEmoticon(match.first.accountType);
  }

  int? _selectedBalance() {
    if (allowAllOption && (selectedId == null || selectedId == 'all')) {
      return null;
    }
    final pos = positions[selectedId];
    return pos?.balanceIdr;
  }

  Future<void> _openSheet(BuildContext context) async {
    HapticFeedback.selectionClick();
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _GroupedAccountPickerSheet(
        accounts: accounts,
        selectedId: selectedId,
        positions: positions,
        title: label ?? 'Select Account',
        masked: masked,
        allowAllOption: allowAllOption,
        allLabel: allLabel,
      ),
    );
    if (picked != null) {
      onSelected(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final bal = _selectedBalance();

    return LayoutBuilder(
      builder: (context, constraints) {
        final showInlineBal = bal != null && !compact && constraints.maxWidth >= 220;
        return KakeiboPressScale(
          onTap: () => _openSheet(context),
          scale: 0.98,
          child: Container(
            height: height,
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
            decoration: BoxDecoration(
              color: c.inputBg,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: c.borderStrong),
            ),
            child: Row(
              children: [
                Text(
                  _summaryEmoticon(),
                  style: TextStyle(fontSize: compact ? 13 : 15),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (label != null && !compact)
                        Text(
                          label!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: c.ink3,
                          ),
                        ),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _summaryText(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: compact ? 11.5 : 12,
                                fontWeight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ),
                          if (showInlineBal) ...[
                            const SizedBox(width: 4),
                            Text(
                              '(${IdrFormatters.formatCompactRp(bal, masked: masked)})',
                              maxLines: 1,
                              style: NaivesTypography.money(
                                context,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: c.ink2,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: c.ink2,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _GroupedAccountPickerSheet extends StatefulWidget {
  const _GroupedAccountPickerSheet({
    required this.accounts,
    required this.selectedId,
    required this.positions,
    required this.title,
    required this.masked,
    required this.allowAllOption,
    required this.allLabel,
  });

  final List<Account> accounts;
  final String? selectedId;
  final Map<String, AccountPosition> positions;
  final String title;
  final bool masked;
  final bool allowAllOption;
  final String allLabel;

  @override
  State<_GroupedAccountPickerSheet> createState() =>
      _GroupedAccountPickerSheetState();
}

class _GroupedAccountPickerSheetState extends State<_GroupedAccountPickerSheet> {
  String _query = '';

  List<({String title, Color accent, List<Account> items})> _groups() {
    final q = _query.trim().toLowerCase();
    final filtered = widget.accounts.where((a) {
      if (q.isEmpty) return true;
      return a.name.toLowerCase().contains(q) ||
          a.institution.toLowerCase().contains(q);
    }).toList();

    final c = NaivesColors.of(context);
    final banks = filtered
        .where((a) => a.accountType == AccountType.bank)
        .toList();
    final wallets = filtered
        .where((a) =>
            a.accountType == AccountType.ewallet ||
            a.accountType == AccountType.cash)
        .toList();
    final cards = filtered
        .where((a) =>
            a.accountType == AccountType.cc || a.accountType == AccountType.loan)
        .toList();
    final custody = filtered
        .where((a) =>
            a.accountType == AccountType.rdn ||
            a.accountType == AccountType.clearing ||
            a.accountType == AccountType.fixedAsset)
        .toList();

    return [
      if (banks.isNotEmpty) (title: 'LIQUID BANKS', accent: c.sage, items: banks),
      if (wallets.isNotEmpty)
        (title: 'E-WALLETS & CASH', accent: c.sage, items: wallets),
      if (cards.isNotEmpty)
        (title: 'CREDIT CARDS & LOANS', accent: c.vermilion, items: cards),
      if (custody.isNotEmpty)
        (title: 'CUSTODY & CLEARING', accent: c.indigo, items: custody),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final showSearch = widget.accounts.length > 8;
    final groups = _groups();

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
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
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetHandle(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: NaivesTypography.display(
                      context,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: c.ink2, size: 20),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            if (showSearch) ...[
              const SizedBox(height: 8),
              TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                  hintText: 'Search bank, wallet, or card...',
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ],
            const SizedBox(height: 10),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (widget.allowAllOption && _query.trim().isEmpty) ...[
                    _AccountSheetRow(
                      emoticon: '🗂',
                      name: widget.allLabel,
                      subtitle: 'Show entries across all visible accounts',
                      valueText: '',
                      accent: c.indigo,
                      selected:
                          widget.selectedId == null || widget.selectedId == 'all',
                      onTap: () => Navigator.of(context).pop('all'),
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (final g in groups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                      child: Text(
                        g.title,
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                          color: c.ink2,
                        ),
                      ),
                    ),
                    KakeiboPaperSheet(
                      children: [
                        for (final a in g.items)
                          Builder(
                            builder: (_) {
                              final pos = widget.positions[a.id];
                              final isCc = a.accountType == AccountType.cc;
                              final poolTag = a.isPoolMaster
                                  ? ' • Pool Master'
                                  : a.accountType.isLiquid
                                      ? (a.isInCashPool
                                          ? ' • In Pool'
                                          : ' • Reserve')
                                      : '';
                              final subtitle = isCc && pos != null
                                  ? '${a.institution} • Avail ${IdrFormatters.formatCompactRp(pos.availableLimitIdr, masked: widget.masked)}'
                                  : '${a.institution}$poolTag';
                              final valueText = pos != null
                                  ? IdrFormatters.formatRp(
                                      pos.balanceIdr,
                                      masked: widget.masked,
                                    )
                                  : '';
                              return _AccountSheetRow(
                                emoticon: a.isPoolMaster
                                    ? '💧'
                                    : kakeiboAccountEmoticon(a.accountType),
                                name: a.name,
                                subtitle: subtitle,
                                valueText: valueText,
                                accent: g.accent,
                                selected: widget.selectedId == a.id,
                                onTap: () => Navigator.of(context).pop(a.id),
                              );
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          'No matching accounts.',
                          style: NaivesTypography.uiText(
                            context,
                            color: c.ink2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountSheetRow extends StatelessWidget {
  const _AccountSheetRow({
    required this.emoticon,
    required this.name,
    required this.subtitle,
    required this.valueText,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final String emoticon;
  final String name;
  final String subtitle;
  final String valueText;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        color: selected ? accent.withValues(alpha: 0.08) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.elevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: selected ? accent : c.border),
              ),
              child: Text(emoticon, style: const TextStyle(fontSize: 15)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NaivesTypography.uiText(
                      context,
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NaivesTypography.uiText(
                      context,
                      fontSize: 10.5,
                      color: c.ink2,
                    ),
                  ),
                ],
              ),
            ),
            if (valueText.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                valueText,
                style: NaivesTypography.money(
                  context,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? accent : c.ink,
                ),
              ),
            ],
            if (selected) ...[
              const SizedBox(width: 6),
              Icon(Icons.check_rounded, size: 17, color: accent),
            ],
          ],
        ),
      ),
    );
  }
}

/// Reusable tactile `48dp` Category Dropdown Pill opening a **3-Column Visual Emoticon Grid**
/// showing all categories simultaneously with subtle monthly budget progress micro-bars.
class CategoryDropdownField extends StatelessWidget {
  const CategoryDropdownField({
    super.key,
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    this.categorySpendIdr = const {},
    this.label = 'Category',
    this.height = 48,
  });

  final List<CategoryItem> categories;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final Map<String, int> categorySpendIdr;
  final String? label;
  final double height;

  CategoryItem? get _selected {
    final match = categories.where((c) => c.id == selectedId);
    if (match.isNotEmpty) return match.first;
    return categories.isNotEmpty ? categories.first : null;
  }

  Future<void> _openGrid(BuildContext context) async {
    HapticFeedback.selectionClick();
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _CategoryGridSheet(
        categories: categories,
        selectedId: selectedId,
        categorySpendIdr: categorySpendIdr,
      ),
    );
    if (picked != null) {
      onSelected(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final sel = _selected;
    return KakeiboPressScale(
      onTap: () => _openGrid(context),
      scale: 0.98,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: c.inputBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: c.borderStrong),
        ),
        child: Row(
          children: [
            Text(sel?.emoticon ?? '🏷', style: const TextStyle(fontSize: 15)),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (label != null)
                    Text(
                      label!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: c.ink3,
                      ),
                    ),
                  Text(
                    sel?.name ?? 'Select',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NaivesTypography.uiText(
                      context,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: c.ink2,
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryGridSheet extends StatelessWidget {
  const _CategoryGridSheet({
    required this.categories,
    required this.selectedId,
    required this.categorySpendIdr,
  });

  final List<CategoryItem> categories;
  final String selectedId;
  final Map<String, int> categorySpendIdr;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: c.borderStrong)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetHandle(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Select Category',
                    style: NaivesTypography.display(
                      context,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: c.ink2, size: 20),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Flexible(
              child: GridView.builder(
                shrinkWrap: true,
                itemCount: categories.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.96,
                ),
                itemBuilder: (ctx, i) {
                  final cat = categories[i];
                  final active = cat.id == selectedId;
                  final spent = categorySpendIdr[cat.id] ?? 0;
                  final cap = cat.monthlyBudgetIdr ?? 0;
                  final frac = cap > 0 ? (spent / cap).clamp(0.0, 1.0) : 0.0;
                  final over = cap > 0 && spent > cap;
                  return KakeiboPressScale(
                    onTap: () => Navigator.of(context).pop(cat.id),
                    scale: 0.95,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: active ? c.sageBg : c.elevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: active ? c.sage : c.border,
                          width: active ? 1.4 : 1.0,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            cat.emoticon,
                            style: const TextStyle(fontSize: 22),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            cat.name,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: NaivesTypography.uiText(
                              context,
                              fontSize: 10.5,
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w600,
                              color: c.ink,
                              height: 1.15,
                            ),
                          ),
                          if (cap > 0) ...[
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: SizedBox(
                                height: 3,
                                width: double.infinity,
                                child: Stack(
                                  children: [
                                    Container(
                                      color: c.borderStrong
                                          .withValues(alpha: 0.5),
                                    ),
                                    FractionallySizedBox(
                                      widthFactor: frac,
                                      child: Container(
                                        color: over ? c.vermilion : c.sage,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tactile `Dec 2026 ▾` dropdown sheet with previous-12-month jump list + locked *Hanko* stamp,
/// flanked by crisp prev/next chevrons.
class MonthDropdownPill extends StatelessWidget {
  const MonthDropdownPill({
    super.key,
    required this.selectedYm,
    required this.currentYm,
    required this.lockedPeriods,
    required this.onSelectedYm,
    required this.onShiftMonth,
  });

  final String selectedYm;
  final String currentYm;
  final Set<String> lockedPeriods;
  final ValueChanged<String> onSelectedYm;
  final ValueChanged<int> onShiftMonth;

  Future<void> _openMonthSheet(BuildContext context) async {
    HapticFeedback.selectionClick();
    final options = [
      for (var delta = 1; delta >= -11; delta--)
        WibClock.shiftYm(currentYm, delta),
    ];
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final c = NaivesColors.of(ctx);
        return SafeArea(
          top: false,
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.65,
            ),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: c.borderStrong)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SheetHandle(),
                Text(
                  'Jump to Month',
                  style: NaivesTypography.display(
                    ctx,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      KakeiboPaperSheet(
                        children: [
                          for (final ym in options)
                            InkWell(
                              onTap: () => Navigator.of(ctx).pop(ym),
                              child: Container(
                                color: ym == selectedYm
                                    ? c.sageBg
                                    : Colors.transparent,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        WibClock.formatMonthLabel(ym),
                                        style: NaivesTypography.money(
                                          ctx,
                                          fontSize: 13,
                                          fontWeight: ym == selectedYm
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: ym == selectedYm
                                              ? c.sage
                                              : c.ink,
                                        ),
                                      ),
                                    ),
                                    if (lockedPeriods.contains(ym)) ...[
                                      const HankoSeal(glyph: '済', size: 18),
                                      const SizedBox(width: 8),
                                    ],
                                    if (ym == selectedYm)
                                      Icon(
                                        Icons.check_rounded,
                                        size: 16,
                                        color: c.sage,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && picked != selectedYm) {
      onSelectedYm(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final isLocked = lockedPeriods.contains(selectedYm);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ChevronBtn(
          icon: Icons.chevron_left_rounded,
          tooltip: 'Previous Month',
          onTap: () => onShiftMonth(-1),
        ),
        const SizedBox(width: 4),
        KakeiboPressScale(
          onTap: () => _openMonthSheet(context),
          child: Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: c.elevated,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: c.borderStrong),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isLocked) ...[
                  const HankoSeal(glyph: '済', size: 14),
                  const SizedBox(width: 4),
                ],
                Text(
                  WibClock.formatMonthLabel(selectedYm),
                  style: NaivesTypography.money(
                    context,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 14,
                  color: c.ink2,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 4),
        _ChevronBtn(
          icon: Icons.chevron_right_rounded,
          tooltip: 'Next Month',
          onTap: () => onShiftMonth(1),
        ),
      ],
    );
  }
}

class _ChevronBtn extends StatelessWidget {
  const _ChevronBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 28,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.elevated,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.border),
          ),
          child: Icon(icon, size: 16, color: c.ink),
        ),
      ),
    );
  }
}

/// Compact header Lens Dropdown Pill (`Vian ▾` / `Shella ▾` / `Household ▾`)
/// switching personal / partner / consolidated views and updating active mascot persona.
class LensDropdownPill extends StatelessWidget {
  const LensDropdownPill({
    super.key,
    required this.activeLens,
    required this.selfName,
    required this.partnerName,
    required this.onChanged,
  });

  final HouseholdLens activeLens;
  final String selfName;
  final String partnerName;
  final ValueChanged<HouseholdLens> onChanged;

  String get _label => switch (activeLens) {
        HouseholdLens.me => selfName,
        HouseholdLens.partner => partnerName,
        HouseholdLens.household => 'Household',
      };

  Color _accentFor(NaivesColors c, HouseholdLens lens) => switch (lens) {
        HouseholdLens.me => MascotPersona.fromUserKey(selfName) ==
                MascotPersona.marshella
            ? c.sakura
            : c.sage,
        HouseholdLens.partner => MascotPersona.fromUserKey(partnerName) ==
                MascotPersona.marshella
            ? c.sakura
            : c.sage,
        HouseholdLens.household => c.indigo,
      };

  Future<void> _openSheet(BuildContext context) async {
    HapticFeedback.selectionClick();
    final picked = await showModalBottomSheet<HouseholdLens>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final c = NaivesColors.of(ctx);
        final items = [
          (
            HouseholdLens.me,
            selfName,
            'Personal books & cards',
            MascotPersona.fromUserKey(selfName),
          ),
          (
            HouseholdLens.partner,
            partnerName,
            'Partner books & cards',
            MascotPersona.fromUserKey(partnerName),
          ),
          (
            HouseholdLens.household,
            'Household',
            'Consolidated • Inter-spouse transfers Net Rp 0',
            MascotPersona.fromUserKey(selfName),
          ),
        ];
        return SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: c.borderStrong)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SheetHandle(),
                Text(
                  'Ledger Lens',
                  style: NaivesTypography.display(
                    ctx,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                KakeiboPaperSheet(
                  children: [
                    for (final item in items)
                      InkWell(
                        onTap: () => Navigator.of(ctx).pop(item.$1),
                        child: Container(
                          color: item.$1 == activeLens
                              ? _accentFor(c, item.$1).withValues(alpha: 0.09)
                              : Colors.transparent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(9),
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  color: c.elevated,
                                  child: item.$1 == HouseholdLens.household
                                      ? Icon(
                                          Icons.home_outlined,
                                          size: 18,
                                          color: c.indigo,
                                        )
                                      : NaivesMascot(
                                          mood: MascotMood.appIcon,
                                          persona: item.$4,
                                          size: 34,
                                          preferLineSticker: false,
                                        ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.$2,
                                      style: NaivesTypography.uiText(
                                        ctx,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: c.ink,
                                      ),
                                    ),
                                    Text(
                                      item.$3,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NaivesTypography.uiText(
                                        ctx,
                                        fontSize: 10.5,
                                        color: c.ink2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (item.$1 == activeLens)
                                Icon(
                                  Icons.check_rounded,
                                  size: 18,
                                  color: _accentFor(c, item.$1),
                                ),
                            ],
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
    if (picked != null && picked != activeLens) {
      onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final accent = _accentFor(c, activeLens);
    return KakeiboPressScale(
      onTap: () => _openSheet(context),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6.5,
              height: 6.5,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                _label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NaivesTypography.uiText(
                  context,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: c.ink,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 15,
              color: c.ink2,
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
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

/// Reusable tactile picker for pooled-cash payment source tags (`myBCA`, `BRImo`,
/// `Krom`, `Livin'`, `GoPay`, `Cash`, or custom). Works in both Quick Record
/// (`allowAllOption: false`) and Ledger filters (`allowAllOption: true`).
class PaymentSourceTagDropdownField extends StatelessWidget {
  const PaymentSourceTagDropdownField({
    super.key,
    required this.tags,
    required this.selectedTag,
    required this.onSelected,
    this.allowAllOption = false,
    this.compact = false,
    this.label,
    this.height = 40,
  });

  final List<String> tags;
  final String? selectedTag;
  final ValueChanged<String?> onSelected;
  final bool allowAllOption;
  final bool compact;
  final String? label;
  final double height;

  String _displayText() {
    if (allowAllOption) {
      if (selectedTag == null || selectedTag!.isEmpty || selectedTag == 'all') {
        return 'All Sources';
      }
      return selectedTag!;
    }
    if (selectedTag == null || selectedTag!.isEmpty) {
      return 'Source: Any';
    }
    return 'Source: $selectedTag';
  }

  Future<void> _openSheet(BuildContext context) async {
    HapticFeedback.selectionClick();
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PaymentSourceTagSheet(
        tags: tags,
        selectedTag: selectedTag,
        allowAllOption: allowAllOption,
      ),
    );
    if (picked == null) return;
    if (picked == '__CLEAR__') {
      onSelected(allowAllOption ? 'all' : null);
    } else {
      onSelected(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final isActive = selectedTag != null &&
        selectedTag!.isNotEmpty &&
        selectedTag != 'all';

    if (allowAllOption) {
      return KakeiboPressScale(
        onTap: () => _openSheet(context),
        scale: 0.98,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: c.inputBg,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: isActive ? c.sage : c.borderStrong,
            ),
          ),
          child: Row(
            children: [
              const Text('🏷', style: TextStyle(fontSize: 14)),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (label != null)
                      Text(
                        label!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: c.ink3,
                        ),
                      ),
                    Text(
                      _displayText(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isActive ? c.sage : c.ink,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: c.ink2,
              ),
            ],
          ),
        ),
      );
    }

    return KakeiboPressScale(
      onTap: () => _openSheet(context),
      scale: 0.96,
      child: Container(
        height: compact ? 30 : height,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: isActive ? c.sageBg : c.elevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: isActive ? c.sage : c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _displayText(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NaivesTypography.uiText(
                  context,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: isActive ? c.sage : c.ink2,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: isActive ? c.sage : c.ink2,
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentSourceTagSheet extends StatefulWidget {
  const _PaymentSourceTagSheet({
    required this.tags,
    required this.selectedTag,
    required this.allowAllOption,
  });

  final List<String> tags;
  final String? selectedTag;
  final bool allowAllOption;

  @override
  State<_PaymentSourceTagSheet> createState() => _PaymentSourceTagSheetState();
}

class _PaymentSourceTagSheetState extends State<_PaymentSourceTagSheet> {
  final _customCtrl = TextEditingController();

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final isClear = widget.selectedTag == null ||
        widget.selectedTag!.isEmpty ||
        widget.selectedTag == 'all';
    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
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
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetHandle(),
            Text(
              widget.allowAllOption
                  ? 'Filter by Source Rail'
                  : 'Payment Source Tag',
              style: NaivesTypography.display(
                context,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.allowAllOption
                  ? 'Show pooled entries tagged with a specific bank or e-wallet.'
                  : 'Optional note for which bank/wallet paid (no extra account needed).',
              style: NaivesTypography.uiText(
                context,
                fontSize: 11.5,
                color: c.ink2,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: Text(
                    widget.allowAllOption ? 'All Sources' : 'None / Any',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  selected: isClear,
                  onSelected: (_) => Navigator.of(context).pop('__CLEAR__'),
                ),
                for (final tag in widget.tags)
                  ChoiceChip(
                    label: Text(
                      tag,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: widget.selectedTag == tag,
                    onSelected: (_) => Navigator.of(context).pop(tag),
                  ),
              ],
            ),
            if (!widget.allowAllOption) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Custom tag (e.g. DANA, Jenius)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () {
                      final custom = _customCtrl.text.trim();
                      if (custom.isNotEmpty) {
                        Navigator.of(context).pop(custom);
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.sage,
                      foregroundColor: c.onPrimary,
                    ),
                    child: const Text('Use'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Unified Tokyo Kakeibo modal bottom sheet replacing raw Material `AlertDialog`s.
Future<T?> showKakeiboModalSheet<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  bool isDanger = false,
  Key? sheetKey,
  VoidCallback? onDispose,
  required Widget Function(BuildContext sheetCtx) builder,
}) {
  var mountedOnce = false;
  var disposed = false;
  void runDisposeOnce() {
    if (!disposed) {
      disposed = true;
      onDispose?.call();
    }
  }

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      final c = NaivesColors.of(sheetCtx);
      return _KakeiboModalHost(
        onMount: () => mountedOnce = true,
        onDispose: runDisposeOnce,
        child: SafeArea(
          top: false,
          child: Container(
            key: sheetKey ?? const ValueKey('kakeibo_modal_sheet'),
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.88,
            ),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(
                top: BorderSide(
                  color: isDanger
                      ? c.vermilion.withValues(alpha: 0.65)
                      : c.borderStrong,
                ),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              18 + MediaQuery.viewInsetsOf(sheetCtx).bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _SheetHandle(),
                  Text(
                    title,
                    style: NaivesTypography.display(
                      sheetCtx,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700,
                      color: isDanger ? c.vermilion : c.ink,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: NaivesTypography.uiText(
                        sheetCtx,
                        fontSize: 12,
                        color: c.ink2,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  builder(sheetCtx),
                ],
              ),
            ),
          ),
        ),
      );
    },
  ).whenComplete(() {
    if (!mountedOnce) runDisposeOnce();
  });
}

class _KakeiboModalHost extends StatefulWidget {
  const _KakeiboModalHost({
    required this.onMount,
    required this.onDispose,
    required this.child,
  });

  final VoidCallback onMount;
  final VoidCallback onDispose;
  final Widget child;

  @override
  State<_KakeiboModalHost> createState() => _KakeiboModalHostState();
}

class _KakeiboModalHostState extends State<_KakeiboModalHost> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class KakeiboOptionItem<T> {
  const KakeiboOptionItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.leading,
  });

  final T value;
  final String label;
  final String? subtitle;
  final Widget? leading;
}

Future<T?> showKakeiboOptionPicker<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required List<KakeiboOptionItem<T>> options,
  T? selectedValue,
}) {
  HapticFeedback.selectionClick();
  return showKakeiboModalSheet<T>(
    context: context,
    title: title,
    subtitle: subtitle,
    builder: (ctx) {
      final c = NaivesColors.of(ctx);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Builder(
              builder: (_) {
                final opt = options[i];
                final selected = opt.value == selectedValue;
                return InkWell(
                  borderRadius: BorderRadius.circular(13),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(ctx).pop(opt.value);
                  },
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 46),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? c.sageBg : c.elevated,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: selected ? c.sage : c.border,
                        width: selected ? 1.3 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        if (opt.leading != null) ...[
                          opt.leading!,
                          const SizedBox(width: 9),
                        ],
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                opt.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTypography.uiText(
                                  ctx,
                                  fontSize: 13,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: selected ? c.sage : c.ink,
                                ),
                              ),
                              if (opt.subtitle != null &&
                                  opt.subtitle!.isNotEmpty) ...[
                                const SizedBox(height: 1),
                                Text(
                                  opt.subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NaivesTypography.uiText(
                                    ctx,
                                    fontSize: 11,
                                    color: c.ink2,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (selected) ...[
                          const SizedBox(width: 8),
                          Icon(Icons.check_rounded, size: 18, color: c.sage),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      );
    },
  );
}

/// Compact Kakeibo selector pill opening [showKakeiboOptionPicker] instead of raw `DropdownButton`.
class KakeiboOptionPill<T> extends StatelessWidget {
  const KakeiboOptionPill({
    super.key,
    this.pillKey,
    required this.selectedValue,
    required this.options,
    required this.sheetTitle,
    required this.onSelected,
    this.sheetSubtitle,
    this.height = 32,
    this.accent,
    this.emptyLabel = 'None',
    this.fullWidth = false,
  });

  final Key? pillKey;
  final T? selectedValue;
  final List<KakeiboOptionItem<T>> options;
  final String sheetTitle;
  final String? sheetSubtitle;
  final ValueChanged<T> onSelected;
  final double height;
  final Color? accent;
  final String emptyLabel;
  final bool fullWidth;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    KakeiboOptionItem<T>? active;
    for (final opt in options) {
      if (opt.value == selectedValue) {
        active = opt;
        break;
      }
    }
    final displayText = active?.label ??
        (options.isNotEmpty ? options.first.label : emptyLabel);
    final fg = accent ?? c.ink;

    return InkWell(
      key: pillKey,
      borderRadius: BorderRadius.circular(fullWidth ? 13 : 999),
      onTap: options.isEmpty
          ? null
          : () async {
              final picked = await showKakeiboOptionPicker<T>(
                context: context,
                title: sheetTitle,
                subtitle: sheetSubtitle,
                options: options,
                selectedValue: selectedValue,
              );
              if (picked != null) onSelected(picked);
            },
      child: Container(
        height: height,
        width: fullWidth ? double.infinity : null,
        padding: EdgeInsets.symmetric(horizontal: fullWidth ? 11 : 10),
        decoration: BoxDecoration(
          color: fullWidth ? c.inputBg : c.elevated,
          borderRadius: BorderRadius.circular(fullWidth ? 13 : 999),
          border: Border.all(color: c.borderStrong),
        ),
        child: Row(
          mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (fullWidth)
              Expanded(
                child: Text(
                  displayText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NaivesTypography.money(
                    context,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: options.isEmpty ? c.ink3 : fg,
                  ),
                ),
              )
            else
              Flexible(
                child: Text(
                  displayText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NaivesTypography.money(
                    context,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: options.isEmpty ? c.ink3 : fg,
                  ),
                ),
              ),
            const SizedBox(width: 3),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: options.isEmpty ? c.ink3 : c.ink2,
            ),
          ],
        ),
      ),
    );
  }
}


