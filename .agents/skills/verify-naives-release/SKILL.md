---
name: verify-naives-release
description: Runs the 6-gate accounting, migration, parser, static analysis, responsive layout, and release APK verification suite for Naives Accountant before shipping to Xiaomi 15T.
---

# Skill: Verify Naives Accountant Release (6 Hard Gates)

Run and report pass/fail evidence for ALL 6 gates—never declare completion without real command output:

1. **Gate 1 — Accounting Identity & Bug Regression Proof (`flutter test test/domain/`):**
   - Assert `Assets - Liabilities == Investable Net Worth` across 50 randomized operations (expenses, transfers + fees, split-tender, CC payments, cicilan post + atomic undo, RDN funding, reconciliation adjustments).
   - Assert editing live `usd_idr` mutates FX P&L cleanly while historical `cost_idr_frozen` remains invariant.
   - Assert transactions strictly before `opening_balance_date` do NOT alter account balances.
2. **Gate 2 — SQLite Migration Survival (`flutter test test/data/`):**
   - Load v1/v2 SQLite fixture, execute `onUpgrade` to `v3`, verify 0 rows lost, 0 null violations, and identical account balances.
3. **Gate 3 — Indonesian Parser & Dedupe Torture Test:**
   - Assert `Rp 41.062,00` -> `41062`, `IDR 400,000.00` -> `400000`, `-Rp 54.500` -> `-54500`.
   - Assert RFC-4180 parses `22/12/2026,"PLANET BAN, Ceger","-Rp 35.000,00",REF276482` cleanly.
   - Assert re-importing identical CSV inserts `0` rows (`UNIQUE(source_hash)`), and twin `BRImo QRIS + Notification BRI` alerts merge into `1` KK BRI entry.
4. **Gate 4 — Static Analysis & Widget Tests:**
   - `flutter analyze` = 0 errors, 0 warnings.
   - `flutter test` = 100% green (including `NaivesMascot` tests with `disableAnimations: true` and `false`, and CRUD Undo flows).
5. **Gate 5 — Layout & Asset Budget Audit:**
   - Verify Sumi Dark & Washi Light at `390x844` and `412x915` with `textScaleFactor = 1.15`: 0 RenderFlex overflows, 0 FAB overlaps, 0 clipped URLs.
   - Confirm total `assets/mascot/` WebP+SVG footprint `< 250 KB`.
6. **Gate 6 — Xiaomi 15T Release APK Build:**
   - `flutter build apk --release --split-per-abi` succeeds; verify `app-arm64-v8a-release.apk` `< 28 MB`.
