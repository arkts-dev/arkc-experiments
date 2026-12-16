/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
    Easing,
    memoize,
    rememberMutableState,
    rememberNumberTransition,
} from "arkui.incremental.runtime"

import {
    Style,
    ComponentBoundsChangedEvent
} from "./style"
import {
    OrientedFlowStyle,
    SizePolicy,
    UseBoxLayout,
    UseFlowLayout,
    Alignment,
    Orientation,
    size
} from "../layout"
import {
    Component,
    UseComponentInfo,
    UseStyle,
    OnPointerEnter,
    OnPointerLeave,
    OnResize,
    rememberHoveredState,
} from "./component"
import {
    AmbientTheme,
    ThemeStyle,
    Shapes
} from "../theme"
import {
    isContextDisabled
} from "../utils/disableable"
import {
    Color,
    lerpRGB,
} from "../graphics/color"
import {
    stroke
} from "../graphics/stroke"
import {
    Text,
} from "./text"
import {
    ButtonOptions,
    asHoverableStyle
} from "./button"
import {
    ImageByPathSVG,
} from "./image"

/**
 * All extended {@link CheckBoxEx | checkbox} states.
 */
export enum CheckBoxState {
    /**
     * The off state of the extended {@link CheckBoxEx | checkbox}.
     */
    UNCHECKED,
    /**
     * The on state of the extended {@link CheckBoxEx | checkbox}.
     */
    CHECKED,
    /**
     * The indeterminate state of the extended {@link CheckBoxEx | checkbox}.
     */
    INDETERMINATE
}

/**
 * Shape options for CheckBox.
 * Matches the A2UI extended catalog schema Checkbox.shape.
 */
export enum CheckBoxShape {
    /** Circular shape (default) */
    CIRCLE = "circle",
    /** Rounded square shape */
    ROUNDED_SQUARE = "rounded_square",
}

/**
 * An extended style to configure checkboxes or radio buttons.
 */
export interface CheckedButtonStyle extends ButtonOptions, OrientedFlowStyle {
    /**
     * The size of the checked button itself.
     * It must be a finite non-negative number that represents device-independent pixels.
     * By default, the button size must be specified in the current theme.
     */
    // @SuppressWarnings("optional-interface-property")
    buttonSize?: number
    /**
     * The color of the checked button when it is checked.
     */
    // @SuppressWarnings("optional-interface-property")
    buttonChecked?: Color
    /**
     * The color of the checked button when it is unchecked.
     */
    // @SuppressWarnings("optional-interface-property")
    buttonUnchecked?: Color
    // @SuppressWarnings("optional-interface-property")
    animationDuration?: int
    /**
     * Unchecked icon svg path
     */
    // @SuppressWarnings("optional-interface-property")
    uncheckedIconSvg?: string
    /**
     * Checked icon svg path
     */
    // @SuppressWarnings("optional-interface-property")
    checkedIconSvg?: string
    /**
     * Indeterminate icon svg path
     */
    // @SuppressWarnings("optional-interface-property")
    indeterminateIconSvg?: string
}

@memo()
function CheckedButtonImpl(
    theme: string,
    @memo()
    button: () => void,
    style?: CheckedButtonStyle,
    @memo()
    content?: () => void,
) {
    Component({ sizePolicy: SizePolicy.Wrapped }) {
        UseComponentInfo({ name: theme })
        const hovered = rememberMutableState(false)
        OnPointerEnter(() => {
            hovered.value = true
        })
        OnPointerLeave(() => {
            hovered.value = false
        })
        UseDisabledStyle(style?.disabled)
        Component(ThemeStyle(theme)) {
            UseBoxLayout()
            // UseDisabledStyle(style?.disabled, theme, "Disabled")
            UseStyle({
                width: style?.buttonSize,
                height: style?.buttonSize,
                alignment: style?.alignment,
                color: style?.buttonUnchecked
            })
            button()
        }
        const styleWithGap = memoize<CheckedButtonStyle>((): CheckedButtonStyle => {
            let s: CheckedButtonStyle = style ?? {}
            const gap = style?.contentGap
            // @SuppressWarnings("implicit-truthiness")
            if (gap) {
                s.contentGap = gap
            } else {
                s.contentGap = 5
            }
            return s
        })
        UseFlowLayout(styleWithGap)
        if (style?.alignment === undefined) {
            // fixup the component alignment within the enclosing container
            UseStyle({
                alignment: style?.orientation === Orientation.Vertical
                    ? Alignment.CenterTop
                    : Alignment.StartCenter
            })
        }
        const text = style?.text
        if (text !== undefined && text.length > 0) {
            Text(text, style?.textStyle)
        }
        content?.()
    }
}

/**
 * A binary choice (checked or unchecked) component.
 * @param checked - boolean state of the checkbox: `true` for `CheckBoxState.CHECKED`, `false` for `CheckBoxState.UNCHECKED`.
 * @param style - options to modify the component's style
 * @param content - additional content placed after the component
 * @see RadioButton
 */
@memo()
export function CheckBox(
    checked: boolean,
    style?: CheckedButtonStyle,
    shape?: CheckBoxShape,
    @memo()
    content?: () => void,
): void {
    CheckBoxEx(checked ? CheckBoxState.CHECKED : CheckBoxState.UNCHECKED, style, shape, content)
}

/**
 * A ternary choice (unchecked, checked or indeterminate) component.
 * @param state - state of the checkbox: `CheckBoxState.CHECKED`, `CheckBoxState.UNCHECKED`, or `CheckBoxState.INDETERMINATE`.
 * @param style - options to modify the component's style
 * @param shape - optional shape override (CIRCLE or ROUNDED_SQUARE)
 * @param content - additional content placed after the component
 * @see CheckBox
 * @see RadioButton
 */
@memo()
export function CheckBoxEx(
    state: CheckBoxState,
    style?: CheckedButtonStyle,
    shape?: CheckBoxShape,
    @memo()
    content?: () => void,
): void {
    CheckedButtonImpl("CheckBox", () => {
        // Apply shape from the separate shape parameter
        if (shape === CheckBoxShape.CIRCLE) {
            UseStyle({ corners: Shapes.toBorder(AmbientTheme().shapes.circular) })
        }
        if (shape === CheckBoxShape.ROUNDED_SQUARE) {
            UseStyle({ corners: Shapes.toBorder(AmbientTheme().shapes.small) })
        }
        if (style?.corners != undefined) {
            // @SuppressWarnings("redundant-non-null-assertion")
            UseStyle({ corners: style!.corners! })
        }

        const icon: string | undefined = (state == CheckBoxState.INDETERMINATE)
            ? (style?.indeterminateIconSvg ?? Minus)
            : (state == CheckBoxState.CHECKED)
                ? (style?.checkedIconSvg ?? Tick)
                : style?.uncheckedIconSvg
        const animatedState = rememberNumberTransition(
            (state !== CheckBoxState.UNCHECKED),
            style?.animationDuration ?? 180
        )
        const hovered = rememberMutableState(false)
        const checkBoxSize = rememberMutableState(0.0)
        OnPointerEnter(() => {
            hovered.value = true
        })
        OnPointerLeave(() => {
            hovered.value = false
        })
        OnResize((event: ComponentBoundsChangedEvent) => {
            checkBoxSize.value = Math.min(event.width, event.height)
        })
        if (icon !== undefined && icon.length > 0) {
            UseStyle(ThemeStyle("CheckBox", "Checked"))
            UseStyle({
                color: CheckBoxBackground(
                    animatedState.value.toFloat(),
                    "CheckBox",
                    hovered.value,
                    style?.buttonChecked
                ),
            })
            ImageByPathSVG(
                icon,
                {
                    size: size(state == CheckBoxState.CHECKED
                        ? (checkBoxSize.value * 0.7) * animatedState.value
                        : (checkBoxSize.value * 0.6) * animatedState.value
                    )
                }
            ) {
                UseStyle({
                    foreground: ThemeStyle("CheckBox").foreground
                })
                const hoverableStyle = asHoverableStyle(style?.disabled)
                UseStyle(hoverableStyle)
            }
            // UseDisabledStyle(style?.disabled, "CheckBox", "DisabledChecked")
        } else {
            UseStyle({
                color: CheckBoxBackground(
                    animatedState.value.toFloat(),
                    "CheckBox",
                    hovered.value,
                    style?.buttonChecked
                )
            })
            if ((style?.disabled ?? isContextDisabled())) {
                UseStyle(ThemeStyle("CheckBox", "DisabledUnchecked"))
            }
        }

        UseStyle({
            stroke: stroke(
                ThemeStyle("CheckBox", "Checked").stroke?.build()?.start ?? 2,
                CheckBoxStrokeColor("CheckBox", hovered.value, (state == CheckBoxState.CHECKED) ? style?.buttonChecked : style?.buttonUnchecked)
            ),
        })
        // if ((style?.disabled ?? isContextDisabled())) {
        //     UseStyle(ThemeStyle("CheckBox", "Disabled"))
        // }
    }, style, content)
}

/**
 * A binary choice (checked or unchecked) component for grouped boolean values.
 * Usually, only one such component in a group should be selected.
 * @param checked - state of the radio button: `true` - checked, `false` - unchecked.
 * @param style - options to modify the component's style
 * @param content - additional content placed after the component
 * @see CheckBox
 */
@memo()
export function RadioButton(
    checked: boolean,
    style?: CheckedButtonStyle,
    @memo()
    content?: () => void,
): void {
    const animatedState = rememberNumberTransition(checked, style?.animationDuration ?? 180, Easing.Bubble)
    const animatedMarkerState = rememberNumberTransition(checked, style?.animationDuration ?? 180)
    CheckedButtonImpl("RadioButton", () => {
        const r1 = ThemeStyle("RadioButton", "MarkerOff")?.padding?.start ?? 2.0
        const r2 = rememberMutableState(ThemeStyle("RadioButton", "MarkerOn")?.padding?.start ?? 6.0)
        const diameter = rememberMutableState(0.0)
        const hovered = rememberHoveredState()
        OnResize((event: ComponentBoundsChangedEvent) => {
            diameter.value = Math.min(event.width, event.height)
            if (diameter.value - r2.value * 2.0 <= 0.0) {
                r2.value = diameter.value / 4.0
            }
        })
        UseStyle({
            corners: Shapes.toBorder(AmbientTheme().shapes.circular),
            stroke: stroke(
                r1 + (r2.value - r1) * animatedState.value,
                (style?.disabled ?? isContextDisabled())
                    ? ThemeStyle("RadioButton", "Disabled")?.color ?? AmbientTheme().colors.base.disable
                    : hovered.value
                        ? ThemeStyle("RadioButton", "Hovered")?.color ?? AmbientTheme().colors.state.hover
                        : ThemeStyle("RadioButton", "Stroke")?.color ?? AmbientTheme().colors.base.primary
            )
        })
        if ((style?.disabled ?? isContextDisabled()) && !checked) {
            UseStyle({
                color: ThemeStyle("RadioButton")?.color ?? Color.Transparent
            })
        }
        Component({
            hoverable: false,
            focusable: false,
            size: size(
                (diameter.value - r1 * 2) - (r2.value - r1) * 2 * animatedState.value
            ),
        }, () => {
            UseStyle(ThemeStyle("RadioButton", "Marker"))
            if (checked && !(style?.disabled ?? isContextDisabled())) {
                UseStyle(ThemeStyle("RadioButton", "Checked"))
            }
            UseStyle({
                corners: Shapes.toBorder(AmbientTheme().shapes.circular),
                color: RadioButtonMarkerBackground(animatedMarkerState.value, "RadioButton", style?.buttonChecked),
            })
        })
    }, style, content)
}

@memo()
function UseDisabledStyle(
    disabled?: boolean,
    theme?: string,
    disabledTheme?: string
) {
    const style: Style = asHoverableStyle(disabled)
    const realDisabled: boolean = style.hoverable !== true
    UseStyle(style)
    if (theme !== undefined) {
        UseStyle(
            // @SuppressWarnings("redundant-non-null-assertion")
            ThemeStyle(theme!, realDisabled ? disabledTheme : undefined)
        )
    }
}

@memo()
function CheckBoxBackground(state: float, theme: string, hovered: boolean, color?: Color): Color {
    const checked = color ?? (hovered
        ? ThemeStyle(theme, "Hovered").color ?? AmbientTheme().colors.state.hover
        : ThemeStyle(theme, "Checked").color ?? AmbientTheme().colors.base.primary)
    const unchecked = ThemeStyle(theme)?.color
    return lerpRGB(state, unchecked, checked)
}

@memo()
function CheckBoxStrokeColor(theme: string, hovered: boolean, color?: Color): Color {
    return color ?? (hovered
        ? ThemeStyle(theme, "Hovered")?.stroke?.build()?.color ?? AmbientTheme().colors.state.hover
        : ThemeStyle(theme, "Checked")?.stroke?.build()?.color ?? AmbientTheme().colors.base.primary)
}

@memo()
function RadioButtonMarkerBackground(state: number, theme: string, color?: Color): Color {
    const checked = color ?? (ThemeStyle(theme, "Marker").color ?? AmbientTheme().colors.foreground.level1)
    const unchecked = ThemeStyle(theme)?.color
    return lerpRGB(state.toFloat(), unchecked, checked)
}

const Tick = "M4.5,8.2a1.246,1.246,0,0,1-.884-.366l-4-4A1.25,1.25,0,0,1,1.384,2.066L4.5,5.183l7.116-7.116a1.25,1.25,0,0,1,1.768,0,1.25,1.25,0,0,1,0,1.768l-8,8A1.246,1.246,0,0,1,4.5,8.2Z"
const Minus = "M4016-115h-10a1,1,0,0,1-1-1,1,1,0,0,1,1-1h10a1,1,0,0,1,1,1A1,1,0,0,1,4016-115Z"
