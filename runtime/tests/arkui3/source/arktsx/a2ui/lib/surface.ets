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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    rememberDisposable,
} from "arkui.incremental.runtime"
import { renderComponent } from "./renderer"
import { ServerAction } from "./types"
import {
    SurfaceState,
    provideSurfaceState,
} from "./state"
import { Text as ArkUI3Text, UseStyle, UseLayout, Layouts, ScrollableColumn, SizePolicy } from "arktsx.ui"
import { SurfaceManager, SurfaceServerActionCallback, provideSurfaceManager, currentSurfaceManager } from "./surfaceManager"
import { withJsonTheme } from "./a2uiThemeMaker"

const debug = false

@memo
export function Surface(id: string, @memo placeholder?: () => void): void {
    if (debug) console.log(`[Surface] looking for surface with id "${id}"`)
    let surfaceManager = currentSurfaceManager()
    // Read surface IDs reactively — only changes on surface create/delete
    let _ids = surfaceManager.surfaceIds.value
    // Look up per-surface state directly (non-reactive map, fine-grained per-surface reactivity via .value)
    let surfaceMutableState = surfaceManager.getSurfaceMutableState(id)
    // @SuppressWarnings("implicit-truthiness")
    if (surfaceMutableState) {
        let surfaceState = surfaceMutableState.value
        if (debug) console.log(`[Surface] found surface "${id}", root: ${surfaceState.root ? "exists" : "null"}`)
        SurfaceWithState(surfaceState, placeholder)
    } else {
        // Surface not created yet, render nothing (no flicker)
        if (debug) console.log(`[Surface] surface "${id}" not found yet, skipping render`)
        return
    }
}

@memo
export function SurfaceRoot(
    onServerAction: SurfaceServerActionCallback,
    @memo content: () => void
): void {
    const manager = rememberDisposable<SurfaceManager>(() => new SurfaceManager(onServerAction), (manager?: SurfaceManager) => {
        manager?.dispose()
    })
    provideSurfaceManager(manager, content)
}

@memo
export function SurfaceWithState(surfaceState: SurfaceState, @memo placeholder?: () => void): void {
    if (debug) console.log(`[SurfaceWithState] called, root: ${surfaceState.root ? "exists" : "null"}`)
    provideSurfaceState(surfaceState) {
        let root = surfaceState.root
        if (root) {
            if (debug) console.log(`[SurfaceWithState] rendering root component type ${root.type}`)
            // @SuppressWarnings("implicit-truthiness")
            if (surfaceState.theme) {
                // Apply the per-surface theme as a base layer over the whole surface.
                // Composes with any nested ThemeContainer overrides via withJsonTheme's
                // context stacking; undefined theme inherits the app's global theme.
                withJsonTheme(surfaceState.theme!) {
                    renderComponent(root.type, root.props, root.children)
                }
            } else {
                renderComponent(root.type, root.props, root.children)
            }
        } else {
            // No root component, show placeholder. `placeholder` is a @memo
            // param: copy before the guard and guard the LOCAL so it narrows.
            const renderPlaceholder = placeholder
            if (renderPlaceholder) {
                if (debug) console.log(`[SurfaceWithState] rendering placeholder`)
                renderPlaceholder()
            } else {
                // No root component and no placeholder, render nothing to avoid flicker
                if (debug) console.log(`[SurfaceWithState] waiting for components (no placeholder)`)
                // Render nothing - surface will appear when root is available
            }
        }
    }
}