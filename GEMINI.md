---
description: Consolidated FinOS architecture constitution — exact-math Two-Ledger SQLite engine, Indonesian Cashflow + Global Portfolio specs, Xiaomi 15T ergonomics, iOS readiness, and Antigravity Mobile rules.
---

# FinOS Constitution (Antigravity Mobile Edition)

## 1. Core Architecture: Two-Ledger Local-First Finance Engine
FinOS is a zero-server, offline-first Flutter application (`android`, `ios`, `web`) with a strict internal two-ledger separation and zero double-counting:

1. **Ledger 1 — Operational Cashflow (`cash_accounts`, `cash_transactions`, `installment_plans`, `category_budgets`):**
   - Owns Indonesian Banks (BCA, Mandiri, BNI, BRI, Jago, Blu, SeaBank), E-Wallets/QRIS (GoPay, OVO, Dana, ShopeePay), Cash, Credit Cards, Cicilan/PayLater, Recurring Bills, and Monthly Budgets.
   - **Credit Card & Cicilan Rule (Non-Negotiable):** A Rp 12,000,000 12x cicilan IMMEDIATELY increases CC/Cicilan liability (reducing available limit and Net Worth by Rp 12,000,000), while only Rp 1,000,000/month counts against Monthly Cashflow Budget as each installment posts.
   - **Investment Funding Boundary:** Transfers from a bank account into a brokerage use `TransactionType.investmentFunding` (never counted as spending).

2. **Ledger 2 — Capital & Wealth Portfolio (`investment_assets`, `investment_activities`, `long_term_liabilities`, `net_worth_snapshots`):**
   - Owns IDX Stocks (`.JK`), Reksadana & SBN, Gold, US Stocks/ETFs, Crypto, Real Estate, and Long-Term Loans (KPR, KKB).
   - **Multi-Currency:** Base `IDR`, secondary `USD` with cached `USD/IDR` rate.
   - **Cost Basis:** Weighted Average Cost calculated from exact lot activities (`BUY`, `SELL`, `DIVIDEND`, `FEE`, `TAX`), preserving raw lot history for future FIFO toggle.
   - **Net-Worth Bridge (Zero Double-Counting):**
     `Net Worth = (Liquid Cash - CC & Cicilan Liabilities) + Investment Portfolio + Property - Long-Term Loans`.

3. **Exact Arithmetic (Zero Floating-Point Drift):**
   - Store all money values in SQLite as exact integer minor units (`int` scaled: IDR whole Rupiah `scale=1`, USD cents `scale=100`, quantities in `1e-8` units) and compute via `BigInt` / `MoneyAmount` helpers. Never accumulate ledger balances with IEEE-754 `double`.

4. **Swappable Repository Boundary:**
   - All UI and store logic talks to `FinanceRepository` (`SqliteFinanceRepository` now → drop-in `FirestoreFinanceRepository` later).

## 2. Security, OCR, CSV & Prices
- **Biometric Lock:** `local_auth` (`FlutterFragmentActivity` on Android, `NSFaceIDUsageDescription` on iOS).
- **BYOK AI Receipt OCR:** Store user API keys strictly in `flutter_secure_storage` (Keystore/Keychain). Never hardcode keys or commit `.env` secrets.
- **CSV Importer:** Never fabricate bank CSV headers; provide Indonesian number/date normalization (`Rp`, `1.250.000`, comma decimals, debit/credit inversion) + interactive column mapper + savable presets.
- **Encrypted Backups:** AES-256-GCM + PBKDF2-HMAC-SHA256 password-protected JSON export/restore + CSV export.

## 3. Xiaomi 15T & iOS Ergonomics
- 6.83" AMOLED (`2772x1280`, 120Hz): true OLED dark surface (`#0B0F14`–`#121821`), `FontFeature.tabularFigures()`, bottom-35% thumb-zone `<5s` Quick Capture, `>= 48dp` tap targets, `SafeArea`.
- Verification command: `flutter analyze && flutter test`
