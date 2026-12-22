---
name: flutter-live-preview
description: Builds and serves a real interactive Flutter Web live preview of Naives Accountant inside the Antigravity Preview pane, verifies rendering and console health in the built-in browser, and handles native plugin Web fallbacks.
---

# Skill: Flutter Live Preview

## Workflow
1. Ensure `assets/` permissions are world-readable (`chmod -R a+rX assets/`) so SVG/WebP mascots never hit HTTP 403 on static servers.
2. Verify `kIsWeb` selects `InMemoryNaivesRepository` in `lib/main.dart` (preserving Android/iOS SQLite v3 persistence untouched).
3. Run `flutter analyze && flutter build web --release`.
4. Start a persistent daemon (`IsDaemon: true`):
   ```bash
   python3 -m http.server 8080 --directory build/web --bind 0.0.0.0
   ```
5. Create a `UserFacing: true` `.url.json` artifact pointing to `http://localhost:8080` for Antigravity's Preview pane.
6. Verify zero console/network errors and live interactive navigation using the `browser` subagent.
