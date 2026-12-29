import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/sync/sync_engine.dart';
import '../../domain/sync_rules.dart';
import '../motion/naives_motion.dart';
import '../screens/quick_record_sheet.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';

/// Zero-Friction Household Sync Card (v4):
/// - Auto-identifies Android APK as **Vian** (`owner`) and Web PWA as **Shella** (`partner`).
/// - Automatically joins/creates the shared **Vian & Shella** household on sign-in/sign-up
///   via `ensure_default_household()` (zero 6-digit invite codes required).
/// - Keeps manual 6-digit invite flow collapsed under "Advanced" for optional fallback.
class HouseholdSyncCard extends StatefulWidget {
  const HouseholdSyncCard({
    super.key,
    required this.store,
    required this.onToast,
  });

  final NaivesStore store;
  final ToastCallback onToast;

  @override
  State<HouseholdSyncCard> createState() => _HouseholdSyncCardState();
}

class _HouseholdSyncCardState extends State<HouseholdSyncCard> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _inviteCodeCtrl = TextEditingController();
  bool _busy = false;
  String? _inlineError;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _inviteCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _runAction(Future<void> Function() fn) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _inlineError = null;
    });
    try {
      await fn();
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '').replaceFirst('StateError: ', '');
      if (mounted) setState(() => _inlineError = msg);
      widget.onToast(msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final st = widget.store;
    final id = st.identity;
    final syncState = st.syncState;
    final session = st.householdSession;
    final invite = st.activeInvite;
    final resolvedDisplayName = (session?.displayName?.trim().isNotEmpty ?? false)
        ? session!.displayName!.trim()
        : id.selfName;

    final (pillText, pillColor, pillBg) = switch (syncState) {
      SyncEngineState.offlineUnconfigured => ('Local-Only', c.ink2, c.elevated),
      SyncEngineState.signedOut => ('Signed Out', c.ochre, c.ochreBg),
      SyncEngineState.needsHousehold => ('Tap to Link', c.indigo, c.indigoBg),
      SyncEngineState.syncing => ('Syncing...', c.indigo, c.indigoBg),
      SyncEngineState.error => ('Sync Error', c.vermilion, c.vermilionBg),
      SyncEngineState.idle => (
          st.pendingOpsCount > 0 ? '${st.pendingOpsCount} Pending' : 'Synced',
          c.sage,
          c.sageBg,
        ),
    };

    return NaivesSemanticCard(
      stripColor: session?.hasHousehold == true ? c.sage : c.indigo,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Household Cloud Sync (v4)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${id.selfName} • ${id.platformLabel} → ${HouseholdIdentity.defaultHouseholdName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: c.ink2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              NaivesPill(
                text: pillText,
                color: pillColor,
                background: pillBg,
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (_inlineError != null) ...[
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: c.vermilionBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.vermilion.withValues(alpha: 0.4)),
              ),
              child: Text(
                _inlineError!,
                style: TextStyle(fontSize: 11, color: c.vermilion, height: 1.3),
              ),
            ),
            const SizedBox(height: 10),
          ],

          if (syncState == SyncEngineState.offlineUnconfigured) ...[
            Text(
              'Running in full offline local-only mode (Drift SQLite v4) as ${id.selfName}. '
              'Build with --dart-define=SUPABASE_URL=... and --dart-define=SUPABASE_ANON_KEY=... '
              'to enable automatic cloud sync with ${id.partnerName}.',
              style: TextStyle(fontSize: 11, color: c.ink2, height: 1.35),
            ),
            const SizedBox(height: 6),
            Text(
              'Local outbox queue: ${st.pendingOpsCount} queued op(s)',
              style: NaivesTheme.tabular(
                context,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: c.ink2,
              ),
            ),
          ] else if (session == null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: c.elevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.border),
              ),
              child: Row(
                children: [
                  Icon(
                    id.selfName == 'Shella'
                        ? Icons.language_rounded
                        : Icons.phone_android_rounded,
                    size: 16,
                    color: c.sage,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This device connects automatically as ${id.selfName} (${id.platformLabel}). '
                      'No invite code needed.',
                      style: TextStyle(fontSize: 11, color: c.ink2, height: 1.25),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(
                labelText: 'Email',
                hintText: 'you@example.com',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _passCtrl,
              obscureText: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(
                labelText: 'Password',
                hintText: 'Min. 8 characters',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _busy
                        ? null
                        : () => _runAction(() async {
                              if (_emailCtrl.text.trim().isEmpty ||
                                  _passCtrl.text.isEmpty) {
                                throw ArgumentError('Enter email and password.');
                              }
                              final s = await st.signInHousehold(
                                email: _emailCtrl.text,
                                password: _passCtrl.text,
                              );
                              widget.onToast(
                                'Connected as ${id.selfName} • ${s.householdName ?? HouseholdIdentity.defaultHouseholdName}',
                              );
                            }),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.sage,
                      foregroundColor: c.onPrimary,
                      elevation: 0,
                      minimumSize: const Size(0, 44),
                    ),
                    child: Text(
                      _busy ? 'Connecting...' : 'Connect as ${id.selfName}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _runAction(() async {
                            if (_emailCtrl.text.trim().isEmpty ||
                                _passCtrl.text.length < 6) {
                              throw ArgumentError(
                                'Enter email and password (min. 6 characters).',
                              );
                            }
                            final s = await st.signUpHousehold(
                              email: _emailCtrl.text,
                              password: _passCtrl.text,
                              displayName: id.selfName,
                            );
                            widget.onToast(
                              'Welcome ${id.selfName}! Linked to ${s.householdName ?? HouseholdIdentity.defaultHouseholdName}',
                            );
                          }),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  child: const Text('Create Account'),
                ),
              ],
            ),
          ] else if (!session.hasHousehold) ...[
            Text(
              'Signed in as ${session.email}. Tap below to automatically link '
              '${id.selfName} to the shared ${HouseholdIdentity.defaultHouseholdName} books.',
              style: TextStyle(fontSize: 11.5, color: c.ink2, height: 1.35),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _runAction(() async {
                        final s = await st.ensureDefaultHousehold(
                          displayName: id.selfName,
                          preferredRole: id.preferredRole,
                        );
                        widget.onToast(
                          'Linked ${id.selfName} to ${s.householdName ?? HouseholdIdentity.defaultHouseholdName}',
                        );
                      }),
              style: ElevatedButton.styleFrom(
                backgroundColor: c.sage,
                foregroundColor: c.onPrimary,
                elevation: 0,
                minimumSize: const Size(0, 44),
              ),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: Text(
                'Link ${id.selfName} to ${HouseholdIdentity.defaultHouseholdName}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busy
                    ? null
                    : () => _runAction(() async {
                          await st.signOutHousehold();
                          widget.onToast('Signed out (local books preserved)');
                        }),
                child: Text(
                  'Sign Out',
                  style: TextStyle(fontSize: 11.5, color: c.ink2),
                ),
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.elevated,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          session.householdName ??
                              HouseholdIdentity.defaultHouseholdName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                      ),
                      NaivesPill(
                        text: '$resolvedDisplayName • ${(session.role ?? id.preferredRole).toUpperCase()}',
                        color: c.indigo,
                        background: c.indigoBg,
                      ),
                    ],
                  ),
                  if (st.hasIdentityMismatch) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: c.ochreBg,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: c.ochre.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        'Wrong account for ${id.platformLabel}! Currently signed in as '
                        '$resolvedDisplayName (${session.email}). Sign out and sign in with '
                        '${id.selfName}\'s own email so entries logged here are attributed to ${id.selfName}.',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: c.ochre,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 3),
                  Text(
                    '${session.email} • Outbox: ${st.pendingOpsCount} pending'
                    '${st.ledgerEpoch > 0 ? ' • Epoch #${st.ledgerEpoch}' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NaivesTheme.tabular(
                      context,
                      fontSize: 10.5,
                      color: c.ink2,
                    ),
                  ),
                  if (st.lastServerSyncMs > 0 || st.serverClockOffsetMs.abs() >= 2000) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Server cursor synced'
                      '${st.lastServerSyncMs > 0 ? ' • ${DateTime.fromMillisecondsSinceEpoch(st.lastServerSyncMs, isUtc: true).toIso8601String().substring(11, 19)} UTC' : ''}'
                      '${st.serverClockOffsetMs.abs() >= 2000 ? ' • Clock Δ ${(st.serverClockOffsetMs / 1000).round()}s corrected' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NaivesTheme.tabular(
                        context,
                        fontSize: 9.5,
                        color: c.ink3,
                      ),
                    ),
                  ],
                  if (st.schemaOutdated) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: c.vermilionBg,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: c.vermilion.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        'Action required: Live Supabase is still running the old schema (missing v4.5 sync columns). '
                        'Paste & run docs/SUPABASE_HOUSEHOLD_V4.sql in Supabase SQL Editor, then tap Sync Now.',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: c.vermilion,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ] else if (st.needsV51SqlUpgrade) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: c.ochreBg,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: c.ochre.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        'Schema upgrade recommended: Live Supabase is on v${st.cloudSchemaVersion} (pre-v5.1). '
                        'Fixed Assets, Loans, Savings Goals, loan_payment, asset_purchase, and SPLIT rows stay safely queued locally until you run docs/SUPABASE_V5_UPGRADE.sql in Supabase SQL Editor, then tap Sync Now.',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: c.ochre,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ] else if (st.needsV58PortfolioSqlUpgrade) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: c.ochreBg,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: c.ochre.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        'Schema upgrade recommended: Live Supabase is on v${st.cloudSchemaVersion} (pre-v5.8). '
                        'Deposito, Reksadana & SBN / Obligasi holdings stay safely queued locally until you run docs/SUPABASE_V5_8_PORTFOLIO.sql in Supabase SQL Editor, then tap Sync Now.',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: c.ochre,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ] else if (st.syncLastError != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      st.syncLastError!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: c.vermilion),
                    ),
                  ],
                  if (st.failedOpsCount > 0) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${st.failedOpsCount} blocked op(s) quarantined — other rows still sync.',
                            style: TextStyle(
                              fontSize: 10,
                              color: c.ochre,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _runAction(() async {
                                    final n = await st.discardFailedOps();
                                    widget.onToast(
                                      'Cleared $n blocked op(s) from outbox',
                                    );
                                  }),
                          child: Text(
                            'Clear',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: c.vermilion,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _runAction(() async {
                              final r = await st.syncHouseholdNow();
                              widget.onToast(
                                r.hasError
                                    ? 'Sync issue: ${r.errorMessage}'
                                    : 'Synced: ${r.pushedOps} pushed, ${r.appliedRows} applied',
                              );
                            }),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.sage,
                      foregroundColor: c.onPrimary,
                      elevation: 0,
                      minimumSize: const Size(0, 42),
                    ),
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: const Text(
                      'Sync Now',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _runAction(() async {
                            await st.signOutHousehold();
                            widget.onToast('Signed out (local books preserved)');
                          }),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                  ),
                  child: const Text('Sign Out'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  'Advanced: Manual 6-digit invite code',
                  style: TextStyle(fontSize: 11, color: c.ink2),
                ),
                children: [
                  if (invite != null) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: c.sageBg,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: c.sage),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              invite.plaintextCode,
                              style: NaivesTheme.tabular(
                                context,
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                color: c.ink,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: invite.plaintextCode),
                              );
                              widget.onToast('Copied 6-digit invite code');
                            },
                            icon: const Icon(Icons.copy_rounded, size: 15),
                            label: const Text('Copy'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inviteCodeCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Join code (optional)',
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _runAction(() async {
                                  final inv = await st.generatePartnerInvite();
                                  widget.onToast(
                                    'Invite ${inv.plaintextCode} ready (15 min)',
                                  );
                                }),
                        child: const Text('Generate'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
