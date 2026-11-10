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

/**
 * ArkTS workspace metadata (`.arkts_tool`): project discovery and the
 * dependency walk shared by the platform generators. The layout and
 * `workspace_ref.json` semantics mirror
 * `arktsx/sdk/ohos-plugin/src/projectDiscovery.ts` (itself a port of the
 * android-plugin Kotlin implementation).
 */

import * as fs from "fs";
import * as path from "path";
import * as yaml from "js-yaml";

export interface PlatformDependencies {
  dependencies?: string[];
  devDependencies?: string[];
}

export interface PackageGraphEntry {
  name: string;
  dependencies?: string[];
  devDependencies?: string[];
  platformDependencies?: Record<string, PlatformDependencies>;
}

export interface PackageGraph {
  configVersion?: number;
  roots?: string[];
  packages: PackageGraphEntry[];
}

export interface PackageConfigEntry {
  name: string;
  rootUri: string;
}

export interface PackageConfig {
  configVersion?: number;
  packages: PackageConfigEntry[];
}

interface WorkspaceRef {
  workspaceRoot: string;
}

export interface ArktsProject {
  /** The ArkTS project root (parent of `.arkts_tool` and `arkts.yml`). */
  projectDir: string;
  /** Directory containing the authoritative `package_config.json`/`package_graph.json`. */
  arktsToolDir: string;
  /** `name` from the project's arkts.yml. */
  name: string;
  packageConfig: PackageConfig;
  packageGraph: PackageGraph;
}

/** Read and parse the project's `arkts.yml` name. */
function readProjectName(projectDir: string): string {
  const file = path.join(projectDir, "arkts.yml");
  if (!fs.existsSync(file)) {
    throw new Error(`arkts.yml not found at ${file}`);
  }
  const loaded = yaml.load(fs.readFileSync(file, "utf-8")) as Record<string, unknown> | null;
  const name = loaded?.["name"];
  if (typeof name !== "string" || name.length === 0) {
    throw new Error(`arkts.yml at ${file} has no 'name' field`);
  }
  return name;
}

function readJson<T>(file: string): T {
  if (!fs.existsSync(file)) {
    throw new Error(`${path.basename(file)} not found at ${file}`);
  }
  try {
    return JSON.parse(fs.readFileSync(file, "utf-8")) as T;
  } catch (e: unknown) {
    const reason = e instanceof Error ? e.message : String(e);
    throw new Error(`Cannot parse ${file}: ${reason}`);
  }
}

/**
 * Locate and parse the project metadata. Workspace members point at the
 * workspace root's `.arkts_tool` through `workspace_ref.json`.
 */
export function discoverArktsProject(projectDir: string): ArktsProject {
  if (!fs.existsSync(projectDir) || !fs.statSync(projectDir).isDirectory()) {
    throw new Error(`Project directory does not exist: ${projectDir}`);
  }

  const name = readProjectName(projectDir);
  const projectArktsTool = path.join(projectDir, ".arkts_tool");
  if (!fs.existsSync(projectArktsTool) || !fs.statSync(projectArktsTool).isDirectory()) {
    throw new Error(
      `Project '${name}' has no .arkts_tool directory at ${projectArktsTool}. ` +
        `Run 'arkts apm install' or 'arkts build' first.`,
    );
  }

  const workspaceRefFile = path.join(projectArktsTool, "workspace_ref.json");
  let arktsToolDir = projectArktsTool;
  if (fs.existsSync(workspaceRefFile)) {
    const ref = readJson<WorkspaceRef>(workspaceRefFile);
    const workspaceRoot = path.resolve(projectArktsTool, ref.workspaceRoot);
    const candidate = path.join(workspaceRoot, ".arkts_tool");
    if (!fs.existsSync(path.join(candidate, "package_graph.json"))) {
      throw new Error(
        `workspace_ref.json points to '${workspaceRoot}' whose .arkts_tool has no package_graph.json`,
      );
    }
    arktsToolDir = candidate;
  }

  return {
    projectDir,
    arktsToolDir,
    name,
    packageConfig: readJson<PackageConfig>(path.join(arktsToolDir, "package_config.json")),
    packageGraph: readJson<PackageGraph>(path.join(arktsToolDir, "package_graph.json")),
  };
}

/** Convert a `rootUri` (file:// URL, or plain path) into a filesystem path. */
export function rootUriToPath(rootUri: string): string {
  try {
    const url = new URL(rootUri);
    if (url.protocol.toLowerCase() === "file:") {
      return decodeURIComponent(url.pathname);
    }
    return rootUri;
  } catch {
    return rootUri;
  }
}

/** Map of package name → on-disk root directory. */
export function packageRoots(project: ArktsProject): Map<string, string> {
  return new Map(project.packageConfig.packages.map((p) => [p.name, rootUriToPath(p.rootUri)]));
}

/**
 * Walk the dependency graph from `rootName`, breadth-first, including regular
 * dependencies plus the platform slice's dependencies (and the root's
 * devDependencies, mirroring the android-plugin resolver). Unknown packages
 * are skipped; cycles are broken by the visited set.
 */
export function collectPackageClosure(
  graph: PackageGraph,
  rootName: string,
  platform?: string,
): PackageGraphEntry[] {
  const byName = new Map(graph.packages.map((entry) => [entry.name, entry]));
  if (!byName.has(rootName)) {
    const available = [...byName.keys()].sort().join(", ");
    throw new Error(
      `Project '${rootName}' is not present in package_graph.json. Available packages: ${available}`,
    );
  }

  const result: PackageGraphEntry[] = [];
  const visited = new Set<string>();
  const queue: Array<{ name: string; includeDevDependencies: boolean }> = [
    { name: rootName, includeDevDependencies: true },
  ];

  while (queue.length > 0) {
    const current = queue.shift()!;
    if (visited.has(current.name)) continue;
    visited.add(current.name);

    const entry = byName.get(current.name);
    if (entry === undefined) continue;
    result.push(entry);

    const platformDeps = platform === undefined ? undefined : entry.platformDependencies?.[platform];
    const dependencies = [...(entry.dependencies ?? []), ...(platformDeps?.dependencies ?? [])];
    for (const dependency of dependencies) {
      queue.push({ name: dependency, includeDevDependencies: false });
    }
    if (current.includeDevDependencies) {
      const devDependencies = [...(entry.devDependencies ?? []), ...(platformDeps?.devDependencies ?? [])];
      for (const dependency of devDependencies) {
        queue.push({ name: dependency, includeDevDependencies: false });
      }
    }
  }

  return result;
}
