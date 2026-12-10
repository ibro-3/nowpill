# Google Play release readiness

NowPill `app.nowpill`, app label `NowPill`. Build with **Flutter 3.50.1
(Dart 3.14)**; CI uses the same. See `README.md` §Build and
`tool/build_release.sh`.

## What is already in place

- **App Bundle:** `flutter build appbundle --release --flavor play` →
  `build/app/outputs/bundle/playRelease/app-play-release.aab` (also emitted by
  `tool/build_release.sh` as `dist/nowpill-<version>.aab`). Signed AAB.
- **Signing:** `android/app/build.gradle.kts` reads gitignored
  `android/key.properties` (see `android/key.properties.example`); upload key
  `CN=NowPill`; **Play App Signing** enrollment recommended. CI restores the
  keystore from secrets. `tool/build_release.sh` now **refuses to run without
  `android/key.properties`**. Keep an offline backup of the keystore +
  passwords. (A standalone `flutter build appbundle` still falls back to debug
  signing if `key.properties` is missing — never upload that.)
- **SDK levels:** `minSdk=26` (the health plugin requires Android 8.0+), **`targetSdk=36`** (Play min 36 for new apps +
  updates since 2026-08-31), `compileSdk=37`, NDK `28.2.13676358`.
- **16 KB memory pages:** all native libs 16 KB-aligned; `zipalign -P 16`
  verified; requirement enforced 2027-02-01.
- **64-bit:** `arm64-v8a` + `x86_64` in bundle.
- **Privacy / data safety:** local-first; no accounts/analytics/ads; no data
  collected; privacy policy `store/privacy-policy.md` + Play data-safety
  answers; `android:allowBackup="false"`; no cleartext. Host policy at a public
  URL. The 1.0 diagnostics log is in-memory and never transmitted, so it does
  not change any data-safety answer (App info and performance → not collected).
- **Store assets:** `store/listing.md`, `store/play-icon-512.png` (512 PNG +
  alpha), `store/feature-graphic-1024x500.png`, `store/screenshots-play/`.
- **0.20 screenshots:** `doc/screenshots/0.20/` holds phone-size light/dark
  captures of Today, Habits (list and grid), Stats, the evening wrap-up and
  the milestone ceremony. Regenerate headless with
  `flutter test tool/screenshots/capture_test.dart` (fonts load from the repo
  and the Flutter SDK; no display or emulator needed).
- **PWA:** `web/manifest.json` (name/short name, 192/512 + maskable icons,
  mint theme color, standalone display) and the `web/index.html` meta tags
  carry the same 0.20 name and description as the listing.
- **Desktop:** the Linux runner enforces a 360×480 minimum window (M3 compact
  starts at 360dp; the height stays below the 500dp short-window threshold);
  keyboard shortcuts (Ctrl/⌘ + 1–4, K, /, g-chords, Alt+Home)
  live in `lib/core/widgets/app_shortcuts.dart` with the Ctrl/⌘ + / help
  overlay.
- **Tests/CI:** `flutter analyze`, `dart format`, `flutter test`,
  `build_runner`, `.github/workflows/ci.yml`, tag release workflow.

## Play policy — self-updater (resolved with a `play` flavor)

Google Play prohibits self-updating outside Play and restricts
`REQUEST_INSTALL_PACKAGES` to package-installing core apps. The app keeps a
**GitHub self-updater**, but only in a dedicated **`github` flavor**:

- `play` flavor (Google Play): **no `REQUEST_INSTALL_PACKAGES`** (it lives in
  `android/app/src/github/`, never added on `play`), native `app.nowpill/update`
  channel **not registered** (`BuildConfig.FLAVOR != "play"`), Dart updater
  disabled (`kPlayBuild` in `lib/data/updates/update_coordinator.dart`,
  `appFlavor == 'play'`), Settings → Updates hidden. No GitHub update checks.
- `github` flavor: permission + `app.nowpill/update` + updater present for
  GitHub APK distribution. **Build GitHub artifacts with `--flavor github`.**

Still scrub GitHub-update copy from the **Play** listing + privacy policy
(this shared repo copy targets both). Play in-app updates are an alternative
if you want update prompts on Play.

## Versioning

- `pubspec.yaml` `version: X.Y.Z+N` → `versionName` + `versionCode`. **Bump
  `+N` (versionCode) every upload;** Play rejects reused/lower codes.
- Tidy `CHANGELOG.md`; reconcile listing vs. app truth.

## Play Console checklist (not verifiable from repo)

1. App + developer account; **Play App Signing**; **upload `.aab`**, not APK.
2. Listing: name, short/full desc, category `Productivity`, tags, contact,
   **public privacy-policy URL**, website (`store/`).
3. **Feature graphic 1024×500** + **512 icon** + **≥2 screenshots** (≤8,
   no alpha, ≤2:1); optional tablet; alt text. Verify in Console preview.
4. Content rating questionnaire; target audience/Families; ads = none; app
   access (no login); **Data safety**; **no account-deletion needed**.
5. **Sensitive-permission declarations:** `REQUEST_INSTALL_PACKAGES` (see
   blocker — remove for Play), **`SCHEDULE_EXACT_ALARM`** (reminders;
   graceful inexact fallback; `requestExactAlarmsPermission`),
   `POST_NOTIFICATIONS`, `USE_BIOMETRIC`, **Health Connect**
   (`READ_STEPS`, `READ_ACTIVE_CALORIES_BURNED`, `ACTIVITY_RECOGNITION` —
   requires the Play Console Health apps declaration; opt-in, read-only,
   on-device). No foreground services, no
   `MANAGE_EXTERNAL_STORAGE`, no `WRITE_EXTERNAL_STORAGE`, no location/
   camera/contacts.
6. **Android 16 / API-36 smoke test** on real device + tablet; edge-to-edge,
   predictive back, large-screen behavior.
7. For a **new personal Play account:** **closed test, ≥12 testers, 14 days**,
   before production. Staged rollout.

## Repo hygiene

- Clean tree; commit `CHANGELOG`, `store/`, `doc/`, code; **never commit**
  `android/key.properties`, `android/keystore/`, `local.properties`, or build
  outputs (all gitignored).
- `screen_guard 0.0.5` applies its own Kotlin Gradle Plugin (Flutter warns
  future versions will fail) — track upstream.
