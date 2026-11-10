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
import { resolveArktsPaths, type Hvigor } from "./utils";
import { buildTargetFromEnv } from "./buildTarget";
import { discoverProject } from "./projectDiscovery";
import { resolveDependencies } from "./dependencyResolver";

/**
 * Settings-time entry point. Invoked from the consumer's
 * `hvigorconfig.ts` via `require('./arkts').configureArkts(hvigor)`.
 *
 * Walks the ArkTS package_graph for the project whose `platforms/ohos`
 * directory is the current hvigor root, and registers every dependency
 * that ships a `platforms/ohos` module with
 * `hvigor.getHvigorConfig().includeNode`.
 *
 * For each such dependency `dep`:
 *   arg1 = the `name` field of `<dep>/platforms/ohos/oh-package.json5`
 *   arg2 = path of `<dep>/platforms/ohos`, relative to the OHOS root
 *
 * The `hvigor` instance MUST be supplied by the caller. It is the
 * singleton owned by the consumer's hvigor runtime; importing it as a
 * value from `@ohos/hvigor` is not permitted because the resolved
 * module would be a different copy than the one driving the build.
 */
export function configureArkts(hvigor: Hvigor): void {
    const { ohosRoot, projectRoot } = resolveArktsPaths(hvigor);
    const layout = discoverProject(projectRoot);
    const buildTarget = buildTargetFromEnv(process.env);
    const resolution = resolveDependencies(
        layout.packageConfig,
        layout.packageGraph,
        layout.manifest.name,
        buildTarget.includesDevDependencies,
    );

    const registered = new Set<string>();
    for (const module of resolution.included) {
        const canonical = path.resolve(module.platformDir);
        if (registered.has(canonical)) continue;
        registered.add(canonical);

        const modulePath = path.relative(ohosRoot, module.platformDir);
        hvigor.getHvigorConfig().includeNode(module.ohName, modulePath);
    }
}
