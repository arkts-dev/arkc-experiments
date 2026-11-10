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

import * as path from "path";
import { HvigorPlugin, resolveArktsPaths, type Hvigor, type HvigorNode, OhosPluginId } from "./utils";
import { buildTargetFromEnv } from "./buildTarget";
import { discoverProject } from "./projectDiscovery";
import { resolveDependencies } from "./dependencyResolver";

/**
 * Project-time hvigor plugin. Applied in the consumer's entry module
 * `hvigorfile.ts` via
 * `require('../arkts').arktsPlugin({ hvigor, ohosPluginId })`.
 *
 * Walks the same dependency tree as `configureArkts()` (settings-time),
 * and for each dependency that ships a `platforms/ohos` module, adds it
 * to the hap module's `dependencies` map via the OHOS plugin context:
 *
 *   rootNodeContext.getDependenciesOpt()[<ohName>] =
 *       "file:" + path.relative(currentNode.getNodePath(), <platformDir>)
 *   rootNodeContext.setDependenciesOpt(dependenciesInfo)
 */
export function arktsPlugin(hvigor: Hvigor): HvigorPlugin {
    return {
        pluginId: "arktsPlugin",
        apply(currentNode: HvigorNode): void {
            const rootNodeContext = currentNode.getContext(OhosPluginId.OHOS_HAP_PLUGIN);
            if (!rootNodeContext) {
                return;
            }

            const { projectRoot } = resolveArktsPaths(hvigor);
            const layout = discoverProject(projectRoot);
            const buildTarget = buildTargetFromEnv(process.env);
            const resolution = resolveDependencies(
                layout.packageConfig,
                layout.packageGraph,
                layout.manifest.name,
                buildTarget.includesDevDependencies,
            );

            const dependenciesInfo = rootNodeContext.getDependenciesOpt();
            const currentNodePath = currentNode.getNodePath();
            const registered = new Set<string>();
            for (const module of resolution.included) {
                const canonical = path.resolve(module.platformDir);
                if (registered.has(canonical)) continue;
                registered.add(canonical);

                const rel = path.relative(currentNodePath, module.platformDir);
                dependenciesInfo[module.ohName] = `file:${rel}`;
            }
            rootNodeContext.setDependenciesOpt(dependenciesInfo);
        },
    };
}
