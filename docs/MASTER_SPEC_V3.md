# Naives Accountant — Ultimate Master Specification (v3.0)

**App Name:** `naives accountant`
**Slogan:** *"We are all naive about money, so we trace it."*
**Target Hardware:** Xiaomi 15T (Android 16 / HyperOS 3.1, 6.83" 120Hz AMOLED, 2772x1280, 19.5:9)
**Architecture Decision:** Standalone Local-First Flutter APK (SQLite v3, zero paid subscriptions, zero external server required for daily use; household-ready via `owner_scope` column for optional encrypted sync in M4).
**Visual & Functional Reference:** `preview/naives_accountant_prototype_v3.html`

---

## 1. Zero-Breakage Architecture & File Layout

```text
naives-accountant/
├── GEMINI.md
├── .agents/
│   ├── environment.json
│   └── skills/
│       ├── execute-naives-milestone/SKILL.md
│       └── verify-naives-release/SKILL.md
├── docs/
│   ├── MASTER_SPEC_V3.md
│   ├── SQLITE_SCHEMA_V3.sql
│   └── ANTIGRAVITY_PROMPTS.md
├── preview/
│   └── naives_accountant_prototype_v3.html
├── assets/
│   └── mascot/
│       ├── naives_3d_floating.webp
│       ├── mascot_app_icon.svg
│       ├── mascot_*.svg (6 v3 SVG fallbacks)
│       └── stickers/*.webp (6 cleanly sliced transparent LINE stickers)
├── scripts/
│   └── slice_line_stickers.py
└── lib/
    ├── domain/          # Pure Dart math, ledger engine, formatters, parsers, scorecard (0 Flutter imports)
    ├── data/            # SQLite v3 repositories, transactional migrations, AES-256-GCM encrypted backup
    └── presentation/    # Washi/Sumi theme, 120Hz motion, Quick Record, charts, Reconcile, Close Wizard, NaivesMascot
```

---

## 2. Milestone 1 — Bulletproof Accounting Core, Full CRUD & Indonesian Parsers

### 2.1 Eliminated Defects & Hard Accounting Invariants
1. **Pure Integer Monetary Math:** All IDR values stored as exact `int`. USD holdings store `avg_cost_native`, `current_price_native`, and frozen `trade_fx_rate` (`int`).
   - `Market P&L (IDR) = round(qty * (price - avg) * liveUsdIdr)`
   - `FX P&L (IDR) = round(qty * avg * (liveUsdIdr - tradeFxRate))`
   - Editing the live USD/IDR rate NEVER mutates historical IDR cost basis.
2. **Anchored Opening Balances (`opening_balance_date`):** Every account records an explicit `asOfDate`. Transactions with `tx_date < opening_balance_date` remain in historical reports without double-counting into current live balances.
3. **Atomic Cicilan Post & Undo:**
   - Unpaid principal locks Credit Card limit & reduces Net Worth immediately.
   - Posting monthly bill inserts an `installment_bill` row stamped with `linked_cicilan_id` + `installment_no` and increments `paid_months` in ONE SQLite transaction.
   - Undoing an installment atomically deletes the linked `installment_bill` row and decrements `paid_months`—zero orphaned debt.
4. **Exact Credit Card Bill Routing & Credit-Balance Safety:**
   - Tapping `Pay Bill` on any card opens Quick Record pre-bound to that exact card's `id`, its `default_funding_account_id` (`bri` for KK BRI, `bca` for KK BCA), and its exact `stmtDebt`.
   - Never clamp `stmtDebt` with `Math.max(0, ...)` so refunds/cashback/overpayments render cleanly as credit balances.
5. **Balanced Transfers, Fees & Split-Tender:**
   - Transfers require `account_id` + `to_account_id` + optional `fee_idr` (automatically booked to `fees` expense). Net Worth delta == `-fee_idr`.
   - `investment_funding` / `rdn_withdrawal` move cash between Banks and BCA RDN/RDL (Net Worth neutral).
   - `transaction_splits` supports split-tender expenses across multiple funding sources (e.g., Google Play Balance + ShopeePay) where `SUM(splits) == amount_idr`.
6. **Live WIB Clock & Strict Period Filtering:**
   - All default dates, snapshots, and due-date calculations use live `Asia/Jakarta` (WIB, UTC+7) time.
   - Overview Cashflow filters strictly by selected `YYYY-MM` with `< Mon YYYY >` navigation.

### 2.2 Strict Indonesian Formatting, RFC-4180 CSV & Deduplication
- **Unified `id_ID` Locale:** Full `Rp 185.732.270`, compact `Rp 53,5 Jt` / `Rp 3,00 M`, live typing `IdrThousandsInputFormatter` on every numeric input field.
- **RFC-4180 CSV Parser:** Correctly parses quoted fields containing commas (`"PLANET BAN, Ceger"`).
- **Decimal-Safe Rp Parser:** Strips trailing 2-digit decimals (`,00` / `.00`) before parsing integer IDR:
  - `Rp 41.062,00` -> `41062`
  - `IDR 400,000.00` -> `400000`
  - `-Rp 54.500` -> `-54500`
- **Deterministic Deduplication:**
  - DB-level `UNIQUE(source_hash)` over `(isoDate, amountIdr, normalizedMerchant, accountId, refNo)`.
  - Twin-Alert Merger: merges `BRImo QRIS` + `Notification BRI` alerts matching `(last6(refNo), amountIdr, isoDate)` into ONE `Kartu Kredit BRI` transaction retaining the clean BRImo merchant title.

### 2.3 Personalized Indonesian Account & Category Seed
- **Liquidity Hub:** `Krom Tabungan Utama`
- **Operating Banks:** `BCA Tahapan (myBCA)`, `BRI BritAma (BRImo)`, `Mandiri Livin'`, `Bank Jago Pocket`
- **E-Wallets & Cash:** `ShopeePay`, `GoPay`, `Google Play Balance`, `Cash Wallet`
- **Credit Cards:** `Kartu Kredit BRI (QRIS)` (primary daily QRIS CC), `Kartu Kredit BCA` (monthly PDF e-Statement)
- **Zero-Sum Transit:** `Flip Clearing Rail` (flags alert if balance != Rp 0 for >24h)
- **Custody & Brokers:** `BCA RDN TAPRES` (Stockbit), `BCA RDL TAPRES` (P2P), `Stockbit` (IDX), `XTB` (Global USD), `Gotrade/Alpaca` (US USD), `Bibit/Bareksa` (RDPU/SBN/FR), `Indodax` (Crypto), `Modalku` (P2P).
- **Fixed Assets (Separate from Investable FIRE Net Worth):** Vehicles / Property table for SPT Tahunan reporting only.
- **Categories & Regex Matcher:**
  - `☕ Coffee & Cafes` (`fore|kenangan|tuku|koat|tubing|espresso|coffee|kopi`)
  - `🍜 Daily Meals` (`warung|pecel|rujak|smiljan|mcdonald|sate|nasi|bebek|ayam`)
  - `🛒 Minimarket` (`indomaret|alfamart|toko fan|superindo`)
  - `⛽ Fuel & Vehicles` (`spbu|pertamina|planet ban|buhaki|honda|signal|parkir|tol`)
  - `📡 Utilities & Telco` (`indihome|telkomsel|myim3|pln`)
  - `🤖 AI & Digital` (`google ai|google one|gemini|openrouter|supabase|google play`)
  - `🏠 Household & Family` (`marshella|resmihartin|ibu|keluarga`, default `owner_scope = 'family_support'`, `is_core_living = 0`)
  - `✂️ Lifestyle & Campus` (`barbershop|koperasi|stan|tokopedia|blibli|shopee`)
  - `💸 Bank Fees & Tax` (`biaya admin|transfer fee|pajak`)
  - `🔍 Untraced Drift` (`reconciliation_adj`)
  - `💰 Salary & Yield` (`gaji|payroll|dividen|payout|bonus|tunjangan`)

### 2.4 Complete CRUD Across All 5 Entities
Full Create, Read, Update, and Delete with **5-second Undo Snackbar** on:
1. Transactions (plus live Ledger Search, Account Filter, Type Filter, and Untraced Filter)
2. Accounts & Credit Cards (blocks hard-delete if linked txs exist; offers Archive)
3. Cicilan Plans (create, edit, post bill, atomic undo, early payoff)
4. Portfolio Holdings & Activities (`BUY`, `SELL`, `DIVIDEND`, `FEE`, `TAX`)
5. Categories, Monthly Budgets & Recurring Rules

---

## 3. Milestone 2 — Japanese Washi/Sumi UI, LINE Mascots & 120Hz Motion

### 3.1 Tactile Washi & Sumi Design System
- **Procedural Micro-Felt Grain:** Lightweight `128x128` tileable monochrome noise cached once as `ui.Image` at boot, composited over scaffold at 2.5%–3.5% opacity.
- **Sumi Dark (Default AMOLED):** Canvas `#111214`, Surface `#191B1F`, Elevated `#21242A`, Border `#282C34`, Ink `#F2EFE9`, Secondary `#9A9FA9`, Sage `#6EA887`, Vermilion `#DF7365`, Indigo `#7A9CC6`, Ochre `#D9A65B`.
- **Washi Light (Stationery Paper):** Canvas `#F6F3EC`, Surface `#FFFEFA`, Elevated `#F1ECE1`, Border `#E5DFD2`, Ink `#1E2022`.
- **Layout Rigidity & Intuitiveness:**
  - 5-slot ergonomic bottom bar with **Docked Center `+` Capture Button** (`Overview | Cash | [+] | Portfolio | Tools`)—zero floating FAB obstructions.
  - 3px left-edge semantic strips on cards (Sage = Liquid, Vermilion = CC/Debt, Indigo = Custody/Portfolio, Neutral = Clearing).
  - Trailing chevrons (`Icons.chevron_right_rounded`) on every editable row; `Expanded` + `maxLines: 1` + `TextOverflow.ellipsis` on all titles; `FontFeature.tabularFigures()` on all numbers.
  - **Privacy Eye (`👁`)** in header masks all `Rp` totals (`Rp •••••••`) in public spaces.
  - **4-Pill Quick Action Strip** below Net Worth hero (`📷 OCR`, `⇄ Move`, `💳 Pay CC`, `📋 Close`).
  - **Valid Vision OCR Models:** Default `gemini-2.5-flash` (fast option `gemini-2.5-flash-lite` + custom override).

### 3.2 Upgraded Quick Record Bottom Sheet (< 3 Seconds)
- Built-in calculator numpad (`7-9 ⌫`, `4-6 +`, `1-3 -`, `000 0 C ✓`) with dedicated **`000`** Rupiah key + `HapticFeedback.selectionClick()`.
- 1-tap horizontal Account chips, Category emoticon chips, optional `+ Split Tender` leg, optional `Bank Fee` field, Scope toggle (`personal | household | family_support`), and 1-tap `📷 OCR` button.

### 3.3 Lightweight Native Charts (`fl_chart` / `CustomPainter`)
1. **Net Worth Trend Sparkline** (Overview, touch-scrub tooltip).
2. **Safe-to-Spend Daily Pace Bar** (`% Month Elapsed` marker vs `% Core Budget Spent`).
3. **6-Month Grouped Cashflow Bars** (Income, Spending, Invested).
4. **Interactive Category Spending Donut** (tap slice to highlight).
5. **Portfolio Allocation Ring + IDR vs USD Currency Bar + Market vs FX P&L cards**.

### 3.4 Naives Accountant Mascot Suite & 120Hz Motion
- **Splash Hero:** `assets/mascot/naives_3d_floating.webp` (512x512 transparent WebP, diagonal zero-gravity pose with swirling banknotes & coins, gentle `±6dp` sine float).
- **6 Sliced LINE WebP Stickers (`assets/mascot/stickers/*.webp`) + v3 SVG Fallbacks:** `overview_calm`, `cash_alert`, `portfolio_grow`, `import_detective`, `vault_zen`, `quick_log`.
- **Android Adaptive Icon:** `assets/mascot/mascot_app_icon.svg` centered in 66% safe zone on `#14161A` Sumi ledger grid (HyperOS 3.1 squircle-safe).
- **120Hz Motion Spec (`lib/presentation/motion/naives_motion.dart`):** Strictly GPU-composited `Transform` & `Opacity`, `140ms–240ms` `Curves.easeOutCubic`, isolated in `RepaintBoundary`, gated by `MediaQuery.maybeDisableAnimationsOf(context)`.

---

## 4. Milestone 3 — Reconciliation, Notifications, Monthly Close & SPT Export

### 4.1 Automatic Missing-Data Reconciliation ("Trace Gap Detector")
Accessible via `Reconcile` on every Bank, E-Wallet, Cash, RDN, and Credit Card:
1. User enters actual balance from bank app -> computes `Drift = Actual - Book`.
2. Before plugging, scans and lists concrete missing-data clues:
   - Unposted recurring bills due for this account.
   - Unposted cicilan bills due on this card.
   - Hanging `Flip Clearing != Rp 0` balance.
   - Pending items in `pending_captures` inbox matching account/amount.
   - Exact BI-FAST (`Rp 2.500`) or online transfer (`Rp 6.500`) fee drift.
3. If zero drift -> stamps `last_reconciled_at`. If small variance remains -> 1-tap `Post Audited Drift Plug` (`is_untraced = 1`) updating **Tracing Accuracy %**.

### 4.2 Android 16 / HyperOS 3.1 Local Notification Engine
Packages: `flutter_local_notifications` + `timezone` + `flutter_timezone` (`Asia/Jakarta`, `RECEIVE_BOOT_COMPLETED`, default `AndroidScheduleMode.inexactAllowWhileIdle` for Android 16 safety):
1. **Credit Card Due Guard:** H-5, H-2, H-0 at 09:00 WIB for KK BRI & KK BCA (auto-silenced if paid in full for cycle). Deep-links straight to `Pay CC` for that card.
2. **Weekly Trace Ritual:** Every Sunday at 19:30 WIB -> opens Weekly Audit Sheet (untraced days, Flip clearing check, top 3 categories vs pace).
3. **Monthly Closing Bell:** 1st of every month at 08:30 WIB (1 follow-up on 3rd if still open) -> opens 5-Step Monthly Closing Wizard.
4. **Pace & Flip Anomaly Guard:** Fires locally on save if a category crosses 85% cap before day 20 or Flip Clearing stays non-zero >24h.
- **HyperOS 3.1 Health Check Card (Vault):** Detects Xiaomi battery restrictions and provides 1-tap deep-link to set **Battery Saver = No restrictions** and **Autostart = ON**.

### 4.3 Guided 5-Step Monthly Closing Wizard & Evaluation Scorecard
1. Clear `Flip Clearing == Rp 0` & empty `pending_captures` inbox.
2. Batch-post due recurring bills & cicilan.
3. Reconcile core accounts (Krom, BCA, BRI, Mandiri, KK BRI, KK BCA).
4. Confirm closing `USD/IDR` FX rate & update portfolio valuations.
5. Save immutable `monthly_closings` row, soft-lock prior-month edits, and compute Scorecard:
   - **Savings Rate** (with Personal vs Family Support toggle)
   - **Tracing Accuracy %** (`100% - |Untraced| / TotalOutflow`)
   - **Emergency Runway** (`Net Liquid / 3-Month Avg Core Burn`)
   - **MoM Category Drift Callouts** (`> +20%` vs 3-month rolling average)
   - **Mascot Grade (`A | B | C | D`)**
- **SPT Tahunan 31 Dec Export:** One-tap CSV/Markdown grouping **Daftar Harta** (Cash/Banks/RDN, Investments, Fixed Assets) and **Daftar Kewajiban** (CC + Cicilan + Loans).

---

## 5. Milestone 4 — Opt-In Auto-Capture & Dual-User Sync (Post-Stability)
- **Opt-In Android `NotificationListenerService`:** On-device only, whitelisted strictly to BRImo, myBCA, Livin', Krom, GoPay, ShopeePay packages. Routes hits to `pending_captures` with twin BRImo/KK-BRI dedupe (`(last6(ref), amt, date)`). Never auto-posts without 1-tap user approval. Includes 10-second Android 16 "Allow restricted settings" onboarding guide in Vault.
- **Optional Household Sync:** Leverages existing `owner_scope` column (`personal | household | family_support`) with E2E encrypted Supabase sync adapter behind a feature flag.

---

## 6. Verification Checklist (6 Hard Gates Required Per Release)
Run `/verify-naives-release` before every merge and APK release:
1. Accounting Identity & 50-op randomized invariance test (`flutter test test/domain/`).
2. SQLite `v1 -> v3` migration survival test with 0 rows lost (`flutter test test/data/`).
3. RFC-4180 CSV + Rp decimal + twin BRImo/KK-BRI dedupe torture test.
4. `flutter analyze` (0 errors, 0 warnings) + `flutter test` (100% pass).
5. `390x844` & `412x915` responsive layout check in Sumi Dark & Washi Light at `textScaleFactor = 1.15`, mascot assets `< 250 KB`.
6. `flutter build apk --release --split-per-abi` (`arm64-v8a` `< 28 MB`) + Xiaomi 15T hardware smoke test (biometric unlock, notification after reboot, Privacy Eye, `000` numpad).
