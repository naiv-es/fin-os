---
name: execute-naives-milestone
description: Executes a single isolated milestone (M1, M2, M3, or M4) from docs/MASTER_SPEC_V3.md and docs/SQLITE_SCHEMA_V3.sql under strict zero-breakage rules. Use whenever implementing or upgrading Naives Accountant features.
---

# Skill: Execute Naives Accountant Milestone

## Step 1: Lock Scope & Inspect Reference
1. Read `GEMINI.md`, `docs/MASTER_SPEC_V3.md`, `docs/SQLITE_SCHEMA_V3.sql`, and (for M2/M3) `preview/naives_accountant_prototype_v3.html`.
2. Confirm which single milestone (`M1`, `M2`, `M3`, or `M4`) is requested. NEVER combine unrelated milestones into one commit.
3. Verify layer boundaries:
   - **M1:** Touch ONLY `lib/domain/`, `lib/data/`, `test/domain/`, `test/data/`.
   - **M2:** Touch ONLY `lib/presentation/`, `assets/mascot/`, `pubspec.yaml`, `test/presentation/`. Do NOT alter `lib/domain/` equations.
   - **M3:** Add Reconciliation Drawer, Android 16/HyperOS 3.1 `flutter_local_notifications` (4 channels), Monthly Closing Wizard, Evaluation Scorecard, and SPT 31 Dec Export.
   - **M4:** Add opt-in Android `NotificationListenerService` (`pending_captures` approval queue) and optional encrypted household sync adapter behind feature flags.

## Step 2: Plan Gate (Mobile-Friendly Checklist)
Present a concise phase checklist (<= 10 lines) listing exact files to create/modify and tests to add. Wait for user approval before writing code unless user explicitly pre-approved execution.

## Step 3: Implement & Protect Working Code
- Apply transactional SQLite migrations (`onUpgrade`) with pre-migration DB copy—NEVER `DROP TABLE`.
- Use pure integer IDR math (`int`), frozen `trade_fx_rate`, `opening_balance_date`, atomic `linked_cicilan_id`, RFC-4180 CSV parser, and `Asia/Jakarta` WIB clock.
- Enforce zero RenderFlex overflow at `390x844` and `412x915` in both Sumi Dark and Washi Light themes.

## Step 4: Mandatory Verification Gate (Do Not Skip)
Run:
1. `flutter analyze` -> MUST return 0 errors, 0 warnings.
2. `flutter test` -> MUST pass 100% (including all prior milestone regression tests).
3. Summarize pass counts, diff files, and remaining risks in a 6-line mobile review card before committing to branch `feat/naives-m<N>`.
