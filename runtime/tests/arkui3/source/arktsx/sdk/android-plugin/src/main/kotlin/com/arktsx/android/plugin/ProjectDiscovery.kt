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

import com.arkts.android.plugin.model.ArktsManifest
import com.arkts.android.plugin.model.PackageConfig
import com.arkts.android.plugin.model.PackageGraph
import com.arkts.android.plugin.model.WorkspaceRef
import com.arkts.android.plugin.model.lenientJson
import kotlinx.serialization.json.Json
import org.gradle.api.GradleException
import org.yaml.snakeyaml.Yaml
import java.io.File
import java.net.URI
import java.nio.file.Path
import kotlin.io.path.isDirectory
import kotlin.io.path.readText

/**
 * Result of discovering the ArkTS project layout. Always points at the
 * authoritative `.arkts_tool` directory: either the project's own (standalone
 * project) or the workspace root's (when the project is a workspace member).
 */
internal data class ProjectLayout(
    /** The ArkTS project root (parent of `.arkts_tool` and `arkts.yml`). */
    val projectDir: File,
    /** Directory that contains `package_config.json` and `package_graph.json`. */
    val arktsToolDir: File,
    /** Parsed `arkts.yml` of the project. */
    val manifest: ArktsManifest,
    /** Parsed `package_config.json`. */
    val packageConfig: PackageConfig,
    /** Parsed `package_graph.json`. */
    val packageGraph: PackageGraph,
)

/**
 * Locates and parses all ArkTS metadata files needed by the plugin. The
 * consumer's `settingsDir` is `platforms/android/`; the ArkTS project is
 * assumed to live two levels up.
 *
 * Algorithm:
 *  1. `projectDir = settingsDir.parent.parent`
 *  2. Read `name` from `projectDir/arkts.yml`
 *  3. If `projectDir/.arkts_tool/workspace_ref.json` exists: resolve
 *     `workspaceRoot` (relative to that `.arkts_tool` dir) and read the
 *     graph/config from `<workspaceRoot>/.arkts_tool/`
 *  4. Otherwise read from `projectDir/.arkts_tool/`
 */
internal object ProjectDiscovery {

    fun resolve(settingsDir: File): ProjectLayout {
        val projectDir = settingsDir.parentFile?.parentFile
            ?: fail("Cannot compute project dir from settings dir: ${settingsDir.absolutePath}")

        if (!projectDir.isDirectory) {
            fail("Resolved project dir does not exist: ${projectDir.absolutePath}")
        }

        val manifest = readManifest(projectDir)
        val projectArktsTool = File(projectDir, ".arkts_tool")
        if (!projectArktsTool.isDirectory) {
            fail(
                "Project '${manifest.name}' has no .arkts_tool directory at " +
                    "${projectArktsTool.absolutePath}. Run the ArkTS tool to generate metadata first."
            )
        }

        val workspaceRefFile = File(projectArktsTool, "workspace_ref.json")
        val arktsToolDir: File = if (workspaceRefFile.isFile) {
            val ref = readJson(workspaceRefFile.toPath()) { json, text ->
                json.decodeFromString(WorkspaceRef.serializer(), text)
            }
            val workspaceRoot = File(projectArktsTool, ref.workspaceRoot).canonicalFile
            if (!workspaceRoot.isDirectory) {
                fail(
                    "workspace_ref.json points to '$workspaceRoot' which does not exist. " +
                        "(workspaceRoot=\"${ref.workspaceRoot}\" resolved relative to " +
                        "${projectArktsTool.absolutePath})"
                )
            }
            val candidate = File(workspaceRoot, ".arkts_tool")
            if (!candidate.isDirectory) {
                fail(
                    "Workspace root ${workspaceRoot.absolutePath} has no .arkts_tool directory " +
                        "(expected at ${candidate.absolutePath})."
                )
            }
            candidate
        } else {
            projectArktsTool
        }

        val packageConfig = readPackageConfig(arktsToolDir)
        val packageGraph = readPackageGraph(arktsToolDir)

        return ProjectLayout(
            projectDir = projectDir,
            arktsToolDir = arktsToolDir,
            manifest = manifest,
            packageConfig = packageConfig,
            packageGraph = packageGraph,
        )
    }

    private fun readManifest(projectDir: File): ArktsManifest {
        val file = File(projectDir, "arkts.yml")
        if (!file.isFile) {
            fail("arkts.yml not found at ${file.absolutePath}. Cannot determine project name.")
        }
        return runCatching {
            val loaded = Yaml().load<Map<String, Any?>>(file.readText())
            val name = loaded["name"] as? String
                ?: fail("arkts.yml at ${file.absolutePath} has no 'name' field.")
            ArktsManifest(name = name)
        }.getOrElse { e ->
            if (e is GradleException) throw e
            fail("Failed to parse arkts.yml at ${file.absolutePath}: ${e.message}", e)
        }
    }

    private fun readPackageConfig(arktsToolDir: File): PackageConfig {
        val file = File(arktsToolDir, "package_config.json")
        if (!file.isFile) {
            fail("package_config.json not found at ${file.absolutePath}.")
        }
        return readJson(file.toPath()) { json, text ->
            json.decodeFromString(PackageConfig.serializer(), text)
        }
    }

    private fun readPackageGraph(arktsToolDir: File): PackageGraph {
        val file = File(arktsToolDir, "package_graph.json")
        if (!file.isFile) {
            fail("package_graph.json not found at ${file.absolutePath}.")
        }
        return readJson(file.toPath()) { json, text ->
            json.decodeFromString(PackageGraph.serializer(), text)
        }
    }

    private inline fun <T> readJson(path: Path, block: (Json, String) -> T): T {
        val text = runCatching { path.readText() }.getOrElse { e ->
            fail("Cannot read ${path}: ${e.message}", e)
        }
        return runCatching { block(lenientJson, text) }.getOrElse { e ->
            fail("Cannot parse ${path}: ${e.message}", e)
        }
    }

    /**
     * Converts a `rootUri` entry from package_config.json (a `file://` URL)
     * into a canonical [File]. Falls back to treating the value as a plain
     * path if it is not a valid URI.
     */
    internal fun rootUriToFile(rootUri: String): File {
        return runCatching {
            val uri = URI(rootUri)
            if (uri.scheme.equals("file", ignoreCase = true)) {
                File(uri)
            } else {
                File(rootUri)
            }
        }.getOrElse { File(rootUri) }
    }

    internal fun fail(message: String, cause: Throwable? = null): Nothing {
        if (cause != null) throw GradleException(message, cause) else throw GradleException(message)
    }
}
