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

import { join } from "path";

/**
 * Type alias for the runtime `hvigor` singleton. Only the type is
 * imported — never the value — because at build time `@ohos/hvigor`
 * resolves to a different copy than the one the consumer's hvigor
 * runtime uses. The authoritative instance is injected by the caller
 * (see `configureArkts()` and `arktsPlugin()`).
 */
export interface Hvigor {
    getHvigorConfig(): HvigorConfig;
}

export interface HvigorConfig {
    getRootNodeDescriptor(): HvigorNodeDescriptor;
    includeNode(name: string, relativePath: string): void;
}

export interface HvigorNodeDescriptor {
    srcPath: string;
}

export interface HvigorNode {
    getContext(pluginId: string): HvigorNodeContext | undefined;
    getNodePath(): string;
}

export interface HvigorNodeContext {
    getDependenciesOpt(): any;
    setDependenciesOpt(dependencies: any): void;
}

export interface HvigorPlugin {
    pluginId: string;
    apply(currentNode: HvigorNode): Promise<void> | void;
}

export class OhosPluginId {
    static readonly OHOS_HAP_PLUGIN: string = "com.ohos.hap";
}

/**
 * Filesystem locations derived from the runtime hvigor instance.
 */
export interface ArktsPaths {
    /**
     * The hvigor root node's `srcPath` — the consumer project's
     * `platforms/ohos` directory.
     */
    ohosRoot: string;
    /**
     * The ArkTS project root (two levels above `ohosRoot`).
     */
    projectRoot: string;
}

/**
 * Resolves the OHOS/ArkTS paths from the given hvigor instance.
 *
 * Replaces the former module-level `OHOS_ROOT`/`PROJECT_ROOT`
 * constants which were computed eagerly from a package-imported
 * `hvigor` singleton. Those constants are now contextual: callers
 * pass the runtime `hvigor` and receive the derived paths.
 */
export function resolveArktsPaths(hvigor: Hvigor): ArktsPaths {
    const ohosRoot = hvigor.getHvigorConfig().getRootNodeDescriptor().srcPath;
    const projectRoot = join(ohosRoot, "..", "..");
    return { ohosRoot, projectRoot };
}
