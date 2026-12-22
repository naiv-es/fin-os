# Google Play Publishing Checklist — Naives Accountant v3.0.0

## 1. Automated Technical & Engineering Checks
- [x] **App Bundle (`.aab`):** Builds cleanly via `flutter build appbundle --release` with R8 code shrinking (`isMinifyEnabled = true`) and resource shrinking (`isShrinkResources = true`).
- [x] **Target API Level:** `targetSdk = 36` (Android 16), `compileSdk = 37`, `minSdk = 24` (exceeds Google Play 2026 requirement of API 35+).
- [x] **64-bit & 16 KB ELF Page Alignment:** Verified across native `.so` binaries inside the release bundle.
- [x] **Security & Backup Hardening:** `android:allowBackup="false"` and `android:fullBackupContent="false"` prevent unencrypted cloud backups of SQLite books; secrets stay in Android Keystore.
- [x] **Optional Hardware Features:** Camera and Fingerprint marked `android:required="false"` so Play Store does not exclude tablets or devices without biometrics.
- [x] **Adaptive Launcher Icon:** Configured in `mipmap-anydpi-v26/ic_launcher.xml` with 66% safe-zone bust on `#14161A` Sumi grid.
- [x] **Static Analysis & Automated Tests:** `flutter analyze` = 0 errors/warnings; `flutter test` = 100% passing (accounting invariance, v1->v3 migration, CSV/dedupe, 390x844 & 412x915 layout audits in Sumi Dark & Washi Light).

## 2. Owner-Side Actions Required Before Play Console Upload
1. **Generate Upload Keystore (Run once on your PC, keep `.jks` + passwords offline in a password manager):**
   ```powershell
   keytool -genkey -v -keystore C:\Antigravity\naives-upload-keystore.jks `
     -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. **Create `android/key.properties` (already `.gitignore`d — never commit!):**
   ```properties
   storePassword=<YOUR_STORE_PASSWORD>
   keyPassword=<YOUR_KEY_PASSWORD>
   keyAlias=upload
   storeFile=C:/Antigravity/naives-upload-keystore.jks
   ```
3. **Build Signed Production App Bundle:**
   ```powershell
   cd C:\Antigravity\fin-os
   flutter build appbundle --release
   ```
   Upload `build\app\outputs\bundle\release\app-release.aab` to Google Play Console (Internal Testing -> Closed Testing -> Production).
4. **Confirm Package ID (`applicationId`):** Currently `com.finos.fin_os` (valid unique reverse-DNS ID; cannot be changed after first Play Console upload).
5. **Host Privacy Policy URL:** Publish `docs/PRIVACY_POLICY.md` (e.g., via GitHub Pages or public gist) and paste its HTTPS URL in Play Console -> **App content → Privacy policy**.
6. **Play Console Declarations:**
   - **Data Safety:** Select *"No, this app does not collect or share user data"* (all books stay on-device; optional BYOK OCR & optional E2E sync are user-initiated to user-chosen endpoints).
   - **Financial Features Declaration:** Personal finance / budgeting tracker (does not offer loans, brokerage custody, or payment processing).
   - **Sensitive Permissions / Notification Listener:** Note that `NaivesBankNotificationListener` is strictly **OFF by default**, opt-in only, whitelisted to Indonesian bank/e-wallet packages, and processes alerts 100% on-device into an Approval Inbox. *(If you want fastest 1st-pass Play Store approval without a Notification Listener review video, you can temporarily remove the `<service>` block from `AndroidManifest.xml` for the Play Store flavor and keep it in your personal APK build.)*
   - **Store Graphics:** 512×512 hi-res PNG icon, 1024×500 feature graphic, and at least 2 phone screenshots (real Flutter v3.0.0 screenshots already captured in your visual preview report!).
