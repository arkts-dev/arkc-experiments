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

import { MutableState, mutableState } from "arkui.incremental.runtime"
import { WindowMonitor } from "arktsx.ui"

export enum FullscreenMode {
    /** Always windowed; the fullscreen key (F) is ignored. */
    Windowed = 0,
    /** Starts windowed, the user toggles with F. Default. */
    Toggleable = 1,
    /** Starts fullscreen; F still toggles. */
    Always = 2,
}

/**
 * Parse a `--screen` value into a [WindowMonitor] selector: `auto` (the
 * default when the flag is absent), `primary`, `secondary`, or a decimal
 * monitor index for 3+ monitor setups. Throws on anything else, like the other
 * deck CLI parsers, so a typo fails loudly instead of landing on screen one.
 */
export function parseWindowMonitor(value: string): int {
    if (value === "auto") return WindowMonitor.Auto.valueOf()
    if (value === "primary") return WindowMonitor.Primary.valueOf()
    if (value === "secondary") return WindowMonitor.Secondary.valueOf()
    const index = wholeNumber(value)
    if (index >= 0) return index
    throw new Error(`unknown screen "${value}" (expected auto, primary, secondary, or a monitor index)`)
}

/** The value as a non-negative whole number, or -1 when it is not one. */
function wholeNumber(value: string): int {
    if (value.length == 0) return -1
    let result: int = 0
    for (let i: int = 0; i < value.length; i++) {
        const code: int = value.charCodeAt(i).toInt()
        if (code < 0x30 || code > 0x39) return -1
        result = result * 10 + (code - 0x30)
    }
    return result
}

/**
 * Owns the fullscreen intent and forwards it to the platform.
 *
 * The platform side is `ApplicationControl.requestWindowMode` (application.ets);
 * an applier is attached late — after app init, when the control interface
 * exists — so a controller can be constructed before the application starts.
 * Without an applier (a DeckPlayer embedded standalone) the controller still
 * tracks the requested state so player UI stays truthful.
 *
 * `monitor` is the screen a fullscreen request targets; it is carried here
 * rather than passed per request so that F, F5 and a re-entry after Escape all
 * land on the same screen.
 */
export class FullscreenController {
    readonly requested: MutableState<boolean>
    /** Screen a fullscreen request targets — a [WindowMonitor] value. */
    readonly monitor: int
    private applier: ((on: boolean, monitor: int) => void) | undefined

    constructor(initial: boolean, monitor: int = WindowMonitor.Auto.valueOf(), applier?: (on: boolean, monitor: int) => void) {
        this.requested = mutableState<boolean>(initial)
        this.monitor = monitor
        this.applier = applier
    }

    /** Late-bind the platform applier; does not re-apply the current value. */
    attachApplier(applier: (on: boolean, monitor: int) => void): void {
        this.applier = applier
    }

    set(on: boolean): void {
        this.requested.value = on
        const applier = this.applier
        if (applier != undefined) applier(on, this.monitor)
    }

    toggle(): void {
        this.set(!this.requested.value)
    }
}
