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
import { rootUriToFile, readOhPackageName } from "./projectDiscovery";
import type {
    PackageConfig,
    PackageGraph,
    PackageGraphEntry,
} from "./types";

/**
 * A package included in the OHOS build. `packageName` is the ArkTS
 * graph identity (e.g. `arktsx.ui`). `ohName` is the hvigor module name
 * taken from the dependency's `platforms/ohos/oh-package.json5` `name`
 * field (e.g. `arktsxcomponent`). `platformDir` is the resolved
 * `<depRoot>/platforms/ohos` directory.
 */
export interface ResolvedModule {
    packageName: string;
    depRootDir: string;
    platformDir: string;
    ohName: string;
}

/**
 * A package referenced by the graph but lacking a `platforms/ohos`
 * directory. Recorded so callers can avoid wiring it as a hvigor
 * subproject.
 */
export interface SkippedPackage {
    packageName: string;
    reason: string;
}

/**
 * Result of walking the package_graph for the current project.
 */
export interface ResolutionResult {
    /** Modules with a `platforms/ohos` directory, included as subprojects. */
    included: ResolvedModule[];
    /** Packages without `platforms/ohos`; not included as subprojects. */
    skipped: SkippedPackage[];
}

/**
 * Walks the package_graph transitively from `rootPackageName`,
 * collecting every package that has a `platforms/ohos` directory.
 *
 * Rules (mirror the android-plugin's `DependencyResolver`):
 *  - Walk `dependencies` + `platformDependencies.ohos.dependencies`
 *    for every visited package.
 *  - `devDependencies` of the root package are included iff
 *    `includeRootDevDependencies` is true (i.e. when
 *    `ARKTS_BUILD_TARGET != "lib"`); transitive packages'
 *    devDependencies are never included.
 *  - Cycles are handled via a visited set.
 *  - rootUri missing from package_config.json is a hard error.
 *  - Packages without `platforms/ohos` are recorded as skipped.
 */
export function resolveDependencies(
    packageConfig: PackageConfig,
    packageGraph: PackageGraph,
    rootPackageName: string,
    includeRootDevDependencies: boolean,
): ResolutionResult {
    const entriesByName = new Map<string, PackageGraphEntry>();
    for (const entry of packageGraph.packages) entriesByName.set(entry.name, entry);
    if (!entriesByName.has(rootPackageName)) {
        const available = Array.from(entriesByName.keys()).sort().join(", ");
        throw new Error(
            `Project name '${rootPackageName}' (from arkts.yml) not found in ` +
                `package_graph.json. Available packages: ${available}`
        );
    }

    const rootUriByName = new Map<string, string>();
    for (const pkg of packageConfig.packages) rootUriByName.set(pkg.name, pkg.rootUri);

    const included = new Map<string, ResolvedModule>();
    const skipped = new Map<string, SkippedPackage>();
    const visited = new Set<string>();

    interface VisitedPackage {
        name: string;
        includeDevDependencies: boolean;
    }
    const queue: VisitedPackage[] = [
        { name: rootPackageName, includeDevDependencies: includeRootDevDependencies },
    ];

    while (queue.length > 0) {
        const current = queue.shift()!;
        if (visited.has(current.name)) continue;
        visited.add(current.name);

        const entry = entriesByName.get(current.name)!;
        const depNames: string[] = [];
        const deps = entry.dependencies ?? [];
        depNames.push(...deps);
        const ohosPlatform = entry.platformDependencies?.["ohos"];
        if (ohosPlatform?.dependencies) {
            depNames.push(...ohosPlatform.dependencies);
        }
        if (current.includeDevDependencies) {
            const dev = entry.devDependencies ?? [];
            depNames.push(...dev);
            if (ohosPlatform?.devDependencies) {
                depNames.push(...ohosPlatform.devDependencies);
            }
        }

        for (const depName of depNames) {
            const depEntry = entriesByName.get(depName);
            if (depEntry === undefined) {
                if (!skipped.has(depName)) {
                    skipped.set(
                        depName,
                        { packageName: depName, reason: "not present in package_graph.json" },
                    );
                }
                continue;
            }
            classify(depEntry, rootUriByName, included, skipped);
            // Transitive packages never contribute devDependencies.
            queue.push({ name: depName, includeDevDependencies: false });
        }
    }

    return {
        included: Array.from(included.values()),
        skipped: Array.from(skipped.values()),
    };
}

function classify(
    entry: PackageGraphEntry,
    rootUriByName: Map<string, string>,
    included: Map<string, ResolvedModule>,
    skipped: Map<string, SkippedPackage>,
): void {
    if (included.has(entry.name) || skipped.has(entry.name)) return;

    const rootUri = rootUriByName.get(entry.name);
    if (rootUri === undefined) {
        throw new Error(
            `Package '${entry.name}' is listed in package_graph.json but has no ` +
                `rootUri in package_config.json.`
        );
    }

    const rootDir = path.resolve(rootUriToFile(rootUri));
    const platformDir = path.join(rootDir, "platforms", "ohos");
    if (!fs.existsSync(platformDir) || !fs.statSync(platformDir).isDirectory()) {
        skipped.set(entry.name, {
            packageName: entry.name,
            reason: `no platforms/ohos directory at ${platformDir}`,
        });
        return;
    }
    if (isApplicationRoot(platformDir)) {
        skipped.set(entry.name, {
            packageName: entry.name,
            reason: `platforms/ohos directory at ${platformDir} is an application root, not a consumable module`,
        });
        return;
    }
    const ohName = readOhPackageName(platformDir);
    included.set(entry.name, {
        packageName: entry.name,
        depRootDir: rootDir,
        platformDir,
        ohName,
    });
}

/**
 * Detects an application root among the dependency's `platforms/ohos`
 * directories. An application wires `appTasks` as its hvigorfile system
 * plugin; such a node can only ever be a hvigor root project. Registering
 * it as a submodule of a consumer app crashes hvigor during module
 * evaluation ("this.project.getSubModules is not a function", error code
 * 00308018), because `appTasks` builds a project model over the node.
 *
 * Library packages may ship an application scaffold for their own demo
 * purposes (e.g. `arktsx.gaze`); consumers must link their code via the
 * ArkTS package graph, not as an hvigor module.
 */
function isApplicationRoot(platformDir: string): boolean {
    const hvigorfile = path.join(platformDir, "hvigorfile.ts");
    if (!fs.existsSync(hvigorfile) || !fs.statSync(hvigorfile).isFile()) {
        return false;
    }
    const source = fs.readFileSync(hvigorfile, "utf8");
    return source.includes("appTasks") || source.includes("legacyAppTasks");
}

/**
 * Returns the direct dependency package names of `packageName` as
 * listed in the graph (regular deps + ohos platform deps). Used by
 * callers that need to wire inter-module relationships without doing
 * a full traversal.
 */
export function directDependencyNames(
    packageGraph: PackageGraph,
    packageName: string,
): string[] {
    const entry = packageGraph.packages.find((p) => p.name === packageName);
    if (!entry) return [];
    const result: string[] = [];
    result.push(...(entry.dependencies ?? []));
    const ohosPlatform = entry.platformDependencies?.["ohos"];
    if (ohosPlatform?.dependencies) {
        result.push(...ohosPlatform.dependencies);
    }
    return result;
}
