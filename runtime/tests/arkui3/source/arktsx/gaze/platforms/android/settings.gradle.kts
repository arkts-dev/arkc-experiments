pluginManagement {
    includeBuild("../../../sdk/android-plugin")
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

plugins {
    id("arkts.android")
    id("com.android.application") apply false
    id("com.android.library") apply false
    id("org.jetbrains.kotlin.android") apply false
}

rootProject.name = "GazeDemo"
// The application module lives in app/ (same layout as a2ui-browser); the
// arktsx.gaze library module is included automatically by the arkts.android
// resolver from this directory.
include(":app")
