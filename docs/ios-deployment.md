# Deploying FinOS to iOS

FinOS is configured for iOS out of the box:
- `CFBundleDisplayName`: `FinOS`
- `CADisableMinimumFrameDurationOnPhone`: `true` (120Hz ProMotion)
- `NSFaceIDUsageDescription`, `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription` configured in `ios/Runner/Info.plist`
- All plugins (`sqflite`, `local_auth`, `flutter_secure_storage`, `image_picker`, `cryptography`, `http`, `intl`) natively support iOS.

## Build on macOS (Xcode)
```bash
flutter pub get
cd ios && pod install && cd ..
open ios/Runner.xcworkspace
```
Select **Runner → Signing & Capabilities**, choose your Apple Developer Team, then run `flutter run --release` or `flutter build ipa`.

## Cloud CI Verification
`.github/workflows/ci.yml` includes a `macos-latest` job (`flutter build ios --release --no-codesign`) that validates iOS compilation on every push.
