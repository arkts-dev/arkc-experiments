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
 * UseHoverStyle — CSS-like pseudo-class styling shorthand.
 *
 * Apply hover/pressed/focused style overrides on any component
 * without manually wiring event handlers and animation state.
 *
 * Usage:
 *   Button({ text: "Click me" }, () => {
 *       UseHoverStyle({
 *           hover:   { color: Color.Blue },
 *           pressed: { color: Color.DarkBlue },
 *       })
 *   })
 *
 * Each key is optional — only provide what you need.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    ReadableState,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import {
    OnPointerDown,
    OnPointerEnter,
    OnPointerLeave,
    OnPointerUp,
    OnFocus,
    UseStyle,
} from './component'
import { ComponentEvent, ComponentEventType, Style } from './style'

export interface InteractionStyles {
    /** Style applied while the pointer hovers over the component. */
    // @SuppressWarnings("optional-interface-property")
    hover?: Style
    /** Style applied while the pointer is pressed on the component. */
    // @SuppressWarnings("optional-interface-property")
    pressed?: Style
    /** Style applied when the component has keyboard focus. */
    // @SuppressWarnings("optional-interface-property")
    focused?: Style
}

@memo
export function UseHoverStyle(styles: InteractionStyles): void {
    const hovered = rememberHoveredState()
    const pressedWeight = rememberPressedState()
    const focused = rememberMutableState(false)

    if (hovered.value && styles.hover !== undefined) {
        UseStyle(styles.hover!)
    }
    if (pressedWeight.value && styles.pressed !== undefined) {
        UseStyle(styles.pressed!)
    }
    if (styles.focused !== undefined) {
        OnFocus((event: ComponentEvent) => {
            focused.value = event.type === ComponentEventType.FocusGet
        })
        if (focused.value) {
            UseStyle(styles.focused!)
        }
    }
}

@memo
function rememberHoveredState(): ReadableState<boolean> {
    const state = rememberMutableState(false)
    OnPointerEnter(() => { state.value = true })
    OnPointerLeave(() => { state.value = false })
    return state
}

@memo
function rememberPressedState(): ReadableState<boolean> {
    const state = rememberMutableState(false)
    OnPointerDown(() => { state.value = true })
    OnPointerUp(() => { state.value = false })
    return state
}
