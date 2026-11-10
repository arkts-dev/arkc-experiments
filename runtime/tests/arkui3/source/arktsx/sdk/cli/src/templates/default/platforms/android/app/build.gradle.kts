plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("arkts.android.app")
}

android {
    namespace = "{{bundleName}}"
    compileSdk = 36

    defaultConfig {
        applicationId = "{{bundleName}}"
        minSdk = 30
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"

        manifestPlaceholders["arkui3AppEntry"] =
            project.findProperty("ARKUI3_APP_ENTRY") ?: "{{appEntryClass}}"
    }

    packaging {
        jniLibs { useLegacyPackaging = true }
        dex { useLegacyPackaging = true }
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

dependencies {
    implementation("androidx.appcompat:appcompat:1.6.1")
    implementation("com.google.android.material:material:1.11.0")
    implementation("androidx.constraintlayout:constraintlayout:2.1.4")
}
