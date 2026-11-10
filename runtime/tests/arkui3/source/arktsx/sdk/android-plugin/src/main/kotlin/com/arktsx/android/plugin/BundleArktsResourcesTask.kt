/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.arkts.android.plugin

import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.TaskAction
import org.gradle.process.ExecOperations
import org.gradle.work.DisableCachingByDefault
import java.io.File
import javax.inject.Inject

/**
 * Invokes the ArkUI3 SDK's `bin/android-bundle-resources` script.
 *
 * Implemented as a custom task class — rather than `DefaultTask` with a
 * `doFirst { project.exec { ... } }` lambda — so that it can use
 * [ExecOperations], which is the only supported API for launching external
 * processes from a Gradle task. `Project.exec` was deprecated in Gradle 8
 * and removed in Gradle 9.
 *
 * Inputs and outputs are exposed as Gradle properties so configuration
 * stays lazy: `ARKUI3_SDK_ROOT` is not read until the task executes, so
 * `./gradlew tasks` works even without the env var set.
 *
 * Validation (SDK root resolution, script existence) happens at execution
 * time, never at configuration time.
 *
 * Platform dispatch:
 *  - Windows: `cmd.exe /c <sdk>/bin/android-bundle-resources.bat ...`
 *  - Otherwise: `<sdk>/bin/android-bundle-resources ...`
 */
@DisableCachingByDefault(because = "Delegates to an external process; caching is not meaningful")
abstract class BundleArktsResourcesTask : DefaultTask() {

    /** SDK root path. Wired from `arkts { sdkRoot.set(...) }` falling back to `ARKUI3_SDK_ROOT`. */
    @get:Input
    abstract val sdkRoot: Property<String>

    /** ArkTS project root (parent of `platforms/android/`); becomes arg1 to the script. */
    @get:Input
    abstract val projectRoot: Property<String>

    /** Output directory; becomes arg2 to the script. Subdirs `assets/`, `res/`, `jniLibs/` are wired into AGP. */
    @get:OutputDirectory
    abstract val outDir: DirectoryProperty

    @get:Inject
    abstract val execOperations: ExecOperations

    @TaskAction
    fun runBundleScript() {
        val sdkRootPath = sdkRoot.orNull
        if (sdkRootPath.isNullOrBlank()) {
            throw GradleException(
                "ArkUI3 SDK root is not configured. Set it via either:\n" +
                    "  - arkts { sdkRoot.set(\"/path/to/sdk\") } in app/build.gradle.kts, or\n" +
                    "  - the ARKUI3_SDK_ROOT environment variable."
            )
        }
        val sdkDir = File(sdkRootPath)
        if (!sdkDir.isDirectory) {
            throw GradleException(
                "ArkUI3 SDK root ('$sdkRootPath') is not a directory or does not exist. " +
                    "Check your arkts { sdkRoot.set(...) } or ARKUI3_SDK_ROOT value."
            )
        }

        val isWindows = System.getProperty("os.name").lowercase().startsWith("windows")
        val scriptName = if (isWindows) "android-bundle-resources.bat" else "android-bundle-resources"
        val script = sdkDir.resolve("bin/$scriptName")
        if (!script.isFile) {
            throw GradleException(
                "SDK script not found: ${script.absolutePath}\n" +
                    "The ArkUI3 SDK at ARKUI3_SDK_ROOT='$sdkDir' does not include " +
                    "bin/$scriptName. Install a newer version of the ArkUI3 SDK that ships " +
                    "the android-bundle-resources script."
            )
        }

        val projectRootPath = projectRoot.get()
        val outDirFile = outDir.get().asFile.apply { mkdirs() }
        val command: List<String> = if (isWindows) {
            listOf("cmd.exe", "/c", script.absolutePath, projectRootPath, outDirFile.absolutePath)
        } else {
            listOf(script.absolutePath, projectRootPath, outDirFile.absolutePath)
        }

        logger.lifecycle("[arkts.android.app] Bundling ArkTS resources from {}", projectRootPath)
        logger.lifecycle("[arkts.android.app] Running: {}", command.joinToString(" "))
        execOperations.exec { commandLine(command) }
        logger.lifecycle("[arkts.android.app] ArkTS resources bundled into {}", outDirFile.absolutePath)
    }
}
