import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: read android/key.properties when present (local upload
// keystore, gitignored). A release build without it fails unless
// -PallowDebugSigning is passed (CI); debug/profile builds always fall back to
// the debug signature.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "app.nowpill"
    // flutter_local_notifications 23.x requires SDK 37+ (exact-alarm APIs).
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications 23.x requires core library desugaring
        // for scheduled notifications on older Android versions.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.nowpill"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // 26: the health plugin (Health Connect) requires Android 8.0+.
        minSdk = maxOf(flutter.minSdkVersion, 26)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Two distributions, same applicationId/versioning.
    //   play   -> Google Play. No self-updater; REQUEST_INSTALL_PACKAGES is
    //             removed (never added); build with `--flavor play`.
    //   github -> GitHub releases. GitHub APK self-updater available; the
    //             `github` source set adds REQUEST_INSTALL_PACKAGES.
    // AGP 8+ defaults BuildConfig off; needed for BuildConfig.FLAVOR.
    buildFeatures {
        buildConfig = true
    }

    flavorDimensions += "distribution"
    productFlavors {
        create("play") {
            dimension = "distribution"
        }
        create("github") {
            dimension = "distribution"
        }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Never silently ship a debug-signed release. CI, which has no
            // keystore, opts into the debug signature explicitly with
            // -PallowDebugSigning (or ORG_GRADLE_PROJECT_allowDebugSigning).
            // The guard only fires for release tasks: this block is configured
            // for debug builds too, and `flutter run` must keep working.
            val releaseRequested = gradle.startParameter.taskNames.any {
                it.contains("release", ignoreCase = true)
            }
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                signingConfig = signingConfigs.getByName("debug")
                if (releaseRequested && !project.hasProperty("allowDebugSigning")) {
                    throw GradleException(
                        "android/key.properties is missing: release builds need the " +
                            "upload keystore. See doc/play-store-release.md, or pass " +
                            "-PallowDebugSigning for a debug-signed build.",
                    )
                }
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // SAF tree access for the file-sync folder bridge (Phase 19).
    implementation("androidx.documentfile:documentfile:1.1.0")
    // FileProvider for verified APK install hand-off (updater).
    implementation("androidx.core:core-ktx:1.19.1")
}
