import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../theme/naives_theme.dart';

/// Sleek 3-lens segmented pill switcher (`Me | Partner | Household`) shared across
/// Overview, Cash, and Portfolio tabs.
class HouseholdLensSwitcher extends StatelessWidget {
  const HouseholdLensSwitcher({
    super.key,
    required this.activeLens,
    required this.onChanged,
    this.eliminatedSpouseTransferIdr = 0,
    this.meLabel = 'Me',
    this.partnerLabel = 'Partner',
    this.householdLabel = 'Household',
  });

  final HouseholdLens activeLens;
  final ValueChanged<HouseholdLens> onChanged;
  final int eliminatedSpouseTransferIdr;
  final String meLabel;
  final String partnerLabel;
  final String householdLabel;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final options = [
      (HouseholdLens.me, meLabel, Icons.person_outline_rounded, 'lens_me'),
      (HouseholdLens.partner, partnerLabel, Icons.favorite_border_rounded, 'lens_partner'),
      (HouseholdLens.household, householdLabel, Icons.home_outlined, 'lens_household'),
    ];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: options.map((opt) {
          final lens = opt.$1;
          final label = opt.$2;
          final icon = opt.$3;
          final keyName = opt.$4;
          final active = activeLens == lens;
          final accentColor = lens == HouseholdLens.household
              ? c.indigo
              : lens == HouseholdLens.partner
                  ? c.sakura
                  : c.sage;

          return Expanded(
            child: GestureDetector(
              key: ValueKey(keyName),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (active) return;
                HapticFeedback.selectionClick();
                onChanged(lens);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                decoration: BoxDecoration(
                  color: active ? c.elevated : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: active
                      ? Border.all(color: accentColor.withValues(alpha: 0.45))
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      icon,
                      size: 13.5,
                      color: active ? accentColor : c.ink2,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                          color: active ? c.ink : c.ink2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// Compact read-only indicator banner shown across Overview, Cash, and Wealth
/// whenever viewing the partner's ledger (`HouseholdLens.partner`).
class PartnerReadOnlyBanner extends StatelessWidget {
  const PartnerReadOnlyBanner({
    super.key,
    required this.partnerName,
    required this.selfName,
    required this.onSwitchToMe,
    required this.onSwitchToHousehold,
  });

  final String partnerName;
  final String selfName;
  final VoidCallback onSwitchToMe;
  final VoidCallback onSwitchToHousehold;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Container(
      key: const ValueKey('partner_read_only_banner'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: c.sakuraBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.sakura.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lock_outline_rounded, size: 15, color: c.sakura),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  "Viewing $partnerName's Ledger (Read-Only)",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              InkWell(
                onTap: onSwitchToMe,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.sage.withValues(alpha: 0.55)),
                  ),
                  child: Text(
                    'My Ledger ($selfName)',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: c.sage,
                    ),
                  ),
                ),
              ),
              InkWell(
                onTap: onSwitchToHousehold,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.indigo.withValues(alpha: 0.55)),
                  ),
                  child: Text(
                    'Household',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: c.indigo,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

