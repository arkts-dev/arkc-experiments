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

import { ActionFlags, KeyboardShortcutOptions } from "../window/actionFlags"
import { Key, keyboardModifiers, KeyboardModifiers } from "arktsx.graphics"

const LAZY_WARN_OPTIONS: KeyboardShortcutOptions = {
    secondKey: Key.W,
    modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
    primary: true,
    action: (flag) => { flag.switchFlag() }
}

const LAZY_TRACE_OPTIONS: KeyboardShortcutOptions = {
    secondKey: Key.T,
    modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
    primary: true,
    action: (flag) => { flag.switchFlag() }
}

const WARN = ActionFlags.add("Warn LazyScrollable")
    .withShortcut(Key.L, LAZY_WARN_OPTIONS)

const TRACE = ActionFlags.add("Trace LazyScrollable", { internal: true })
    .withShortcut(Key.L, LAZY_TRACE_OPTIONS)
    .bind(WARN)

/** @internal */
export function trace(msg?: string, traceStack?: boolean, forceTrace?: boolean): void {
    if (!TRACE.on && forceTrace !== true) return
    msg = `[lazy] ${msg}`
    console.log(traceStack === true ? new Error(msg).stack : msg)
}

/** @internal */
export function traceLazily(msg: () => string, traceStack?: boolean, forceTrace?: boolean): void {
    if (!TRACE.on && forceTrace !== true) return
    trace(msg(), traceStack, forceTrace)
}

/** @internal */
export function warn(msg: string): void {
    if (!WARN.on) return
    msg = `[lazy] warning: ${msg}`
    console.warn(msg)
}

/** @internal */
export function warnLazily(msg: () => string): void {
    if (!WARN.on) return
    console.warn(msg())
}

/** @internal */
export function err(msg?: string): void {
    msg = `[lazy] error: ${msg}`
    console.error(new Error(msg).stack)
}

/** @internal */
export function assertWarn(condition: boolean, msg: string): boolean {
    if (condition || !WARN.on) return false
    console.warn(`[lazy] warning: ${msg}`)
    return true
}

/** @internal */
export function assertWarnLazily(condition: boolean, msg: () => string): boolean {
    if (condition || !WARN.on) return false
    return assertWarn(condition, msg())
}
