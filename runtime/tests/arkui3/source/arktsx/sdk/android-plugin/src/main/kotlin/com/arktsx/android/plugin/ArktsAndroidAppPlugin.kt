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

import org.gradle.api.Action
import org.gradle.api.GradleException
import org.gradle.api.Plugin
import org.gradle.api.Project
import org.gradle.api.plugins.JavaPlugin
import org.gradle.api.file.Directory
import org.gradle.api.provider.Property
import org.gradle.api.provider.Provider
import org.gradle.kotlin.dsl.register
import java.io.File

/**
 * Project plugin applied in `platforms/android/app/build.gradle.kts` (i.e.
 * to the consumer's `:app` module).
 *
 * Responsibilities:
 *  - Retrieve the resolution result published on Settings extensions by
 *    `arkts.android`.
 *  - Apply `com.android.library` to every included `:arktsx.*` subproject
 *    via a `gradle.beforeProject {}` hook.
 *  - For each included module, add `implementation(project(":..."))` for its
 *    own resolved direct deps that also have a `platforms/android` dir.
 *  - Add all `:arktsx.*` modules as `implementation(project(...))` deps of
 *    `:app`.
 *  - Register a `bundleArktsResources` task that invokes the ArkUI3 SDK's
 *    `bin/android-bundle-resources` script, wire it as a dependency of AGP's
 *    `preBuild`, and register its generated `assets/`, `res/`, and `jniLibs/`
 *    subdirectories as additional main source-set directories on `:app`.
 *
 * This plugin does NOT touch `:arkui3-core` or any non-`:arktsx.*` project;
 * those remain under the consumer's direct control.
 */
class ArktsAndroidAppPlugin : Plugin<Project> {

    override fun apply(app: Project) {
        val holder = app.gradle.extensions.findByName(ArktsResolutionHolder.NAME)
                as? ArktsResolutionHolder
            ?: throw org.gradle.api.GradleException(
                "arkts.android.app plugin applied to ${app.path} but the " +
                    "arkts.android settings plugin was not applied in settings.gradle.kts. " +
                    "Add `plugins { id(\"arkts.android\") }` to settings.gradle.kts."
            )

        // Register the consumer-facing DSL extension. The consumer configures
        // SDK root (and any future knobs) via `arkts { ... }` in
        // app/build.gradle.kts. Created eagerly so the extension is visible
        // before consumer code runs.
        val extension = app.extensions.create(
            EXTENSION_NAME,
            ArktsAndroidAppExtension::class.java,
        )

        val includedByName: Map<String, ResolvedModule> = holder.resolution.included
            .associateBy { it.gradleProjectName }

        val resolver = DependencyResolver(holder.packageConfig, holder.packageGraph)

        // Apply com.android.library to each included arktsx module. We use
        // beforeProject so the AGP plugin is applied during project
        // configuration (before evaluation) which is required for AGP.
        val includedGradlePaths = includedByName.keys.map { ":$it" }.toSet()
        app.gradle.beforeProject(object : Action<Project> {
            override fun execute(sub: Project) {
                if (sub.path in includedGradlePaths) {
                    applyAndroidLibrary(sub)
                    wireInternalDeps(sub, resolver, includedByName)
                }
            }
        })

        // Wire all included modules as dependencies of :app. Use
        // afterEvaluate to ensure AGP's `implementation` configuration exists.
        app.afterEvaluate {
            app.dependencies.apply {
                for (module in holder.resolution.included) {
                    add(JavaPlugin.IMPLEMENTATION_CONFIGURATION_NAME, app.project(":${module.gradleProjectName}"))
                }
            }
        }

        registerResourceBundling(app, holder, extension)

        app.logger.lifecycle(
            "[arkts.android.app] Wired {} arktsx module(s) into {}",
            holder.resolution.included.size,
            app.path,
        )
    }

    private fun applyAndroidLibrary(project: Project) {
        project.pluginManager.apply("com.android.library")
    }

    private fun wireInternalDeps(
        project: Project,
        resolver: DependencyResolver,
        includedByName: Map<String, ResolvedModule>,
    ) {
        // Map a gradle project path back to the package name; both use the
        // package name verbatim (e.g. ":arktsx.graphics").
        val packageName = project.path.removePrefix(":")
        val depNames = resolver.directDependencyNames(packageName)
        if (depNames.isEmpty()) return

        project.afterEvaluate {
            for (depName in depNames) {
                val depModule = includedByName[depName] ?: continue
                val depProject = project.findProject(":${depModule.gradleProjectName}")
                    ?: continue
                project.dependencies.add(
                    JavaPlugin.IMPLEMENTATION_CONFIGURATION_NAME,
                    depProject,
                )
            }
        }
    }

    /**
     * Registers the `bundleArktsResources` task on `:app` and wires it into
     * the AGP build:
     *  - `preBuild` depends on the bundle task, so resources are produced
     *    before AGP packages the APK.
     *  - The generated `assets/`, `res/`, and `jniLibs/` subdirectories are
     *    added as main source-set directories via AGP's `BaseExtension`.
     *
     * The task is a [BundleArktsResourcesTask] that invokes the SDK's
     * `bin/android-bundle-resources` script via injected [ExecOperations].
     * All validation (SDK root resolution, script existence) happens at
     * execution time, never at configuration time, so `./gradlew tasks`
     * works even without `ARKUI3_SDK_ROOT` set.
     *
     * SDK root resolution priority:
     *  1. `arkts { sdkRoot.set(...) }` in `app/build.gradle.kts`
     *  2. `ARKUI3_SDK_ROOT` environment variable
     *
     * Configuration is deferred via `pluginManager.withPlugin` so that
     * ordering between `arkts.android.app` and `com.android.application`
     * does not matter — whichever is applied first, the source-set wiring
     * runs once AGP is present.
     */
    private fun registerResourceBundling(
        app: Project,
        holder: ArktsResolutionHolder,
        extension: ArktsAndroidAppExtension,
    ) {
        val generatedDir = app.layout.buildDirectory.dir("generated/arkts-resources")
        // Resolution priority (all lazy — nothing is read until the task runs):
        //  1. DSL:   `arkts { sdkRoot.set(...) }` in app/build.gradle.kts
        //  2. File:  `arkts.sdk` in <rootProject>/local.properties
        //            (written by `arkui3 create`; gitignored; per-machine)
        //  3. Env:   `ARKUI3_SDK_ROOT` (CI / headless fallback)
        val sdkRootProvider = extension.sdkRoot
            .orElse(localPropertiesSdkRoot(app))
            .orElse(app.providers.environmentVariable(ENV_SDK_ROOT))
        
        if (!sdkRootProvider.isPresent) {
            throw GradleException(
                "ARKUI3 SDK root not configured. Set `arkts.sdk` in local.properties, " +
                    "`ARKUI3_SDK_ROOT` environment variable, or `arkts { sdkRoot.set(...) }` in app/build.gradle.kts."
            )
        }

        val bundleTask = app.tasks.register<BundleArktsResourcesTask>(TASK_BUNDLE_RESOURCES) {
            group = "arkts"
            description =
                "Invokes the ArkUI3 SDK's android-bundle-resources script to bundle ArkTS resources."
            sdkRoot.set(sdkRootProvider)
            projectRoot.set(holder.arktsProjectDir.absolutePath)
            outDir.set(generatedDir)
        }

        app.pluginManager.withPlugin("com.android.application") {
            wireGeneratedSourceSets(app, generatedDir)
            app.tasks.named("preBuild") { dependsOn(bundleTask) }
            app.logger.lifecycle(
                "[arkts.android.app] Resource bundling wired: {} → preBuild",
                TASK_BUNDLE_RESOURCES,
            )
        }
    }

    /**
     * Lazy provider that reads `arkts.sdk` from the consumer's root-project
     * `local.properties`. Returns `null` when the file or the key is absent,
     * so `orElse` chains fall through to the next resolution tier.
     */
    private fun localPropertiesSdkRoot(app: Project): Provider<String> =
        app.providers.provider {
            val localProps = app.rootProject.file("local.properties")
            if (!localProps.isFile) return@provider null
            val props = java.util.Properties()
            try {
                localProps.inputStream().use { props.load(it) }
            } catch (e: java.io.IOException) {
                return@provider null
            }
            props.getProperty("arkts.sdk")?.takeIf { it.isNotBlank() }?.let { app.rootProject.file(it).absolutePath }
        }

    /**
     * Adds `assets/`, `res/`, and `jniLibs/` under [generatedDir] as
     * additional main source-set directories on the consumer's `:app`.
     * Missing subdirectories are skipped — the bundle script is not required
     * to produce all three.
     *
     * Implementation note: AGP is a `compileOnly` dependency of this plugin
     * (so we don't pin a specific AGP version at runtime). As a result,
     * AGP classes are not on the plugin's runtime classloader — the class
     * literals `ApplicationExtension::class.java` / `BaseExtension::class.java`
     * throw `NoClassDefFoundError`. We therefore locate the `android`
     * extension by name and invoke `getSourceSets()` / `getByName("main")` /
     * `getAssets()` / `srcDir(...)` reflectively. This works in both
     * `android.newDsl=true` and `=false` modes since both expose the same
     * `getSourceSets()` API.
     */
    private fun wireGeneratedSourceSets(
        app: Project,
        generatedDir: Provider<Directory>,
    ) {
        app.afterEvaluate {
            val base = generatedDir.get().asFile
            val wired = wireSourceSetsReflectively(app, base)
            if (!wired) {
                app.logger.warn(
                    "[arkts.android.app] com.android.application applied but the `android` " +
                        "extension on {} does not expose source sets via the expected reflective " +
                        "API; skipping source-set wiring.",
                    app.path,
                )
            }
        }
    }

    private fun wireSourceSetsReflectively(app: Project, base: File): Boolean {
        val androidExt = app.extensions.findByName("android") ?: return false
        val sourceSets = try {
            androidExt.javaClass.getMethod("getSourceSets").invoke(androidExt)
        } catch (e: ReflectiveOperationException) {
            return false
        } ?: return false

        val main = try {
            sourceSets.javaClass.getMethod("getByName", String::class.java).invoke(sourceSets, "main")
        } catch (e: ReflectiveOperationException) {
            return false
        } ?: return false

        // For each of assets/res/jniLibs, find a no-arg getter (e.g. getAssets)
        // and call srcDir(File) on the returned DirectorySet. Skip any that
        // aren't present — the bundle script is not required to produce all three.
        return try {
            for (dirName in listOf("assets", "res", "jniLibs")) {
                val getterName = "get" + dirName.replaceFirstChar { it.uppercase() }
                val dirContainer = try {
                    main.javaClass.getMethod(getterName).invoke(main)
                } catch (e: NoSuchMethodException) {
                    continue
                } ?: continue
                // srcDir(Any) — pick the single-arg overload (any type).
                val srcDirMethod = dirContainer.javaClass.methods.firstOrNull {
                    it.name == "srcDir" && it.parameterTypes.size == 1
                } ?: continue
                srcDirMethod.invoke(dirContainer, File(base, dirName))
            }
            true
        } catch (e: ReflectiveOperationException) {
            false
        }
    }

    internal companion object {
        const val ID = "arkts.android.app"
        const val EXTENSION_NAME = "arkts"
        const val TASK_BUNDLE_RESOURCES = "bundleArktsResources"
        const val ENV_SDK_ROOT = "ARKUI3_SDK_ROOT"
    }
}

/**
 * DSL extension for the `arkts.android.app` plugin, exposed on the
 * consumer's `:app` project as `arkts { ... }`.
 *
 * Currently exposes a single option, [sdkRoot], which overrides the
 * `ARKUI3_SDK_ROOT` environment variable used to locate the ArkUI3 SDK
 * (and the `bin/android-bundle-resources` script under it).
 *
 * Resolution priority for the SDK root:
 *  1. `arkts { sdkRoot.set(...) }` in `app/build.gradle.kts` (highest)
 *  2. `ARKUI3_SDK_ROOT` environment variable (default)
 *
 * If neither is set, the `bundleArktsResources` task fails at execution
 * time with an actionable error message.
 *
 * Example:
 * ```
 * plugins {
 *     id("arkts.android.app")
 * }
 *
 * arkts {
 *     sdkRoot.set(file("../../sdk-dist").absolutePath)
 *     // or from a Gradle property:
 *     // sdkRoot.set(providers.gradleProperty("arkui3.sdkRoot"))
 * }
 * ```
 */
interface ArktsAndroidAppExtension {

    /**
     * Absolute path to the ArkUI3 SDK root directory (the one containing
     * `bin/android-bundle-resources`). When unset, the plugin falls back to
     * the `ARKUI3_SDK_ROOT` environment variable.
     */
    val sdkRoot: Property<String>
}
