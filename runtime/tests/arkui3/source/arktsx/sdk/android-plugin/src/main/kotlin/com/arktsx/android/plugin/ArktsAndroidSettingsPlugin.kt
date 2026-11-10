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

import org.gradle.api.Plugin
import org.gradle.api.initialization.Settings
import org.gradle.api.logging.Logging
import java.io.File

/**
 * Settings plugin applied in `platforms/android/settings.gradle.kts`.
 *
 * Responsibilities:
 *  - Discover the ArkTS project layout (`.arkts_tool`, `arkts.yml`).
 *  - Walk the package_graph transitively from the project's `name`.
 *  - Call `include(...)` for every dependency that has a `platforms/android`
 *    directory, with its `projectDir` set accordingly.
 *  - Publish the resolution result on the Gradle object so the companion
 *    project plugin (`arkts.android.app`) can wire dependencies without
 *    re-doing discovery.
 *
 * Usage in settings.gradle.kts:
 *
 * ```
 * plugins {
 *     id("arkts.android")
 * }
 * ```
 */
class ArktsAndroidSettingsPlugin : Plugin<Settings> {

    override fun apply(settings: Settings) {
        val layout = ProjectDiscovery.resolve(settings.settingsDir)

        val buildTarget = BuildTarget.fromEnvironment(System.getenv())

        val resolver = DependencyResolver(layout.packageConfig, layout.packageGraph)
        val resolution = resolver.resolve(
            rootPackageName = layout.manifest.name,
            includeRootDevDependencies = buildTarget.includesDevDependencies,
        )

        val registered = LinkedHashMap<String, File>()
        for (module in resolution.included) {
            val canonical = module.platformDir.canonicalFile
            if (registered.values.any { it.canonicalFile == canonical }) continue
            settings.include(":${module.gradleProjectName}")
            settings.project(":${module.gradleProjectName}").projectDir = module.platformDir
            registered[module.gradleProjectName] = canonical
        }

        // Stash the result on the Gradle object's extensions so the project
        // plugin can access it via `gradle.extensions` without re-running
        // discovery. `settings.gradle` is the same Gradle instance that
        // later surfaces as `project.gradle` in the project plugin.
        val holder = ArktsResolutionHolder(
            resolution = resolution,
            rootPackageName = layout.manifest.name,
            packageConfig = layout.packageConfig,
            packageGraph = layout.packageGraph,
            arktsProjectDir = layout.projectDir,
        )
        settings.gradle.extensions.add(ArktsResolutionHolder.NAME, holder)

        val logger = Logging.getLogger("arkts.android")
        logger.lifecycle(
            "[arkts.android] Project '{}': included {} module(s), skipped {} package(s) without platforms/android",
            layout.manifest.name,
            registered.size,
            resolution.skipped.size,
        )
        resolution.skipped.forEach {
            logger.debug("[arkts.android]   skipped '{}': {}", it.packageName, it.reason)
        }
    }

    internal companion object {
        const val ID = "arkts.android"
    }
}
