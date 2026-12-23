# Marshella Partner Mascot Pack — Antigravity Integration Guide

Unzip `marshella_mascot_pack_antigravity_v1.zip` directly into the `fin-os` repository root. Every path mirrors Vian's existing `assets/mascot/` structure without overwriting any of Vian's assets.

## 1. Register Assets in `pubspec.yaml`
Add these three lines under `flutter: assets:` (keeping Vian's existing mascot entries untouched):

```yaml
flutter:
  assets:
    - assets/mascot/
    - assets/mascot/stickers/
    - assets/mascot/marshella/
    - assets/mascot/marshella/stickers/
    - assets/mascot/marshella/icons/
```

## 2. Wire Persona Switching (Zero-Breakage)
`lib/presentation/mascot/naives_mascot.dart` is backwards-compatible (`persona` defaults to `MascotPersona.vian`):
- Resolve active persona from the signed-in user or active household lens (`MascotPersona.fromUserKey(activeLensOrUser)`):
  - **Vian / Android APK / My Books:** `MascotPersona.vian`
  - **Marshella / Shella / iPhone 16 Web PWA / Partner's Books:** `MascotPersona.marshella`
- Pass `persona: activePersona` into:
  - `NaivesSplashHero(persona: activePersona)` on the Splash screen
  - `NaivesMascot(mood: ..., persona: activePersona, enableFloat: ...)` on Overview, Cash/Cicilan, Portfolio, Import/OCR, Vault, and Quick Record

## 3. Optional iPhone 16 PWA Icons (`web/`)
If deploying a dedicated Marshella Home Screen icon on her iPhone 16, copy:
- `assets/mascot/marshella/icons/apple-touch-icon.png` -> `web/icons/apple-touch-icon.png` (`180x180`, opaque)
- `assets/mascot/marshella/icons/icon-192.png` & `icon-512.png` -> `web/icons/`
- `assets/mascot/marshella/icons/icon-192-maskable.png` & `icon-512-maskable.png` -> `web/icons/`

## 4. Verification Gate
Run:
```bash
flutter pub get && flutter analyze && flutter test
```
Assert:
1. All 6 Marshella WebP stickers + `marshella_3d_floating.webp` load cleanly with 0 missing-asset warnings.
2. `NaivesMascot` widget tests pass for BOTH `MascotPersona.vian` and `MascotPersona.marshella` with `disableAnimations: true` and `false`.
3. Total Marshella WebP runtime payload stays under 180 KB.
