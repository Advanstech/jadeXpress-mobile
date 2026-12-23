# JadeXpress Manager — Android 1.0.0 Release Package

**Status:** signed APK and Play Store AAB built and verified. The privacy policy is live at `https://jadexpressgh.com/mobile-privacy`, and the complete Play artwork set is ready: 512 × 512 icon, 1024 × 500 feature graphic and three 1080 × 1920 phone screenshots. Play Console submission remains pending owner review of the declarations and the upload itself.

## Release identity

| Field | Value |
|---|---|
| App name | JadeXpress Manager |
| Package / application ID | `com.jadexpress.jadexpress_mobile` |
| Version | `1.0.0` |
| Version code | `1` |
| Minimum Android SDK | 24 — Android 7.0 |
| Target / compile SDK | 36 — Android 16 |
| Production API | `https://jadexpress-api-production.up.railway.app/api/v1` |
| Native ABIs | `arm64-v8a`, `armeabi-v7a`, `x86_64` |

## Built artifacts

| Artifact | Path | SHA-256 |
|---|---|---|
| Signed universal APK | `mobile/build/app/outputs/flutter-apk/app-release.apk` | `ef6816e51a3425a736ecd588818dc650f3d6ee5d432262dba7c79a4bd209ef7d` |
| Signed Play Store AAB | `mobile/build/app/outputs/bundle/release/app-release.aab` | `3ec787ffb48ab87d82f992e25db4055b2ddfb36f82510804175f6d02a038ba4f` |
| Play Store icon, 512 × 512 | `mobile/assets/branding/play-store-icon-512.png` | `bc76e4419305a6631f8f2f30a0307c65b717519b56d5bfec54b1c92730b78302` |

The APK is suitable for direct installation and testing. The AAB is the artifact to upload to Google Play Console.

## Signing

- Keystore: `mobile/android/jadexpress-upload-keystore.jks`
- Key properties: `mobile/android/key.properties`
- Alias: `jadexpress-upload`
- Certificate subject: `CN=JadeXpress, OU=Android Release, O=JadeXpress, L=Accra, ST=Greater Accra, C=GH`
- Certificate SHA-256: `0c3b3779d8c8b41f3c3e40eb0801eb64ba5f938ecf529e43e6168c8fac7806dc`
- The APK verifies with APK Signature Scheme v2 and one RSA 2048 signer.
- The AAB passes `jarsigner -verify`. Its self-signed certificate warning is expected for an Android upload key.

**Back up both the keystore and its passwords now.** Store them in an encrypted offline backup and a password manager, not in source control or chat. If Play App Signing is enabled, this is the upload key and Google can help reset a lost upload key. Without Play App Signing, losing this key prevents future updates under the same package name.

The keystore and `key.properties` are covered by `mobile/android/.gitignore` and have owner-only permissions. `mobile/` currently has no Git repository, so source control is not a backup.

## Verification completed

- `flutter analyze` — no issues.
- `flutter test` — all 13 tests passed, including numeric-string chart regression coverage.
- `flutter build web --release` — completed successfully.
- Storefront `pnpm build` — completed successfully and includes the static `/mobile-privacy` route.
- Changed storefront files pass targeted ESLint and `tsc --noEmit`.
- `apksigner verify --verbose --print-certs` — APK signature verified.
- `aapt dump badging` — package, version, SDK levels, label and native ABIs verified.
- `jarsigner -verify` — AAB JAR signature verified.
- Production API string found in both release native snapshots; localhost and Android-emulator API strings absent.
- Release manifest does not enable cleartext traffic.
- Adaptive Android 8+ launcher icon and legacy icons for older Android versions are packaged.
- System, Light and Dark theme selection persists and applies at runtime.

## Rebuild commands

Run from `mobile/`:

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release \
  --dart-define=API_BASE_URL=https://jadexpress-api-production.up.railway.app/api/v1
flutter build appbundle --release \
  --dart-define=API_BASE_URL=https://jadexpress-api-production.up.railway.app/api/v1
```

Release builds always select the upload signing configuration. Missing or invalid signing properties fail the release build instead of silently falling back to debug signing or producing an unsigned artifact.

## Play Store assets prepared

| Asset | Path | Status |
|---|---|---|
| App icon, 512 × 512 PNG | `mobile/assets/branding/play-store-icon-512.png` | Ready |
| Feature graphic, 1024 × 500 PNG | `mobile/release/play-store/feature-graphic-1024x500.png` | Ready |
| Phone screenshots, 3 × 1080 × 1920 PNG | `mobile/release/play-store/screenshots/01-overview.png`, `02-approvals.png`, `03-sales.png` | Ready |
| Listing title, descriptions and release notes | `mobile/release/play-store/listing.md` | Ready for owner review |
| Plain-text release notes | `mobile/release/play-store/release-notes.txt` | Ready |
| Privacy policy | `https://jadexpressgh.com/mobile-privacy` | Live; source at `mobile/release/play-store/privacy-policy.html` |
| Data Safety draft | `mobile/release/play-store/data-safety.md` | Requires owner confirmation |

Regenerate the feature graphic on macOS with:

```bash
python3 scripts/generate_play_feature_graphic.py
```

## Remaining before Play submission

### 1. Privacy policy - live

The public policy is live at:

`https://jadexpressgh.com/mobile-privacy`

It was verified publicly reachable on 2026-11-28. The source is `enter_/src/app/(public)/mobile-privacy/page.tsx`, linked from the storefront footer. The owner should still review the policy, contact details, retention wording and effective date before submission.

### 2. Phone screenshots - captured

Three portrait screenshots at 1080 × 1920 are ready in `mobile/release/play-store/screenshots/`:

| # | File | Screen |
|---|---|---|
| 1 | `01-overview.png` | Business overview with daily sales, approval count and revenue rhythm |
| 2 | `02-approvals.png` | Decision Desk approval queue |
| 3 | `03-sales.png` | Sales receipts and tender activity |

They were captured from the Flutter app against the sanitized mock backend in `scripts/screenshot_mock_server.mjs`, using a 360 × 640 CSS viewport at 3× pixel density. The demo branch, manager, cashier, receipts and amounts are fictional; no live customer, staff or financial data is shown.

The capture build renders the currency as ISO code `GHS` because the headless web renderer has no cedi glyph. The Android build still formats money as `GH₵`.

To recapture, run `node scripts/screenshot_mock_server.mjs`, build web with `--dart-define=API_BASE_URL=http://localhost:4010/api/v1`, serve `build/web`, then drive Chrome through `scripts/cdp_session.mjs`. Google Play requires at least two phone screenshots; confirm the current Console requirements when creating the release.

### 3. Complete Play Console declarations

- Create the app under the correct developer account.
- Use Business as the category and English (United States) for the prepared copy.
- Review the target audience, content rating, ads and in-app purchase declarations.
- Confirm the Data Safety draft against current server behavior.
- Add the public privacy-policy URL and support contact.
- Enroll in Play App Signing and retain the upload-key backup.
- Upload the AAB to internal testing first.
- Complete device compatibility and pre-launch checks before a staged production rollout.

Because this is a staff-only app, also consider internal/closed testing or Managed Google Play private distribution rather than an unrestricted public release.
