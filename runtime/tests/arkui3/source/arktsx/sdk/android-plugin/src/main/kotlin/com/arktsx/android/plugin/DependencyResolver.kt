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

import com.arkts.android.plugin.model.PackageConfig
import com.arkts.android.plugin.model.PackageGraph
import com.arkts.android.plugin.model.PackageGraphEntry
import org.gradle.api.GradleException
import java.io.File

/**
 * A package included in the Android build. [gradleProjectName] is the name
 * used with Gradle's `include(...)`; [platformDir] is the resolved
 * `<rootUri>/platforms/android` directory that contains the Gradle module.
 */
internal data class ResolvedModule(
    val packageName: String,
    val gradleProjectName: String,
    val platformDir: File,
)

/**
 * A package referenced by the graph but lacking a `platforms/android`
 * directory. The plugin records these so it can avoid trying to wire them
 * as Gradle project dependencies.
 */
internal data class SkippedPackage(
    val packageName: String,
    val reason: String,
)

/**
 * Result of walking the package_graph for the current project.
 */
internal data class ResolutionResult(
    /** Modules with a `platforms/android` directory, included as subprojects. */
    val included: List<ResolvedModule>,
    /** Packages without `platforms/android`; not included as subprojects. */
    val skipped: List<SkippedPackage>,
)

/**
 * Walks the package_graph transitively from [rootPackageName], collecting
 * every package that has a `platforms/android` directory.
 *
 * Rules per the agreed design:
 *  - Walk `dependencies` + `platformDependencies.android.dependencies` for
 *    every visited package.
 *  - `devDependencies` of the root package are included iff
 *    `includeRootDevDependencies` is true (i.e. when ARKTS_BUILD_TARGET !=
 *    `"lib"`); transitive packages' devDependencies are never included.
 *  - Cycles are handled via a visited set.
 *  - rootUri missing from package_config.json is a hard error.
 *  - Packages without `platforms/android` are recorded as skipped.
 */
internal class DependencyResolver(
    private val packageConfig: PackageConfig,
    private val packageGraph: PackageGraph,
) {

    fun resolve(
        rootPackageName: String,
        includeRootDevDependencies: Boolean,
    ): ResolutionResult {
        val entriesByName: Map<String, PackageGraphEntry> = packageGraph.packages
            .associateBy { it.name }
            .also { map ->
                if (rootPackageName !in map) {
                    throw GradleException(
                        "Project name '$rootPackageName' (from arkts.yml) not found in " +
                            "package_graph.json. Available packages: " +
                            map.keys.sorted().joinToString(", ")
                    )
                }
            }

        val rootUriByName: Map<String, String> = packageConfig.packages
            .associate { it.name to it.rootUri }

        val included = linkedMapOf<String, ResolvedModule>()
        val skipped = linkedMapOf<String, SkippedPackage>()
        val visited = HashSet<String>()
        val queue = ArrayDeque<VisitedPackage>()

        // Seed with the root package. Its devDependencies are included only
        // for the root and only when the caller asked for them (test target).
        queue.addLast(
            VisitedPackage(
                name = rootPackageName,
                includeDevDependencies = includeRootDevDependencies,
            )
        )

        while (queue.isNotEmpty()) {
            val current = queue.removeFirst()
            if (!visited.add(current.name)) continue

            val entry = entriesByName.getValue(current.name)
            val depNames = buildList {
                addAll(entry.dependencies)
                entry.platformDependencies["android"]?.dependencies?.let { addAll(it) }
                if (current.includeDevDependencies) {
                    addAll(entry.devDependencies)
                    entry.platformDependencies["android"]?.devDependencies?.let { addAll(it) }
                }
            }

            for (depName in depNames) {
                val depEntry = entriesByName[depName]
                if (depEntry == null) {
                    // Unknown dependency: skip from gradle but keep going.
                    skipped.putIfAbsent(
                        depName,
                        SkippedPackage(depName, "not present in package_graph.json"),
                    )
                    continue
                }
                classify(depEntry, rootUriByName, included, skipped)
                // Transitive packages never contribute devDependencies.
                queue.addLast(VisitedPackage(depName, includeDevDependencies = false))
            }
        }

        return ResolutionResult(
            included = included.values.toList(),
            skipped = skipped.values.toList(),
        )
    }

    private fun classify(
        entry: PackageGraphEntry,
        rootUriByName: Map<String, String>,
        included: LinkedHashMap<String, ResolvedModule>,
        skipped: LinkedHashMap<String, SkippedPackage>,
    ) {
        if (included.containsKey(entry.name) || skipped.containsKey(entry.name)) return

        val rootUri = rootUriByName[entry.name]
            ?: throw GradleException(
                "Package '${entry.name}' is listed in package_graph.json but has no " +
                    "rootUri in package_config.json."
            )

        val rootDir = ProjectDiscovery.rootUriToFile(rootUri)
        val platformDir = File(rootDir, "platforms/android")
        if (!platformDir.isDirectory) {
            skipped[entry.name] = SkippedPackage(
                packageName = entry.name,
                reason = "no platforms/android directory at ${platformDir.absolutePath}",
            )
            return
        }
        if (!File(platformDir, "build.gradle.kts").isFile &&
            !File(platformDir, "build.gradle").isFile
        ) {
            skipped[entry.name] = SkippedPackage(
                packageName = entry.name,
                reason = "platforms/android at ${platformDir.absolutePath} has no build.gradle.kts",
            )
            return
        }
        included[entry.name] = ResolvedModule(
            packageName = entry.name,
            gradleProjectName = entry.name,
            platformDir = platformDir,
        )
    }

    private data class VisitedPackage(
        val name: String,
        val includeDevDependencies: Boolean,
    )

    /**
     * Returns the direct dependency package names of [packageName] as listed
     * in the graph, for use by the project plugin when wiring inter-module
     * Gradle dependencies. Includes regular deps + android platform deps.
     */
    fun directDependencyNames(packageName: String): List<String> {
        val entry = packageGraph.packages.firstOrNull { it.name == packageName }
            ?: return emptyList()
        return buildList {
            addAll(entry.dependencies)
            entry.platformDependencies["android"]?.dependencies?.let { addAll(it) }
        }
    }
}
