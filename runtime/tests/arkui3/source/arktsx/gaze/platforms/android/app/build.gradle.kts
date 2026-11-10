plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("arkts.android.app")
}

android {
    namespace = "com.arkui3.gaze"
    compileSdk = 36

    defaultConfig {
        // ARKUI3_APP_ID lets sibling apps from this repo coexist on one
        // device (e.g. the mirror builds as com.arkui3.mirror) without
        // clobbering the base gaze-demo install.
        applicationId = project.findProperty("ARKUI3_APP_ID") as String? ?: "com.arkui3.gaze"
        minSdk = 30
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"

        manifestPlaceholders["arkui3AppEntry"] =
            project.findProperty("ARKUI3_APP_ENTRY") ?: "arktsx.gaze.main.GazeLauncher"
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
            // libAudioNativeModule.so MUST ship: libArkui3Activity.so lists it
            // as DT_NEEDED, so excluding it makes System.loadLibrary fail with
            // UnsatisfiedLinkError at activity init. A loaded module whose
            // ArkTS peer is absent from the bundled abc is fine — the peer is
            // only resolved if the abc actually calls into it.
        }
        dex {
            useLegacyPackaging = true
        }
        doNotStrip += "*/arm64-v8a/*.so"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}

// Materialize the ncnn models the gaze pipeline needs (SCRFD face detector +
// iris landmark) into the package's assets dir, so the plugin's
// `bundleArktsResources` ships them (arkts.yml `assets:`) and the runtime
// extracts them to files/models at startup. Copied at build time — not
// committed.
val copyGazeModels by tasks.registering(Sync::class) {
    from(file("../../../../cv/models")) {
        include("scrfd_500m_kps-opt2.param", "scrfd_500m_kps-opt2.bin", "iris_landmark.param", "iris_landmark.bin")
    }
    into(file("../../../assets/models"))
}

// The app sources (lib/main.ets, lib/mirror.ets) live in the default target,
// so the plugin's generic `bundleArktsResources` compiles the right abc and
// bundles the declared assets; it only needs the staged models first.
tasks.named("bundleArktsResources") {
    dependsOn(copyGazeModels)
}

dependencies {
    implementation("androidx.appcompat:appcompat:1.6.1")
    implementation("com.google.android.material:material:1.11.0")
    implementation("androidx.constraintlayout:constraintlayout:2.1.4")
}
