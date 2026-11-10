/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
 * Billboard surface-registration tests: what each entry point leaves in a
 * manager's registries. The distinction that matters is the full catalog
 * (`BillboardSurfaceManager` — Column/Row swapped, both registries; its dynamic
 * twin is `registerBillboardComponents`) versus signage only
 * (`registerBillboardSignage` — host layout kept, standard registry only).
 */
import { Assert } from "@koalaui/harness"
import { initCurrentStateManager } from "arkui.incremental.runtime"
import { ServerAction, SurfaceManager, SurfaceServerActionCallback } from "arktsx.a2ui"
import { BillboardSurfaceManager } from "../lib/billboardSurface"
import { registerBillboardSignage } from "../lib/billboardCatalog"

const noopAction: SurfaceServerActionCallback = (_surface: string, _event: ServerAction, _manager: SurfaceManager): void => {}

export function testBillboardSurfaceManagerCarriesCatalog(): void {
    // A SurfaceManager's own fields are MutableStates, so it needs the global
    // state manager the app runtime normally installs.
    initCurrentStateManager(true)
    const manager = new BillboardSurfaceManager(noopAction)
    // Signage and the swapped Column/Row land in BOTH registries, so a surface
    // resolves whichever catalogId the server names.
    Assert.equal(manager.customComponents.has("SlideCanvas"), true)
    Assert.equal(manager.customComponents.has("Column"), true)
    Assert.equal(manager.extendedComponents.has("SlideCanvas"), true)
    Assert.equal(manager.extendedComponents.has("Column"), true)
}

export function testRegisterBillboardSignageIsStandardRegistryOnly(): void {
    initCurrentStateManager(true)
    const manager = new SurfaceManager(noopAction)
    Assert.equal(manager.customComponents.has("SlideCanvas"), false)
    registerBillboardSignage(manager)
    Assert.equal(manager.customComponents.has("SlideCanvas"), true)
    Assert.equal(manager.extendedComponents.has("SlideCanvas"), false)
}

export function testRegisterBillboardSignageKeepsHostColumn(): void {
    initCurrentStateManager(true)
    const manager = new SurfaceManager(noopAction)
    // The standard Column the manager was built with — a chat host relies on
    // it (justify/weight), so signage registration must not replace it.
    const hostColumn = manager.customComponents.get("Column")
    registerBillboardSignage(manager)
    Assert.equal(manager.customComponents.get("Column") === hostColumn, true)
}

export function main(): void {
    testBillboardSurfaceManagerCarriesCatalog()
    testRegisterBillboardSignageIsStandardRegistryOnly()
    testRegisterBillboardSignageKeepsHostColumn()
}
