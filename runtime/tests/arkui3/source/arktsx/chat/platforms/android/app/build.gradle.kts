plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("arkts.android.app")
}

android {
    namespace = "com.arkui3.chat"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.arkui3.chat"
        minSdk = 30
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"

        manifestPlaceholders["arkui3AppEntry"] =
            project.findProperty("ARKUI3_APP_ENTRY") ?: "arktsx.chat.main.ChatLauncher"
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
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

// Materialize the ncnn models the chat camera's gaze pipeline needs (SCRFD
// face detector + iris landmark) into the package's assets dir, so the
// arkts.android.app resource bundling (arkts.yml `assets:`) ships them and the
// runtime extracts them to files/models at startup. Copied at build time —
// not committed. Same scheme as arktsx/gaze copyGazeModels.
val copyChatModels by tasks.registering(Sync::class) {
    from(file("../../../../cv/models")) {
        include("scrfd_500m_kps-opt2.param", "scrfd_500m_kps-opt2.bin", "iris_landmark.param", "iris_landmark.bin")
    }
    into(file("../../../assets/models"))
}

tasks.named("preBuild") { dependsOn(copyChatModels) }

dependencies {
    implementation("androidx.appcompat:appcompat:1.6.1")
    implementation("com.google.android.material:material:1.11.0")
    implementation("androidx.constraintlayout:constraintlayout:2.1.4")
}
