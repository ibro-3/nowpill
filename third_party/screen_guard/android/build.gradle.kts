group = "dev.anasezz.screen_guard"
version = "1.0-SNAPSHOT"

// Vendored copy of screen_guard 0.0.5 (MIT, see LICENSE), migrated to
// Built-in Kotlin: no `kotlin-android` application and no KGP classpath —
// Flutter's plugin loader applies the Kotlin Android plugin with the
// toolchain-pinned Kotlin version, mirroring other built-in-Kotlin plugins
// (e.g. local_auth_android). Upstream: https://github.com/Anas3Ezz/screen_guard
buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.android.tools.build:gradle:8.1.0")
    }
}

rootProject.allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

android {
    namespace = "dev.anasezz.screen_guard"
    compileSdk = flutter.compileSdkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        minSdk = 21
    }
}
