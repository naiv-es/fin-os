# Household Mascot Pack (Full Binary Bundle) — Antigravity Integration Guide

Unzip `household_mascot_pack_antigravity_v2_full.zip` directly into the `fin-os` repository root. Every file mirrors `assets/mascot/` (Vian) and `assets/mascot/marshella/` (Marshella) cleanly under `assets/mascot/household/` with **zero overwrites** and **all WebP/PNG binaries pre-sliced and verified**.

## 1. Register Assets in `pubspec.yaml`
Keep existing Vian and Marshella entries intact and add these three lines under `flutter: assets:`:

```yaml
flutter:
  assets:
    - assets/mascot/household/
    - assets/mascot/household/stickers/
    - assets/mascot/household/icons/
```

## 2. Wire Tri-Persona Switching (Zero-Breakage)
`lib/presentation/mascot/naives_mascot.dart` is 100% backwards-compatible (`persona` defaults to `MascotPersona.vian`):
- Resolve active persona via `MascotPersona.fromUserKey(activeLensKey)`:
  - `'vian'` / `'me'` -> `MascotPersona.vian`
  - `'marshella'` / `'shella'` / `'partner'` -> `MascotPersona.marshella`
  - `'household'` / `'family'` / `'consolidated'` -> `MascotPersona.household`
- Pass `persona: activePersona` into:
  - `NaivesLensAvatar(persona: activePersona, size: 34)` inside the Tokyo Kakeibo header lens dropdown pill
  - `NaivesSplashHero(persona: activePersona, size: 224)` on the Splash screen
  - `NaivesMascot(mood: ..., persona: activePersona, enableFloat: ...)` across Overview, Cash & Payables, Wealth, Import/OCR, Vault, and Quick Record

## 3. Verification Gate
Run:
```bash
flutter pub get && flutter analyze && flutter test && flutter build web --release
```
Assert:
1. All 6 Household WebP stickers + `household_3d_floating.webp` + `household_avatar_128.png` load cleanly with 0 missing-asset warnings.
2. `test/presentation/mascot/household_mascot_test.dart` passes with `disableAnimations: true` and `false`.
3. Existing Vian and Marshella personas render unchanged.
