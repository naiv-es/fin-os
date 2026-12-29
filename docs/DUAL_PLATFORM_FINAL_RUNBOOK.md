# Dual-Platform Final Release Runbook (`v5.9.0`)

Ship the **exact same `APP_VERSION` (`5.9.0+590`)** to both **Xiaomi 15T (Android `arm64-v8a` APK)** and **iPhone 16 (Flutter Web PWA on Cloudflare Workers Static Assets)** synced to one Supabase PostgreSQL household DB.

---

## 1. One-Time Supabase SQL Upgrade (`schema_version: 56` — Portfolio Asset Classes + Strict RLS)
1. Open **Supabase Dashboard → SQL Editor → New query**.
2. If you already applied `v5.7.0` (`schema_version: 55`), paste and run [`docs/SUPABASE_V5_8_PORTFOLIO.sql`](SUPABASE_V5_8_PORTFOLIO.sql) (or run full idempotent [`docs/SUPABASE_V5_UPGRADE.sql`](SUPABASE_V5_UPGRADE.sql)). Zero `DROP TABLE`, safe on live data.
3. Verify the RPC returns `schema_version: 56`:
   ```sql
   select public.health_ping();
   ```
   Expected JSON:
   ```json
   { "ok": true, "schema_version": 56, "server_now_ms": ..., "ts": "..." }
   ```
   *(Widens `portfolio_holdings.asset_class` CHECK constraint to include `Deposito`, `Reksadana`, and `SBN / Obligasi` while keeping legacy `Reksadana & SBN` and strict partner write-isolation RLS intact.)*

---

## 2. GitHub Repository Secrets & Variables Checklist
Configure under **GitHub Repo → Settings → Secrets and variables → Actions**:

### Required Secrets
- `SUPABASE_URL` — Project URL (`https://<project>.supabase.co`)
- `SUPABASE_ANON_KEY` — Project public `anon` key
- `CLOUDFLARE_API_TOKEN` — Token with **Workers Scripts: Edit** permission
- `CLOUDFLARE_ACCOUNT_ID` — Cloudflare Account ID
- `CLOUDFLARE_PAGES_PROJECT` — Worker name matching `wrangler.jsonc` (`naives-accountant`)

### Optional Secrets (Strongly Recommended for Xiaomi 15T Updates)
- `ANDROID_KEYSTORE_BASE64` — Base64-encoded release upload keystore (`upload-keystore.jks`)
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

*(Without these 4 keystore secrets, the workflow builds a clean debug-signed APK; see `docs/ANDROID_FREE_VERIFICATION.md` for permanent Google Play Protect-free signing.)*

### Optional Repository Variable
- `PWA_PUBLIC_URL` — Custom domain or `https://naives-accountant.<subdomain>.workers.dev` used if Wrangler omits `deployment-url` during post-deploy smoke verification.

---

## 3. Trigger the Final Dual-Platform Release

### Option A — Git Tag (Recommended)
```bash
git checkout main
git pull origin main

git tag v5.9.0
git push origin v5.9.0
```

### Option B — Manual Workflow Dispatch
1. Open **GitHub → Actions → Dual-Platform Final Release (Xiaomi 15T APK + iPhone 16 Web PWA)**.
2. Click **Run workflow**:
   - `app_version`: leave blank to use `pubspec.yaml` (`5.9.0+590`)
   - `deploy_web`: `true`
   - `publish_github_release`: `true`
   - `enable_auto_capture`: `true` (default; set `false` for a clean Play Protect APK without notification listener)
   - `require_release_signing`: `false` (switch to `true` after adding keystore secrets)

The workflow executes 4 jobs in order:
1. `verify_and_version` — Gate 1, Gate 5, mascot SHA-256 checksums, `flutter pub get`, `flutter analyze`, `flutter test`.
2. `build_android_arm64` — Builds `naives-accountant-v5.9.0-590-arm64-v8a.apk` + `.sha256` checksum.
3. `build_and_deploy_web_pwa` — Builds Web PWA, validates iPhone 16 fullscreen PWA meta tags (`black-translucent`, `height: 100vh`, `__naivesIosSafeAreaInsets`, no `100dvh`) & `version.json`, deploys to Cloudflare Workers Static Assets, and smoke-checks `/version.json`, `/`, `/manifest.json`, `/sqlite3.wasm`, `/drift_worker.js` (HTTP 200).
4. `publish_dual_platform_release` — Creates/updates GitHub Release `v5.9.0` with APK, `.sha256`, signing fingerprint, and live PWA URL.

---

## 4. Install on Xiaomi 15T (Android 16 / HyperOS 3.1)
1. Download `naives-accountant-v5.9.0-590-arm64-v8a.apk` and its `.sha256` file from the **v5.9.0 GitHub Release**.
2. Verify integrity and install over USB (or tap directly on phone):
   ```bash
   sha256sum -c naives-accountant-v5.9.0-590-arm64-v8a.apk.sha256
   adb install -r naives-accountant-v5.9.0-590-arm64-v8a.apk
   ```
3. In **HyperOS 3.1 Settings → Apps → naives accountant → Battery saver**, select **No restrictions** so background sync/reminders stay reliable.
4. *(Optional Bank Auto-Capture)* In **Tools → Vault → Opt-In Bank Notification Listener**, toggle **ON**, tap **1. Allow Restricted (A16)** → `⋮` Menu → **Allow restricted settings**, then tap **2. Notification Access** → toggle **naives accountant** ON.
5. Open **Vault → Build & Diagnostics** to verify `v5.9.0+590` and confirm no ochre pre-v5.1 warning banner appears.

---

## 5. Install on iPhone 16 (iOS Safari Standalone PWA)
1. Confirm **Tools → Household Sync** shows **0 pending** on any older Home Screen icon.
2. **Delete the old Home Screen icon** (iOS caches `manifest.json` + status-bar presentation at install time).
3. Open **Safari** (not Chrome), visit the **Live URL** from the `v5.9.0` GitHub Release, and tap **Share → Add to Home Screen → Add**.
4. Launch **naives accountant** from the home screen (runs true edge-to-edge fullscreen with `black-translucent` + `viewport-fit=cover` + `100vh` + live DOM safe-area probe and no-cache headers).
5. Open **Tools → Vault → Build & Diagnostics** to confirm **`v5.9.0+590`** and inspect live `Web PWA` viewport & SafeArea inset readouts.
6. Sign into the exact same Household email/code and verify cross-device sync and strict partner read-only isolation.
