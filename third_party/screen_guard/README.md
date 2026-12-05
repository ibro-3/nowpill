# screen_guard (vendored)

Vendored copy of [screen_guard](https://github.com/Anas3Ezz/screen_guard)
0.0.5 (MIT — see `LICENSE`), used via a path dependency in the app's
`pubspec.yaml`.

## Why vendored?

Upstream 0.0.5 (the latest published release) applies the Kotlin Gradle
Plugin itself (`kotlin-android` with KGP 1.9.0), which Flutter flags:

> WARNING: Your app uses the following plugins that apply Kotlin Gradle
> Plugin (KGP): screen_guard — future versions of Flutter will fail to
> build ...

No upstream release supports Built-in Kotlin yet, so the plugin is vendored
with exactly one change: `android/build.gradle` migrated to
`android/build.gradle.kts` using Built-in Kotlin (no KGP application or
classpath; Flutter's plugin loader applies the Kotlin Android plugin).
The Dart API, Android Kotlin code, and iOS Swift code are identical to
0.0.5 except two app-lint fixes in `lib/screen_guard.dart` (unnamed
library directive, doc reference).

Prefer this over the pub.dev dependency until upstream ships a
Built-in-Kotlin release; then delete this directory, restore
`screen_guard: ^x.y.z` in `pubspec.yaml`, and re-verify.
