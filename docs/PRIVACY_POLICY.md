# Privacy Policy — Naives Accountant

**Effective Date:** December 22, 2026  
**Developer:** Naives Accountant (Personal Finance & Wealth App)

## 1. Local-First Principle (Zero Developer Data Collection)
Naives Accountant is a **local-first, offline-capable** personal finance application. All accounts, transactions, installments (cicilan), portfolio holdings, reconciliation logs, and monthly closings are stored strictly on your device in a local SQLite database. We do **not** operate tracking servers, display third-party ads, or collect analytics/telemetry.

## 2. Optional User-Controlled Integrations
- **BYOK AI Receipt Scanner (Optional):** Only if you manually enter your own API key (Google Gemini or OpenAI-compatible provider) and tap **Scan Receipt**, the selected receipt image is transmitted directly from your device to your chosen AI provider. Your API key is stored exclusively inside Android Keystore / iOS Keychain (`flutter_secure_storage`).
- **Opt-In Bank Notification Auto-Capture (Optional, OFF by default):** Only if you explicitly enable Auto-Capture and grant Android Notification Listener permission, the app inspects notifications solely from whitelisted Indonesian banking/e-wallet packages on-device to draft entries in the local **Approval Inbox**. Notification text is never sent to any external server and never auto-posts without your tap.
- **Encrypted Backup & Optional Household Sync (Optional):** Encrypted backups (`.naives.enc`) and optional household sync payloads are encrypted client-side on your device using **AES-256-GCM + PBKDF2-HMAC-SHA256** with your passphrase before leaving the device.

## 3. Security & Data Deletion
- Unencrypted Android Auto Backup is disabled (`android:allowBackup="false"`).
- Optional Biometric App Lock uses your device's native BiometricPrompt / Face ID.
- You can erase all local data at any time via **Tools → Vault → Start Fresh Books** or by uninstalling the app.

## 4. Contact
For privacy questions or Play Store compliance inquiries, contact the developer via the repository support channel.
