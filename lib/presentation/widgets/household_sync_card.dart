import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/sync/sync_engine.dart';
import '../../domain/sync_rules.dart';
import '../motion/naives_motion.dart';
import '../screens/quick_record_sheet.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';

/// Vault Onboarding & Live Sync Card for Supabase Household v4 (Sub-Phase 4B):
/// - Email/Password Sign-In & Sign-Up
/// - Create Household
/// - Generate 6-Digit Partner Invite Code (15-min SHA-256 hashed)
/// - Join Household via `join_household_by_code` RPC
/// - Manual Sync Now & Pending Outbox status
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
  final _displayNameCtrl = TextEditingController();
  final _householdNameCtrl = TextEditingController(text: 'Our Household');
  final _inviteCodeCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _displayNameCtrl.dispose();
    _householdNameCtrl.dispose();
    _inviteCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _runAction(Future<void> Function() fn) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
    } catch (e) {
      widget.onToast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final st = widget.store;
    final syncState = st.syncState;
    final session = st.householdSession;
    final invite = st.activeInvite;

    final (pillText, pillColor, pillBg) = switch (syncState) {
      SyncEngineState.offlineUnconfigured => ('Local-Only', c.ink2, c.elevated),
      SyncEngineState.signedOut => ('Signed Out', c.ochre, c.ochreBg),
      SyncEngineState.needsHousehold => ('Setup Needed', c.indigo, c.indigoBg),
      SyncEngineState.syncing => ('Syncing...', c.indigo, c.indigoBg),
      SyncEngineState.error => ('Sync Error', c.vermilion, c.vermilionBg),
      SyncEngineState.idle => (
          st.pendingOpsCount > 0
              ? '${st.pendingOpsCount} Pending'
              : 'Synced',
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
                      'Android APK + iPhone 16 PWA • Realtime LWW + Private RLS',
                      maxLines: 2,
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

          if (syncState == SyncEngineState.offlineUnconfigured) ...[
            Text(
              'Running in full offline local-only mode (Drift SQLite v4). '
              'Build with --dart-define=SUPABASE_URL=... and --dart-define=SUPABASE_ANON_KEY=... '
              'to enable 2-user household sync.',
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
            // Step 1: Email/Password Sign-In or Create Account
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email',
                hintText: 'you@example.com',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _passCtrl,
              obscureText: true,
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
                              await st.signInHousehold(
                                email: _emailCtrl.text,
                                password: _passCtrl.text,
                              );
                              widget.onToast('Signed in to Household Sync');
                            }),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.sage,
                      foregroundColor: const Color(0xFF101412),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Sign In',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _runAction(() async {
                              await st.signUpHousehold(
                                email: _emailCtrl.text,
                                password: _passCtrl.text,
                                displayName: _displayNameCtrl.text,
                              );
                              widget.onToast('Account created & signed in');
                            }),
                    child: const Text('Create Account'),
                  ),
                ),
              ],
            ),
          ] else if (!session.hasHousehold) ...[
            // Step 2: Create Household OR Join via 6-Digit Invite Code
            Text(
              'Signed in as ${session.email}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: c.ink,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _displayNameCtrl,
              decoration: const InputDecoration(
                labelText: 'Your Display Name (optional)',
                hintText: 'e.g. Husband / Wife',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Option A — Start a New Household',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: c.sage,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _householdNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Household Name',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _busy
                      ? null
                      : () => _runAction(() async {
                            final s = await st.createHousehold(
                              name: _householdNameCtrl.text,
                              displayName: _displayNameCtrl.text,
                            );
                            widget.onToast(
                              'Created household "${s.householdName ?? 'Household'}"',
                            );
                          }),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: c.sage,
                    foregroundColor: const Color(0xFF101412),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Create',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(color: c.border, height: 1),
            const SizedBox(height: 10),
            Text(
              'Option B — Join Partner with 6-Digit Code',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: c.indigo,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inviteCodeCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: NaivesTheme.tabular(
                      context,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                    decoration: const InputDecoration(
                      labelText: '6-Digit Invite Code',
                      counterText: '',
                      hintText: '123456',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _runAction(() async {
                            final code = _inviteCodeCtrl.text.trim();
                            if (!InviteCodeHelper.isValid6DigitCode(code)) {
                              widget.onToast('Enter a valid 6-digit code');
                              return;
                            }
                            final s = await st.joinHouseholdByCode(
                              code: code,
                              displayName: _displayNameCtrl.text,
                            );
                            widget.onToast(
                              'Joined "${s.householdName ?? 'Household'}"!',
                            );
                          }),
                  child: const Text('Join'),
                ),
              ],
            ),
            const SizedBox(height: 8),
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
            // Step 3: Active 2-User Household Sync + 6-Digit Partner Invite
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
                          session.householdName ?? 'Household',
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
                        text: (session.role ?? 'member').toUpperCase(),
                        color: c.indigo,
                        background: c.indigoBg,
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${session.email} • Outbox: ${st.pendingOpsCount} pending',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NaivesTheme.tabular(
                      context,
                      fontSize: 10.5,
                      color: c.ink2,
                    ),
                  ),
                  if (st.syncLastError != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      st.syncLastError!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: c.vermilion),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (invite != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.sageBg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: c.sage),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'PARTNER INVITE (15 MIN • SHA-256)',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: c.sage,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            invite.plaintextCode,
                            style: NaivesTheme.tabular(
                              context,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: c.ink,
                            ),
                          ),
                        ],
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
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _runAction(() async {
                              final r = await st.syncHouseholdNow();
                              widget.onToast(
                                'Synced: ${r.pushedOps} pushed, ${r.appliedRows} applied',
                              );
                            }),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.sage,
                      foregroundColor: const Color(0xFF101412),
                      elevation: 0,
                    ),
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: const Text(
                      'Sync Now',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _runAction(() async {
                              final inv = await st.generatePartnerInvite();
                              widget.onToast(
                                'Invite ${inv.plaintextCode} ready (valid 15 min)',
                              );
                            }),
                    icon: const Icon(Icons.person_add_outlined, size: 16),
                    label: const Text(
                      'Invite Partner',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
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
          ],
        ],
      ),
    );
  }
}
