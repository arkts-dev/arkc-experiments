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
    mutableState,
    MutableState,
    remember,
} from "arkui.incremental.runtime"

import {
    Style
} from "./style"
import {
    Component,
    UseComponentInfo,
    UseStyle,
    UseLayout,
    OnClick,
    OnPointerDown,
    OnPointerUp,
    OnPointerEnter,
    OnPointerLeave,
} from "./component"
import {
    Flow,
    Column,
    OrientedFlowStyle
} from "../layout/flow"
import {
    Orientation
} from "../layout/policy"
import {
    Alignment
} from "../layout/alignment"
import {
    SizePolicy
} from "../layout/policy"
import {
    Text
} from "./text"
import {
    ThemeStyle,
    AmbientTheme,
} from "../theme/theme"
import {
    Color,
} from "../graphics/color"

// Enums from koala-ui Stepper (keep for compatibility)
export enum StepperViewType { Pill, Simple, Fielded }
export enum StepperCounterViewType { None, Regular, Slashed }
export enum StepperButtonPosition { OnSides, OnRightSide, OnLeftSide }
export enum StepperButtonIcon { Arrows, PlusMinus }
export enum StepperButtonFill { Fill, None }

// StepperIcons interface
export interface StepperIcons {
    // @SuppressWarnings("optional-interface-property")
    arrow?: string
    // @SuppressWarnings("optional-interface-property")
    plus?: string
    // @SuppressWarnings("optional-interface-property")
    minus?: string
}

// StepperStyle class
export interface StepperStyle extends Style {
    // @SuppressWarnings("optional-interface-property")
    orientation?: Orientation
    // @SuppressWarnings("optional-interface-property")
    viewType?: StepperViewType
    // @SuppressWarnings("optional-interface-property")
    counterViewType?: StepperCounterViewType
    // @SuppressWarnings("optional-interface-property")
    buttonPosition?: StepperButtonPosition
    // @SuppressWarnings("optional-interface-property")
    buttonIcon?: StepperButtonIcon
    // @SuppressWarnings("optional-interface-property")
    buttonFill?: StepperButtonFill
    // @SuppressWarnings("optional-interface-property")
    value?: int
    // @SuppressWarnings("optional-interface-property")
    minValue?: int
    // @SuppressWarnings("optional-interface-property")
    maxValue?: int
    // @SuppressWarnings("optional-interface-property")
    step?: int
    // @SuppressWarnings("optional-interface-property")
    state?: StepperState
    // @SuppressWarnings("optional-interface-property")
    icons?: StepperIcons
    // @SuppressWarnings("optional-interface-property")
    onDecrement?: (value: int) => void
    // @SuppressWarnings("optional-interface-property")
    onIncrement?: (value: int) => void
}

// StepperState class
export class StepperState {
    private _value: MutableState<int>

    constructor(value: int = 0) {
        this._value = mutableState<int>(value)
    }

    public set value(newValue: int) {
        this._value.value = newValue
    }

    public get value(): int {
        return this._value.value
    }
}

/**
 * @param value - initial value of the state (0 by default)
 * @returns slider state remembered in the current memo-context
 * @memo
 */
@memo
export function rememberStepperState(value: int = 0): StepperState {
    return remember(() => new StepperState(value))
}

/**
 * Main Stepper component - simplified version
 * @memo
 */
@memo
export function Stepper(
    style?: StepperStyle,
): void {
    const state = style?.state ?? rememberStepperState(style?.value ?? 0)
    const orientation = style?.orientation ?? Orientation.Horizontal

    // Decrement action
    const decrement = () => {
        let step = style?.step ?? 1
        state.value -= step
        const minValue = style?.minValue
        if (minValue !== undefined && minValue > state.value) {
            state.value = minValue
        }
        console.log("Stepper decrement:", state.value)
        style?.onDecrement?.(state.value)
    }

    // Increment action
    const increment = () => {
        let step = style?.step ?? 1
        state.value += step
        const maxValue = style?.maxValue
        if (maxValue !== undefined && maxValue < state.value) {
            state.value = maxValue
        }
        console.log("Stepper increment:", state.value)
        style?.onIncrement?.(state.value)
    }

    // Determine button icons based on style
    const iconType = style?.buttonIcon ?? StepperButtonIcon.PlusMinus
    let decrementIcon = "-"
    let incrementIcon = "+"
    if (iconType === StepperButtonIcon.Arrows) {
        if (orientation === Orientation.Horizontal) {
            decrementIcon = "←"
            incrementIcon = "→"
        } else {
            decrementIcon = "↓"
            incrementIcon = "↑"
        }
    }

    Flow({
        orientation: orientation,
        contentGap: AmbientTheme().spacing.md,
        contentAlignment: Alignment.Center,
        sizePolicy: SizePolicy.Wrapped,
    }, () => {
        UseComponentInfo({ name: "Stepper" })
        // Decrement button
        const minValue = style?.minValue
        // @SuppressWarnings("redundant-non-null-assertion")
        const isDecrementDisabled = () => minValue !== undefined && state.value <= minValue!
        Column({
            width: 40,
            height: 40,
            alignment: Alignment.Center,
            contentAlignment: Alignment.Center,
            backgroundColor: isDecrementDisabled() ? Color.Gray : Color.LightGray,
        }, () => {
            Text(decrementIcon, {
                fontSize: 16,
                color: isDecrementDisabled() ? Color.DarkGray : Color.Black,
                alignment: Alignment.Center
            })
            OnClick(() => {
                if (!isDecrementDisabled()) {
                    decrement()
                }
            })
        })

        // Counter display
        Column({
            width: 60,
            height: 40,
            alignment: Alignment.Center,
            contentAlignment: Alignment.Center,
        }, () => {
            Text("" + state.value, {
                fontSize: 16,
                // color: AmbientTheme().colors.onSurface,
                alignment: Alignment.Center,
            })
        })

        // Increment button
        const maxValue = style?.maxValue
        // @SuppressWarnings("redundant-non-null-assertion")
        const isIncrementDisabled = () => maxValue !== undefined && state.value >= maxValue!
        Column({
            width: 40,
            height: 40,
            alignment: Alignment.Center,
            contentAlignment: Alignment.Center,
            backgroundColor: isIncrementDisabled() ? Color.Gray : Color.LightGray,
        }, () => {
            Text(incrementIcon, {
                fontSize: 16,
                color: isIncrementDisabled() ? Color.DarkGray : Color.Black,
                alignment: Alignment.Center,
            })
            OnClick(() => {
                if (!isIncrementDisabled()) {
                    increment()
                }
            })
        })
    })
}

