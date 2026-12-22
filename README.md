# FinOS — Local-First Two-Ledger Personal Finance & Wealth App

> Dedicated **Money-Only Flutter App** for **Android (Xiaomi 15T)** and **iOS** with exact integer accounting, relational SQLite, Indonesian Banks/E-Wallets/Credit Cards/Cicilan, Multi-Currency Portfolio & FIRE, BYOK AI Receipt OCR, Indonesian CSV Importer, Biometric App Lock, and AES-256-GCM Encrypted Backups.

## Architecture Highlights
- **Zero-Server & Offline-First:** Normalized 10-table **SQLite** database (`SqliteFinanceRepository`) behind a swappable `FinanceRepository` contract (Firestore sync-ready).
- **Exact Arithmetic:** Whole-Rupiah `IDR` (`scale=1`), `USD` cents (`scale=100`), and `1e-8` fractional asset quantities (`BigInt` intermediate math—zero floating-point drift).
- **Strict Two-Ledger Boundary (Zero Double-Counting):**
  - **Ledger 1 (Cashflow):** Indonesian Banks (BCA, Mandiri, BNI, BRI, Jago, Blu, SeaBank), E-Wallets/QRIS (GoPay, OVO, Dana, ShopeePay), Cash, Credit Cards & Cicilan/PayLater, Budgets.
  - **True CC & Cicilan Split:** Creating a Rp 12M 12× cicilan reduces available CC limit and Net Worth immediately by Rp 12M while posting Rp 1M/mo to your Monthly Budget each billing cycle.
  - **Ledger 2 (Portfolio):** IDX Stocks, Reksadana & SBN, Gold, US Stocks/ETFs, Crypto, Property & Long-Term Loans with Weighted Average Cost P&L and FIRE projection.
- **Security & Ownership:** Biometric Lock (`local_auth`), Keystore/Keychain BYOK OCR API keys (`flutter_secure_storage`), and AES-256-GCM + PBKDF2-SHA256 password-encrypted backups.

## Run & Verify

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

See [docs/ios-deployment.md](docs/ios-deployment.md) for Xcode / TestFlight iOS deployment.
