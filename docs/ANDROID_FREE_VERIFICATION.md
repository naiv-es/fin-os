# Free (\$0) Android APK Verification & Clean Install Guide (Indonesia)

This guide stops Google Play Protect and Android Developer Verification (active in Indonesia since September 30, 2026) from repeatedly blocking **Naives Accountant** APKs — with **\$0 cost**.

## What Changed in the Repo
1. **Fresh package ID (`id.vian.naivesaccountant`):**
   - `android/app/build.gradle.kts` sets `applicationId = "id.vian.naivesaccountant"` (overridable via `-PappId=...`) while keeping `namespace = "com.finos.fin_os"` so Kotlin classes and ProGuard rules keep working unchanged.
   - Required because Google's **\$0 Limited Distribution** account only accepts package names never previously sideloaded on Android (`com.finos.fin_os` was already sideloaded).
2. **Optional clean APK strip (`ENABLE_AUTO_CAPTURE=false`):**
   - `NaivesBankNotificationListener` lives in `android/app/src/main/AndroidManifest.xml` by default (strictly off at runtime until the user enables it in **Tools → Vault** + grants Android Notification Access) so `naives accountant` appears in Android's Notification Access list out of the box.
   - To produce a Play Protect-minimal clean APK without `BIND_NOTIFICATION_LISTENER_SERVICE`, build with `ENABLE_AUTO_CAPTURE=false flutter build apk --release` (or `-PenableAutoCapture=false`, or set `enable_auto_capture=false` in GitHub Actions), which applies `android/app/src/noautocapture/AndroidManifest.xml` (`tools:node="remove"`).
3. **Signing certificate fingerprint in CI summary:**
   - `release_dual_platform.yml` prints whether the APK is **Release-signed** or **Debug-signed** plus its exact **SHA-256 certificate fingerprint** for Google Developer Console registration.

---

## Step 1 — Create ONE Permanent Release Keystore (\$0, 2 Minutes)
> **Security warning:** `naiv-es/fin-os` is a **public** repository. **Never** commit `naives-release.jks` and **never** generate/upload it as a GitHub Actions artifact (anyone could download it). Create it privately on your own device and add the Base64 string only to **GitHub Secrets**.

### Option A: Phone-Only (Xiaomi 15T, No PC Needed)
1. Install **Termux** (from F-Droid — free, offline, stays private on your phone).
2. Run setup in Termux (tap **Allow** when Android asks for storage access):
   ```bash
   pkg update -y && pkg install -y openjdk-21
   termux-setup-storage
   ```
3. Generate the keystore & Base64 file (pick a strong password and save it):
   ```bash
   keytool -genkeypair -v \
     -keystore ~/storage/downloads/naives-release.jks \
     -alias naives-upload \
     -keyalg RSA -keysize 2048 \
     -validity 10000
   base64 -w 0 ~/storage/downloads/naives-release.jks > ~/storage/downloads/naives-base64.txt
   echo "DONE — file saved to Downloads/naives-base64.txt"
   ```
   *(Enter a strong password when prompted — use that same password for both `ANDROID_KEYSTORE_PASSWORD` and `ANDROID_KEY_PASSWORD`.)*
4. Open **File Manager → Download → `naives-base64.txt`**, tap **Select all → Copy**.
5. In Chrome on your phone, open **GitHub → `naiv-es/fin-os` → Settings → Secrets and variables → Actions** and add the 4 secrets below.
6. **Back up** `naives-release.jks` to a private Google Drive / password manager vault, then **delete `naives-base64.txt`** from Downloads.

### Option B: On a PC / Laptop (Alternative)
Run once on your laptop/PC (never commit this file to Git):

```bash
keytool -genkeypair -v \
  -keystore naives-release.jks \
  -alias naives-upload \
  -keyalg RSA -keysize 2048 \
  -validity 10000
```

Encode it to Base64:
- **Linux / macOS:** `base64 -w 0 naives-release.jks` (macOS: `base64 -i naives-release.jks | tr -d '\n'`)
- **Windows (PowerShell):** `[Convert]::ToBase64String([IO.File]::ReadAllBytes("naives-release.jks"))`

Save `naives-release.jks` and both passwords safely in your password manager (losing it prevents in-place updates).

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
- **Phone-only (no PC):** Enable **Wireless Debugging** + **Shizuku** (or Termux `android-tools` `adb pair` / `adb install -r`) — unrestricted by Android Developer Verification and preserves data on updates.
- **Via PC (`adb`):** unrestricted by Android Developer Verification and preserves app data on updates:
  ```bash
  adb install -r naives-accountant-v*-arm64-v8a.apk
  ```
- **Web PWA on Android:** zero APK warnings and instant updates on deploy.
