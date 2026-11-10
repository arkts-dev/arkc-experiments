pluginManagement {
    // Read arkts.sdk from local.properties (written by `arkui3 create`) and
    // includeBuild the ArkTS Android Gradle plugin from the SDK. Mirrors
    // Flutter's flutter.sdk pattern.
    val arktsSdkPath = run {
        val properties = java.util.Properties()
        file("local.properties").inputStream().use { properties.load(it) }
        val arktsSdkPath = properties.getProperty("arkts.sdk")
        require(arktsSdkPath != null) {
            "arkts.sdk not set in local.properties. Re-run 'arkui3 create' or set it manually."
        }
        arktsSdkPath
    }

    includeBuild("$arktsSdkPath/android-plugin")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
    plugins {
        id("com.android.application") version "9.0.1"
        id("com.android.library") version "9.0.1"
        id("org.jetbrains.kotlin.android") version "2.1.0"
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "{{appName}}"

plugins {
    id("arkts.android")
    id("com.android.application") apply false
    id("com.android.library") apply false
    id("org.jetbrains.kotlin.android") apply false
}

include(":app")
