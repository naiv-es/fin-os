# Dual-Platform Final Release Runbook (`v5.4.3`)

Ship the **exact same `APP_VERSION` (`5.4.3+543`)** to both **Xiaomi 15T (Android `arm64-v8a` APK)** and **iPhone 16 (Flutter Web PWA on Cloudflare Workers Static Assets)** synced to one Supabase PostgreSQL household DB.

---

## 1. One-Time Supabase SQL Upgrade (`schema_version: 51`)
1. Open **Supabase Dashboard → SQL Editor → New query**.
2. Paste and run [`docs/SUPABASE_V5_UPGRADE.sql`](SUPABASE_V5_UPGRADE.sql) (idempotent, zero `DROP TABLE`, safe on live v4.5 data).
3. Verify the RPC returns `schema_version: 51`:
   ```sql
   select public.health_ping();
   ```
   Expected JSON:
   ```json
   { "ok": true, "schema_version": 51, "server_now_ms": ..., "ts": "..." }
   ```
   *(If skipped, the v5.4.3 app still stays safe: `SyncEngine` automatically defers `fixed_assets`, `loan_payables`, `savings_goals`, `loan_payment`, `asset_purchase`, and `SPLIT` rows in the local queue until you run the SQL upgrade.)*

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

git tag v5.4.3
git push origin v5.4.3
```

### Option B — Manual Workflow Dispatch
1. Open **GitHub → Actions → Dual-Platform Final Release (Xiaomi 15T APK + iPhone 16 Web PWA)**.
2. Click **Run workflow**:
   - `app_version`: leave blank to use `pubspec.yaml` (`5.4.3+543`)
   - `deploy_web`: `true`
   - `publish_github_release`: `true`
   - `enable_auto_capture`: `false` (keeps APK Play Protect clean)
   - `require_release_signing`: `false` (switch to `true` after adding keystore secrets)

The workflow executes 4 jobs in order:
1. `verify_and_version` — Gate 1, Gate 5, mascot SHA-256 checksums, `flutter pub get`, `flutter analyze`, `flutter test`.
2. `build_android_arm64` — Builds `naives-accountant-v5.4.3-543-arm64-v8a.apk` + `.sha256` checksum.
3. `build_and_deploy_web_pwa` — Builds Web PWA, validates iPhone 16 Safari meta tags & `version.json`, deploys to Cloudflare Workers Static Assets, and smoke-checks `/`, `/version.json`, `/manifest.json`, `/sqlite3.wasm`, `/drift_worker.js` (HTTP 200).
4. `publish_dual_platform_release` — Creates/updates GitHub Release `v5.4.3` with APK, `.sha256`, signing fingerprint, and live PWA URL.

---

## 4. Install on Xiaomi 15T (Android 16 / HyperOS 3.1)
1. Download `naives-accountant-v5.4.3-543-arm64-v8a.apk` and its `.sha256` file from the **v5.4.3 GitHub Release**.
2. Verify integrity and install over USB (or tap directly on phone):
   ```bash
   sha256sum -c naives-accountant-v5.4.3-543-arm64-v8a.apk.sha256
   adb install -r naives-accountant-v5.4.3-543-arm64-v8a.apk
   ```
3. In **HyperOS 3.1 Settings → Apps → naives accountant → Battery saver**, select **No restrictions** so background sync/reminders stay reliable.
4. Open **Vault → Household Sync** and confirm no ochre pre-v5.1 warning banner appears.

---

## 5. Install on iPhone 16 (iOS Safari Standalone PWA)
1. Open **Safari** (not Chrome) and visit the **Live URL** printed in the `v5.4.3` GitHub Release.
2. Tap **Share** (square with up arrow) → **Add to Home Screen** → **Add**.
3. Launch **naives accountant** from the home screen (runs true full-screen with `viewport-fit=cover`, live theme-synced status bar, and zero bottom chin gap).
4. **Upgrading an older Home Screen icon (added before `v5.4.3`):** iOS caches the deprecated `black-translucent` status-bar style inside the Home Screen icon itself. First confirm **Tools → Household Sync** shows **0 pending**, then delete the old Home Screen icon, re-add it from Safari, and sign back into your Household.
5. Open **Vault → Household Sync**, sign into the exact same Household email/code, and verify:
   - Logging an expense on Xiaomi 15T appears on iPhone 16 immediately when reopening/resuming the PWA (`AppLifecycleState.resumed` delta pull).
   - `Tools → SPT` reflects pooled bank offsets and updated 31 Dec FX cleanly.
