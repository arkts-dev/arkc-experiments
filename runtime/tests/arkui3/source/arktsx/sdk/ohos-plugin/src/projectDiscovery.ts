/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

import * as fs from "fs";
import * as path from "path";
import * as YAML from "js-yaml";
import JSON5 from "json5";
import {
    type ArktsManifest,
    type PackageConfig,
    type PackageGraph,
    type WorkspaceRef,
} from "./types";

/**
 * Result of discovering the ArkTS project layout. Always points at the
 * authoritative `.arkts_tool` directory: either the project's own
 * (standalone project) or the workspace root's (when the project is a
 * workspace member). TypeScript port of `ProjectDiscovery.kt`.
 */
export interface ProjectLayout {
    /** The ArkTS project root (parent of `.arkts_tool` and `arkts.yml`). */
    projectDir: string;
    /** Directory that contains `package_config.json` and `package_graph.json`. */
    arktsToolDir: string;
    /** Parsed `arkts.yml` of the project. */
    manifest: ArktsManifest;
    /** Parsed `package_config.json`. */
    packageConfig: PackageConfig;
    /** Parsed `package_graph.json`. */
    packageGraph: PackageGraph;
}

/**
 * Locates and parses all ArkTS metadata files needed by the plugin.
 *
 * Algorithm (mirrors `ProjectDiscovery.resolve` in the android-plugin):
 *  1. Read `name` from `projectDir/arkts.yml`
 *  2. If `projectDir/.arkts_tool/workspace_ref.json` exists: resolve
 *     `workspaceRoot` (relative to that `.arkts_tool` dir) and read the
 *     graph/config from `<workspaceRoot>/.arkts_tool/`
 *  3. Otherwise read from `projectDir/.arkts_tool/`
 */
export function discoverProject(projectDir: string): ProjectLayout {
    if (!fs.existsSync(projectDir) || !fs.statSync(projectDir).isDirectory()) {
        throw new Error(`Resolved project dir does not exist: ${projectDir}`);
    }

    const manifest = readManifest(projectDir);
    const projectArktsTool = path.join(projectDir, ".arkts_tool");
    if (!fs.existsSync(projectArktsTool) || !fs.statSync(projectArktsTool).isDirectory()) {
        throw new Error(
            `Project '${manifest.name}' has no .arkts_tool directory at ` +
                `${projectArktsTool}. Run the ArkTS tool to generate metadata first.`
        );
    }

    const workspaceRefFile = path.join(projectArktsTool, "workspace_ref.json");
    let arktsToolDir: string;
    if (fs.existsSync(workspaceRefFile) && fs.statSync(workspaceRefFile).isFile()) {
        const ref = parseJsonFile<WorkspaceRef>(workspaceRefFile);
        const workspaceRoot = path.resolve(projectArktsTool, ref.workspaceRoot);
        if (!fs.existsSync(workspaceRoot) || !fs.statSync(workspaceRoot).isDirectory()) {
            throw new Error(
                `workspace_ref.json points to '${workspaceRoot}' which does not exist. ` +
                    `(workspaceRoot="${ref.workspaceRoot}" resolved relative to ` +
                    `${projectArktsTool})`
            );
        }
        const candidate = path.join(workspaceRoot, ".arkts_tool");
        if (!fs.existsSync(candidate) || !fs.statSync(candidate).isDirectory()) {
            throw new Error(
                `Workspace root ${workspaceRoot} has no .arkts_tool directory ` +
                    `(expected at ${candidate}).`
            );
        }
        arktsToolDir = candidate;
    } else {
        arktsToolDir = projectArktsTool;
    }

    const packageConfig = readPackageConfig(arktsToolDir);
    const packageGraph = readPackageGraph(arktsToolDir);

    return {
        projectDir,
        arktsToolDir,
        manifest,
        packageConfig,
        packageGraph,
    };
}

function readManifest(projectDir: string): ArktsManifest {
    const file = path.join(projectDir, "arkts.yml");
    if (!fs.existsSync(file) || !fs.statSync(file).isFile()) {
        throw new Error(`arkts.yml not found at ${file}. Cannot determine project name.`);
    }
    try {
        const loaded = YAML.load(fs.readFileSync(file, "utf8")) as Record<string, unknown> | null;
        const name = loaded?.["name"];
        if (typeof name !== "string") {
            throw new Error(`arkts.yml at ${file} has no 'name' field.`);
        }
        return { name };
    } catch (e) {
        if (e instanceof Error && e.message.includes("'name' field")) throw e;
        throw new Error(`Failed to parse arkts.yml at ${file}: ${(e as Error).message}`);
    }
}

function readPackageConfig(arktsToolDir: string): PackageConfig {
    const file = path.join(arktsToolDir, "package_config.json");
    if (!fs.existsSync(file) || !fs.statSync(file).isFile()) {
        throw new Error(`package_config.json not found at ${file}.`);
    }
    return parseJsonFile<PackageConfig>(file);
}

function readPackageGraph(arktsToolDir: string): PackageGraph {
    const file = path.join(arktsToolDir, "package_graph.json");
    if (!fs.existsSync(file) || !fs.statSync(file).isFile()) {
        throw new Error(`package_graph.json not found at ${file}.`);
    }
    return parseJsonFile<PackageGraph>(file);
}

function parseJsonFile<T>(file: string): T {
    let text: string;
    try {
        text = fs.readFileSync(file, "utf8");
    } catch (e) {
        throw new Error(`Cannot read ${file}: ${(e as Error).message}`);
    }
    try {
        return JSON5.parse(text) as T;
    } catch (e) {
        throw new Error(`Cannot parse ${file}: ${(e as Error).message}`);
    }
}

/**
 * Converts a `rootUri` entry from package_config.json (a `file://` URL)
 * into a canonical filesystem path. Falls back to treating the value
 * as a plain path if it is not a valid URI.
 */
export function rootUriToFile(rootUri: string): string {
    try {
        const u = new URL(rootUri);
        if (u.protocol.toLowerCase() === "file:") {
            return u.pathname;
        }
        return rootUri;
    } catch {
        return rootUri;
    }
}

/**
 * Read the `name` field of an `oh-package.json5` file. Returns the raw
 * string or throws if the file is missing/unparseable.
 */
export function readOhPackageName(platformDir: string): string {
    const file = path.join(platformDir, "oh-package.json5");
    if (!fs.existsSync(file) || !fs.statSync(file).isFile()) {
        throw new Error(`oh-package.json5 not found at ${file}.`);
    }
    let parsed: { name?: unknown };
    try {
        parsed = JSON5.parse(fs.readFileSync(file, "utf8")) as { name?: unknown };
    } catch (e) {
        throw new Error(`Cannot parse ${file}: ${(e as Error).message}`);
    }
    if (typeof parsed.name !== "string" || parsed.name.length === 0) {
        throw new Error(`oh-package.json5 at ${file} has no 'name' field.`);
    }
    return parsed.name;
}
