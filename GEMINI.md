---
description: Consolidated architecture constitution, zero-breakage engineering guardrails, Indonesian financial topology, Japanese Washi/Sumi UI standards, and Antigravity Mobile execution rules for Naives Accountant (v3.0).
---

# Naives Accountant — Root Constitution (Antigravity Mobile & Desktop)

**Brand Name:** `naives accountant`
**Slogan:** *"We are all naive about money, so we trace it."*
**Target Device:** Xiaomi 15T (Android 16 / HyperOS 3.1, 6.83" 120Hz AMOLED, 2772x1280, 19.5:9)
**Single Source of Truth:** Local-First Flutter APK (`sqflite` / SQLite v3, pure integer math, zero mandatory paid services).

---

## 1. Zero-Breakage Engineering Guardrails (Non-Negotiable)
1. **Strict 3-Layer Isolation:**
   - `lib/domain/`: Pure Dart accounting engine, integer IDR math, double-entry postings, IDR formatters, RFC-4180 CSV parser, SHA-256 & BRImo/KK-BRI dedupe, reconciliation drift engine, and evaluation scorecard (**ZERO Flutter UI imports**).
   - `lib/data/`: SQLite repositories and transactional versioned migrations (`docs/SQLITE_SCHEMA_V3.sql`). NEVER `DROP TABLE` user data; copy DB snapshot before any `onUpgrade`.
   - `lib/presentation/`: Screens, Washi/Sumi theme tokens, lightweight charts, calculator Quick Record sheet, LINE/3D mascot widgets, and 120Hz GPU-only motion. UI refactors MUST NEVER touch `lib/domain/` math.
2. **Mandatory Verification Gate:** Run `flutter analyze` (0 errors, 0 warnings) AND `flutter test` (100% pass) after every milestone. Never weaken or delete an existing test.
3. **Incremental Delivery:** Execute ONE milestone per branch/PR (`M1 -> M2 -> M3 -> M4`). Wait for one-handed mobile review approval between milestones.
4. **Zero Fabrication & Secrets Hygiene:** Never invent user account numbers, CC billing days, or API keys. Never commit secrets to Git or `.agents/environment.json`. Keep BYOK Gemini Vision API key strictly in OS Keystore/Keychain (`flutter_secure_storage`).

---

## 2. Accounting Invariants (Zero Double-Counting)
- **Pure Integer Math:** Store ALL IDR amounts as exact `int` (zero `double` drift). Store USD holdings with frozen purchase-time `trade_fx_rate` (`int`) so changing live `usd_idr` updates Market/FX P&L cleanly without mutating historical IDR cost basis.
- **Opening Balance Cutoff (`opening_balance_date`):** Transactions strictly earlier than an account's `opening_balance_date` MUST NOT mutate its current balance.
- **Balanced Two-Leg Postings:**
  - `transfer`: Requires `account_id` + `to_account_id` + optional `fee_idr` (booked separately to `fees` expense). Net Worth delta == `-fee_idr`.
  - `cc_payment`: Dynamically routes to the exact tapped CC (`cc_bri` -> default `bri`, `cc_bca` -> default `bca`), allowing custom or full statement payment. NEVER hardcode `bca`.
  - `investment_funding` / `rdn_withdrawal`: Balance-sheet transfer between Bank and RDN/RDL (Net Worth neutral).
  - `installment_bill`: Unpaid cicilan principal locks CC limit & Net Worth immediately; posting monthly bill tags `linked_cicilan_id` + `installment_no`. Undoing a cicilan installment MUST atomically delete the linked `installment_bill` transaction.
  - `reconciliation_adj`: Tagged `is_untraced = 1`; feeds **Tracing Accuracy %** (`100% - |Untraced| / TotalOutflow`).
  - `transaction_splits`: Support multi-source split-tender expenses (e.g., Google Play Balance + ShopeePay).
- **Period Filtering & Live WIB Clock:** Always derive current dates from `Asia/Jakarta` (WIB, UTC+7). Store ISO `YYYY-MM-DD`. Filter monthly cashflow strictly by selected `YYYY-MM`.
- **Indonesian Format & Parser:**
  - Unified `id_ID` locale everywhere (`Rp 185.732.270`, compact `Rp 53,5 Jt` / `Rp 3,00 M`, live typing `IdrThousandsInputFormatter`).
  - RFC-4180 CSV parser handling quoted commas (`"PLANET BAN, Ceger"`) and trailing decimals (`Rp 41.062,00` -> `41062`, `IDR 400,000.00` -> `400000`).
  - `UNIQUE(source_hash)` + BRImo QRIS & Kartu Kredit BRI twin-alert merger via `(last6(ref_no), exact_amount_idr, iso_date)`.

---

## 3. Personalized Indonesian Topology & Visual Identity
- **Accounts:** Krom Bank (primary liquidity hub), Bank BCA (myBCA), Bank BRI (BRImo), Bank Mandiri (Livin'), Bank Jago, ShopeePay, GoPay, Google Play Balance, Cash Wallet, Kartu Kredit BRI (primary daily QRIS CC), Kartu Kredit BCA, Flip Clearing Rail (zero-sum transit), BCA RDN TAPRES (Stockbit), BCA RDL TAPRES (P2P).
- **Investments & Fixed Assets:** Stockbit (IDX), XTB (Global USD), Gotrade/Alpaca (US USD), Bibit/Bareksa (RDPU/SBN/FR), Indodax (Crypto), Modalku (P2P). Vehicles/fixed assets stay strictly separate from Investable FIRE Net Worth (included only in SPT 31 Dec export).
- **Washi & Sumi Aesthetic:** Matte Sumi Dark (`#111214` canvas, `#191B1F` surface, `#F2EFE9` ink, `#6EA887` sage, `#DF7365` vermilion, `#7A9CC6` indigo, `#D9A65B` ochre) + Washi Light (`#F6F3EC`), 2.5% cached procedural micro-felt paper grain, `tabularFigures()`, 3px left-edge semantic strips, docked center `+` bottom nav (zero floating FAB overlaps), Privacy Eye `👁` mask.
- **Canonical Mascot Identity:** Chibi accountant with dark **comma hair / middle part**, round wire-rim glasses, deadpan squinted eyes, small dark **beauty mark strictly on character's anatomical right cheek (viewer's left)**, off-white formal shirt, sage tie, and **only right sleeve rolled up**. Assets live in `assets/mascot/` (floating 3D diagonal WebP hero + 6 sliced LINE WebP stickers + v3 SVG fallbacks).
- **120Hz Motion Rules:** GPU-composited `Transform` & `Opacity` ONLY, 140–240ms `Curves.easeOutCubic`, isolated in `RepaintBoundary`, gated by `MediaQuery.maybeDisableAnimationsOf(context)`.

---

## 4. Antigravity Mobile Execution Protocol
- Detect runtime first: in **Remote Agents** (cloud sandbox), edit, lint, run `flutter test`, and open clean Git branches/PRs; in **Remote Control**, run device/APK builds.
- Present short scannable checklists for one-handed mobile review on Xiaomi 15T.
- Batch clarifying questions into ONE numbered message if critical parameters (such as exact CC statement/due days) are missing.
- Inspect `preview/naives_accountant_prototype_v3.html` as the exact visual, ergonomic, and functional reference before coding UI screens.
