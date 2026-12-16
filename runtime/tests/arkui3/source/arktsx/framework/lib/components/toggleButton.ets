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
import { Easing, EasingCurve, rememberMutableState, rememberNumberTransition } from 'arkui.incremental.runtime'
import { Component, OnResize, UseStyle, rememberHoveredState } from './component'
import { Style, ComponentBoundsChangedEvent } from './style'
import { Color, lerpRGB } from '../graphics/color'
import { Indents, Size } from '../layout'
import { ThemeStyle } from '../theme/theme'

/**
 * Style configuration for {@link ToggleButton} components.
 * It extends {@link Style} with divider-specific properties
 * for animation settins.
 */
export interface ToggleButtonStyle extends Style {
    /** Duration of the toggle marker transition from one state to another one. */
    // @SuppressWarnings("optional-interface-property")
    duration?: int
    /** A way in which a toggle marker motion tween proceeds. */
    // @SuppressWarnings("optional-interface-property")
    easing?: EasingCurve
    /** Color of the toggle track when unchecked (OFF state). Overrides theme. */
    // @SuppressWarnings("optional-interface-property")
    uncheckedColor?: Color
    /** Color of the toggle marker/knob. Overrides theme. */
    // @SuppressWarnings("optional-interface-property")
    markerColor?: Color
}

/**
 * ToggleButton component for visual representation of a toggled state.
 * @param checked - a state of this toggle button
 * @param style - optional style configuration
 */
@memo
export function ToggleButton(
    checked: boolean,
    style?: ToggleButtonStyle,
): void {
    Component(ThemeStyle('ToggleButton')) {
        UseStyle(style)
        const size = rememberMutableState(Size.Zero)
        OnResize((event: ComponentBoundsChangedEvent) => {
            size.value = new Size(event.width, event.height)
        })
        const transition = rememberNumberTransition(checked, style?.duration ?? 200)
        Component(ThemeStyle('ToggleButton', 'Marker')) {
            const easing = style?.easing ?? Easing.EaseInOut
            UseStyle(getMarkerStyle(easing(transition.value), size.value, ThemeStyle('ToggleButton').padding))
            if (style?.markerColor !== undefined) {
                // @SuppressWarnings("redundant-non-null-assertion")
                UseStyle({ color: style!.markerColor })
            }
        }
        const hovered = rememberHoveredState()
        UseStyle({ color: ToggleButtonBackground(hovered.value, transition.value, style?.color, style?.uncheckedColor) })
    }
}

@memo
function ToggleButtonBackground(hovered: boolean, state: number, checkedColor?: Color, uncheckedColor?: Color): Color {
    const unchecked = uncheckedColor ?? (hovered
        ? ThemeStyle('ToggleButton', 'HoveredUnchecked').color
        : ThemeStyle('ToggleButton').color)
    const checked = checkedColor ?? (hovered
        ? ThemeStyle('ToggleButton', 'HoveredChecked').color
        : ThemeStyle('ToggleButton', 'Checked').color)
    return lerpRGB(state.toFloat(), unchecked, checked)
}

@memo
function getMarkerStyle(state: number, size: Size, padding: Indents = Indents.Zero): Style {
    const width = size.width - padding.amountByX
    const height = size.height - padding.amountByY
    const marker = Math.min(width, height)
    let x = padding.start
    let y = padding.top
    if (width > height) {
        x += (width - height) * state
    } else {
        y += (height - width) * state
    }
    return { x: x, y: y, width: marker, height: marker, hoverable: false }
}
