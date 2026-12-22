Read `GEMINI.md`, `docs/MASTER_SPEC_V3.md`, and `docs/SUPABASE_HOUSEHOLD_V4.sql`.
We are upgrading `naives accountant` into a seamless 2-user Household system running the EXACT same version on Android (Xiaomi 15T APK) and iPhone 16 (Flutter Web PWA on Cloudflare Pages) synced to ONE free-tier Supabase PostgreSQL database.

Execute strictly ONE sub-phase at a time and STOP for my approval after each verification gate:

### Sub-Phase 4A (Cross-Platform Drift Local DB & Sync Outbox)
1. Refactor `lib/data/` to use `drift` with conditional imports (`NativeDatabase` on Android/iOS, `WasmDatabase`/IndexedDB on Web) so BOTH `flutter build apk` and `flutter build web --release` succeed from one codebase.
2. Add client-generated UUIDv7 IDs, `household_id`, `owner_user_id`, `visibility` (`shared`/`private`), `updated_at_ms` (UTC ms), `deleted_at_ms`, and a `pending_ops` outbox queue table. Keep full offline local-only mode working even when not signed in.
3. Run `flutter analyze && flutter test && flutter build web --release` and STOP.

### Sub-Phase 4B (Supabase Auth, 6-Digit Partner Invite & Realtime Delta Sync)
1. Add `supabase_flutter` reading `SUPABASE_URL` and `SUPABASE_ANON_KEY` strictly via `String.fromEnvironment` (`--dart-define`, NEVER hardcoded).
2. Implement Household Onboarding in Vault: Email/Password Sign-In, Create Household, Generate 6-Digit Invite Code (15-min SHA-256 hashed), and Join Household via `join_household_by_code` RPC.
3. Implement `SyncEngine`: flushes `pending_ops` idempotently in `created_at` order, subscribes to Supabase Realtime `PostgresChanges` scoped by `household_id`, and forces an immediate delta pull on `AppLifecycleState.resumed` (critical for iOS Safari PWA).
4. Add unit/integration tests for LWW conflict resolution, tombstone deletes, and RLS privacy isolation. Run `flutter analyze && flutter test` and STOP.

### Sub-Phase 4C (Consolidated Household Accounting & iPhone 16 PWA Polish)
1. Add `spouse_transfer` transaction type in `lib/domain/` with automatic inter-spouse elimination: Personal views show outflow/inflow, while Consolidated Household view eliminates `spouse_transfer` cleanly (`Net = Rp 0`, zero double-counting).
2. Add a sleek 3-lens switcher (`Me | Partner | Household`) on Overview, Cash, and Portfolio.
3. Configure `web/index.html` and `web/manifest.json` for iPhone 16 Safari PWA (`apple-mobile-web-app-capable`, `apple-mobile-web-app-status-bar-style: black-translucent`, `viewport-fit=cover`, `apple-touch-icon` using `mascot_app_icon`, and prevent input auto-zoom with `>= 16px` input font size on iOS). Add a compact in-app "Install on iPhone" hint when opened in mobile Safari browser mode.
4. Add unit tests proving `UserA + UserB - SpouseTransfer == Household_Consolidated`. Run `flutter analyze && flutter test && flutter build web --release` and STOP.

### Sub-Phase 4D (Unified Same-Version CI/CD + Keep-Alive)
1. Create `.github/workflows/release_dual_platform.yml`: runs `flutter analyze && flutter test`, builds Android `arm64-v8a` APK artifact, AND builds + deploys Flutter Web PWA to Cloudflare Pages via `cloudflare/wrangler-action` with identical `APP_VERSION` build tag.
2. Create `.github/workflows/supabase_keepalive.yml`: runs every 3 days (`cron: '0 2 */3 * *'`) issuing a lightweight authenticated health ping so Supabase Free Tier never pauses after 7 days of inactivity.
3. Validate YAML syntax and output exact GitHub Secrets checklist (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`).