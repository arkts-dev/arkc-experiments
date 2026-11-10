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

import { memo } from 'arkui.incremental.runtime.annotations'
import { PointerEvent } from "arktsx.graphics"
import { once, rememberControlledScope, periodicAnimation, rememberAnimatedState, rememberMutableState, RunEffect } from 'arkui.incremental.runtime'
import { ComponentBoundsChangedEvent, OnPointerDown, OnPointerMove, OnPointerDrag, OnResize, Surface, UseFx, Style } from "../components"
import { ShaderEffect } from "./shader-effect"
import { ComponentNode } from '../components/component'

@memo
export function ShaderSurface(effect: ShaderEffect, style?: Style, content?: () => void): void {
    const wState = rememberMutableState<number>(100.0)
    const hState = rememberMutableState<number>(100.0)
    const mxState = rememberMutableState<number>(0.5)
    const myState = rememberMutableState<number>(0.5)
    const gxState = rememberMutableState<number>(0.0)
    const gyState = rememberMutableState<number>(0.0)
    effect.widthState = wState
    effect.heightState = hState
    effect.mouseXState = mxState
    effect.mouseYState = myState

    Surface(style) {
        const animState = rememberAnimatedState<long>(() =>
                periodicAnimation<long>(7, (count: long): long => count)
            , true)
        const node = ComponentNode.byContext('shader-surface')
        const scope = rememberControlledScope(() => {
            effect.updateTime(animState.value)
            node.markFxDirty()
        })
        once() {
            scope.enter()
            animState.value
            scope.leave()
        }
        UseFx(effect)
        wState.value
        hState.value
        mxState.value
        myState.value
        OnResize((event: ComponentBoundsChangedEvent) => {
            wState.value = event.width
            hState.value = event.height
            gxState.value = event.globalX
            gyState.value = event.globalY
        })
        // Helper: update normalized pointer position from an event's absolute coords
        const updatePointerPos = (event: PointerEvent): void => {
            if (effect.width > 0) {
                mxState.value = (event.x - gxState.value) / effect.width
                myState.value = (event.y - gyState.value) / effect.height
            }
        }
        OnPointerMove((event: PointerEvent) => { updatePointerPos(event) })
        OnPointerDown((event: PointerEvent) => { event.consume() })  // prevent Swipe parent from starting drag
        OnPointerDrag((event: PointerEvent) => {
            updatePointerPos(event)
            event.consume()  // prevent drag from switching parent tabs
        })
        content?.()
    }
}
