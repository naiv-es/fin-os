# Free (\$0) Android APK Verification & Clean Install Guide (Indonesia)

This guide stops Google Play Protect and Android Developer Verification (active in Indonesia since September 30, 2026) from repeatedly blocking **Naives Accountant** APKs — with **\$0 cost**.

## What Changed in the Repo
1. **Fresh package ID (`id.vian.naivesaccountant`):**
   - `android/app/build.gradle.kts` sets `applicationId = "id.vian.naivesaccountant"` (overridable via `-PappId=...`) while keeping `namespace = "com.finos.fin_os"` so Kotlin classes and ProGuard rules keep working unchanged.
   - Required because Google's **\$0 Limited Distribution** account only accepts package names never previously sideloaded on Android (`com.finos.fin_os` was already sideloaded).
2. **Clean default APK (no `BIND_NOTIFICATION_LISTENER_SERVICE`):**
   - `NaivesBankNotificationListener` moved from `android/app/src/main/AndroidManifest.xml` to the opt-in overlay `android/app/src/autocapture/AndroidManifest.xml`.
   - Default builds omit `BIND_NOTIFICATION_LISTENER_SERVICE` completely, avoiding Play Protect's sideloaded fraud blocks.
   - Opt back in only when needed: run `ENABLE_AUTO_CAPTURE=true flutter build apk --release` (or pass `-PenableAutoCapture=true` directly to Gradle, or toggle `enable_auto_capture` in GitHub Actions).
3. **Signing certificate fingerprint in CI summary:**
   - `release_dual_platform.yml` prints whether the APK is **Release-signed** or **Debug-signed** plus its exact **SHA-256 certificate fingerprint** for Google Developer Console registration.

---

## Step 1 — Create ONE Permanent Release Keystore (\$0, 2 Minutes)
Run once on your laptop/PC (never commit this file to Git):

```bash
keytool -genkeypair -v \
  -keystore naives-release.jks \
  -alias naives-upload \
  -keyalg RSA -keysize 2048 \
  -validity 10000
```

Save `naives-release.jks` and both passwords safely in your password manager (losing it prevents in-place updates).

Encode it to Base64:
- **Linux / macOS:** `base64 -w 0 naives-release.jks` (macOS: `base64 -i naives-release.jks | tr -d '\n'`)
- **Windows (PowerShell):** `[Convert]::ToBase64String([IO.File]::ReadAllBytes("naives-release.jks"))`

Add these **4 GitHub Secrets** (`Repo → Settings → Secrets and variables → Actions`):

| Secret Name | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Base64 output from above |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | `naives-upload` |
| `ANDROID_KEY_PASSWORD` | Key password |

---

## Step 2 — Register Free (\$0) Limited Distribution With Google
1. Use a Google Account with **2-Step Verification** enabled and a Google payments profile (legal name + address).
2. Open the **Android Developer Console** ([guide](https://developer.android.com/developer-verification/guides/limited-distribution)), pick **Personal → Limited Distribution (\$0, no government ID, up to 20 authorized devices)**.
3. Build a release APK via GitHub Actions (**Actions → Dual-Platform Release → Run workflow**, optionally set `require_release_signing: true`).
4. Register package name `id.vian.naivesaccountant` and upload the **SHA-256 signing certificate fingerprint** printed in the GitHub Actions Step Summary.
5. Authorize your Xiaomi 15T (and any backup Android phone) using the console's QR code / link handshake.

After that one-time setup, every future release signed with the same keystore installs & updates normally with zero random debug-key mismatches.

---

## Step 3 — Safe Migration From `com.finos.fin_os`
Because `id.vian.naivesaccountant` is a new package ID, Android installs it **side-by-side** with the old app (it will **not** delete your old local data):
1. Make sure Supabase is upgraded (`docs/SUPABASE_HOUSEHOLD_V4.sql`) and synced from your old app (`Outbox: 0 pending`).
2. Install the new `id.vian.naivesaccountant` APK, sign in, and confirm all balances match.
3. Uninstall the old `com.finos.fin_os` app once verified.

---

## Instant \$0 Fallback (Before Registration Completes)
- **Via PC (`adb`):** unrestricted by Android Developer Verification and preserves app data on updates:
  ```bash
  adb install -r naives-accountant-v*-arm64-v8a.apk
  ```
- **Web PWA on Android:** zero APK warnings and instant updates on deploy.
