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
import { rememberMutableState } from "arkui.incremental.runtime"
import {
    Component,
    ComponentBoundsChangedEvent,
    Container,
    OnResize,
    scaleAt,
    SizePolicy,
    translateAt,
} from "arktsx.ui"
import { SlideDesign } from "./deck"

/** Uniform scale that fits the design space into the window, preserving aspect. */
function viewportScale(windowWidth: double, windowHeight: double, design: SlideDesign): float {
    const sx = windowWidth / design.width
    const sy = windowHeight / design.height
    return (sx < sy ? sx : sy).toFloat()
}

/**
 * The slide canvas. Slides are laid out at the fixed design size and scaled to
 * fill the window (aspect preserved, letterboxed). `scaleAt` pivots on the
 * design-space center, so the letterbox offset is the leftover space either
 * side of the *unscaled* design — `(window - design) / 2` — not of the scaled
 * result. Scale/offset are plain reactive numbers read inline so the memo
 * plugin re-applies the transform on resize.
 */
@memo
export function SlideViewport(design: SlideDesign, @memo content: () => void): void {
    const scale = rememberMutableState<double>(1.0)
    const offsetX = rememberMutableState<double>(0.0)
    const offsetY = rememberMutableState<double>(0.0)
    Component({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        OnResize((event: ComponentBoundsChangedEvent): void => {
            scale.value = viewportScale(event.width, event.height, design)
            offsetX.value = (event.width - design.width) / 2
            offsetY.value = (event.height - design.height) / 2
        })
        Container({
            width: design.width,
            height: design.height,
            // Clip to the slide's design bounds so a slide-to-slide transition
            // (the Swipe's horizontal shift) never bleeds into the docked rail.
            clippable: true,
            transforms: translateAt(offsetX.value.toFloat(), offsetY.value.toFloat()).scaleAt(scale.value.toFloat()),
        }) {
            content()
        }
    }
}
