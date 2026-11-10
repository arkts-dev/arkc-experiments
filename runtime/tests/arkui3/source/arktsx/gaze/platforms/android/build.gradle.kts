// ArkTS gaze module — Android library.
//
// This file lives at the root of `arktsx/gaze/platforms/android/` and is the
// actual `com.android.library` module. The `arkts.android` Gradle plugin
// includes this directory as `:arktsx.gaze` for any app whose dependency
// closure contains arktsx.gaze (e.g. chat), and applies
// `com.android.library` automatically. gaze itself is pure ArkTS — its
// native inference code ships via the `:arktsx.cv` module — so this module
// carries no jniLibs of its own.
//
// The standalone gaze demo app lives under `app/` (own settings.gradle.kts,
// not resolver-reachable) and builds with `cd app && ./gradlew assembleDebug`.

plugins {
    id("com.android.library")
}

android {
    namespace = "com.arkui3.gaze"
    compileSdk = 36

    defaultConfig {
        minSdk = 30

        ndk {
            abiFilters += "arm64-v8a"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        buildConfig = false
    }
}
