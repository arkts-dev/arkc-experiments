// ArkUI3 core Android library module.
//
// This file lives at the root of `arktsx/framework/platforms/android/` and is
// the actual `com.android.library` module (previously nested under `sdk/`).
//
// Two consumption modes:
//  1. Standalone: `./gradlew assembleDebug` from this directory.
//  2. Subproject: the `arkts.android` Gradle plugin includes this directory
//     as `:arktsx.ui` (via `DependencyResolver.classify`) and the
//     `arkts.android.app` plugin applies `com.android.library` automatically.
//
// Plugins are declared with `id(...)` (no version) so both modes resolve:
// standalone mode gets versions from settings.gradle.kts's pluginManagement,
// subproject mode gets them from the consumer's pluginManagement.

plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.arkui3.core"
    compileSdk = 36

    defaultConfig {
        minSdk = 30

        ndk {
            abiFilters += "arm64-v8a"
        }

        externalNativeBuild {
            cmake {
                cppFlags += "-std=c++17"
                arguments += "-DANDROID_STL=c++_shared"
                // Allow choosing between skia (default) and android-graphics backends
                // via -PARKUI3_ANDROID_BACKEND=... on the gradle command line.
                if (project.hasProperty("ARKUI3_ANDROID_BACKEND")) {
                    arguments += "-DARKUI3_ANDROID_BACKEND=${project.findProperty("ARKUI3_ANDROID_BACKEND")}"
                }
            }
        }
    }

    sourceSets {
        getByName("main") {
            jniLibs.srcDirs(layout.buildDirectory.dir("jniLibs").get().asFile)
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlin {
        compilerOptions {
            jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
        }
    }

    buildFeatures {
        prefab = true
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }
}

/**
 * Copy etsstdlib.abc (Panda SDK standard library) into assets.
 *
 * etsstdlib.abc is NOT linked into arkui3.abc by smart-arkts link,
 * it must be loaded separately as a boot file by the VM.
 *
 * Path is relative to this file (arktsx/framework/platforms/android/):
 *   ../../../  -> arktsx/framework/
 *   ../../..   -> arktsx/
 *   ../../../../  -> repo root (where node_modules lives)
 */
val copyPackagesToAssets by tasks.registering(Copy::class) {
    from("../../../../node_modules/@idlizer/ui2abc/dest/node_modules/@panda/sdk/ets") {
        include("etsstdlib.abc")
    }
    into("src/main/assets/abc")
    includeEmptyDirs = false
    doFirst {
        println("Copy etsstdlib.abc to src/main/assets/abc")
    }
}

/**
 * Copy ArkTS runtime native libraries from @panda/sdk-android.
 *
 * The .so files come straight from the npm package node_modules.
 */
val copyArkRuntime by tasks.registering(Copy::class) {
    from("../../../../node_modules/@panda/sdk-android/android_arm64/lib")
    into(layout.buildDirectory.dir("jniLibs/arm64-v8a"))
    include("*.so")
    doFirst {
        println("Copy Ark runtime .so files from @panda/sdk-android to jniLibs")
    }
}

tasks.named("preBuild") {
    dependsOn(copyPackagesToAssets)
    dependsOn(copyArkRuntime)
}

dependencies {
    api("androidx.games:games-activity:4.0.0")
    implementation("androidx.appcompat:appcompat:1.7.1")
}
