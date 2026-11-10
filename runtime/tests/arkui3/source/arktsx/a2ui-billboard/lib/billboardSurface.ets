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

import { memo } from "arkui.incremental.runtime.annotations"
import { rememberDisposable } from "arkui.incremental.runtime"
import { SurfaceManager, SurfaceServerActionCallback, provideSurfaceManager } from "arktsx.a2ui"
import { registerBillboardRegistry } from "./billboardCatalog"
import { ProvideBillboardTheme } from "./billboardTheme"

/**
 * A [SurfaceManager] that carries the billboard catalog from birth.
 *
 * The catalog is written in the constructor, so a host that instantiates this
 * class registers nothing from its own memo body: no `RunEffect` guard, no
 * re-registration each time that body re-evaluates, and the catalog is in place
 * before the first surface is parsed.
 *
 * Both registries are filled, matching [registerBillboardComponents] — billboard
 * components resolve under any `catalogId` the server's `createSurface` names.
 *
 * A host that did not create its own manager, and that must keep its own
 * standard `Column`/`Row`, calls [registerBillboardSignage] on the ambient
 * manager instead (chat).
 */
export class BillboardSurfaceManager extends SurfaceManager {
    constructor(onServerAction: SurfaceServerActionCallback) {
        super(onServerAction)
        registerBillboardRegistry(this.customComponents)
        registerBillboardRegistry(this.extendedComponents)
    }
}

/**
 * [SurfaceRoot] with a [BillboardSurfaceManager]: same contract (provides the
 * manager to `content`, disposes it on teardown), so a host swaps `SurfaceRoot`
 * for this one and gets the catalog without registering anything.
 *
 * It also installs [BILLBOARD_THEME] once for the whole tree. Billboard
 * components are written against presentation roles (`container.primary`,
 * `inverse.surface`, `primaryDim`), which an a2ui theme does not carry, so the
 * theme has to be in scope — and this is the boundary where that can be
 * guaranteed for *every* surface rather than left to each component to remember.
 */
@memo
export function BillboardSurfaceRoot(onServerAction: SurfaceServerActionCallback, @memo content: () => void): void {
    const manager = rememberDisposable<SurfaceManager>(() => new BillboardSurfaceManager(onServerAction), (manager?: SurfaceManager) => {
        manager?.dispose()
    })
    ProvideBillboardTheme() {
        provideSurfaceManager(manager, content)
    }
}
