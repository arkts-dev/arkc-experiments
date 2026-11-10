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
    contextLocal,
    contextLocalScope,
    contextLocalValue,
} from "arkui.incremental.runtime"
import type {
    ReadableState,
} from "arkui.incremental.runtime"
import { InternalNamedStates } from "../utils/names"
import {
    Locale,
    TextDirection,
    textDirectionForLocale,
} from "./locale"
import { Platform } from "arktsx.libc"

/**
 * Provide a locale for all descendants within `content`.
 *
 * Uses the framework's contextLocalScope mechanism to propagate the locale
 * through the component tree. When the locale changes, all components reading
 * ambientLocaleState() or textDirection() reactively recompose.
 *
 * @example
 * withLocale(new Locale("ar")) {
 *     // All children see RTL layout and Arabic locale
 *     Text("مرحبا")
 * }
 */
@memo
export function withLocale(
    locale: Locale,
    @memo content: () => void,
): void {
    contextLocalScope(InternalNamedStates.LOCALE, locale, content)
}

/**
 * Get the current locale from the nearest ancestor `withLocale()` provider
 * as a reactive ReadableState. Components reading this auto-recompose
 * when the locale changes.
 *
 * Returns undefined if no locale has been provided in the tree.
 */
@memo
export function ambientLocaleState(): ReadableState<Locale> | undefined {
    return contextLocal<Locale>(InternalNamedStates.LOCALE)
}

let _systemLocale: Locale | undefined = undefined

function resolveSystemLocale(): Locale {
    if (_systemLocale !== undefined) return _systemLocale!
    try {
        const raw = Platform.getSystemLocale()
        // setlocale returns "en_US.UTF-8", LANG returns "en-US" or "en_US.UTF-8"
        // Strip encoding suffix (".UTF-8") and replace "_" with "-" for BCP 47
        let normalized = raw
        const dotIdx = normalized.indexOf(".")
        if (dotIdx >= 0) normalized = normalized.substring(0, dotIdx)
        normalized = normalized.split("_").join("-")
        _systemLocale = new Locale(normalized)
    } catch (_) {
        _systemLocale = Locale.EN_US
    }
    return _systemLocale!
}

/**
 * Get the current locale value from the nearest ancestor `withLocale()` provider.
 * Falls back to the OS system locale if no provider exists, then to en-US.
 *
 * This is a convenience function that always returns a valid Locale.
 * For reactive locale observation, use ambientLocaleState() instead.
 */
@memo
export function ambientLocale(): Locale {
    const state = contextLocal<Locale>(InternalNamedStates.LOCALE)
    if (state === undefined) {
        return resolveSystemLocale()
    }
    return state.value
}

/**
 * Get the resolved text direction from the current locale context.
 *
 * Returns TextDirection.LTR if no locale context is provided.
 * This function is @memo, so components reading it will reactively
 * recompose when the locale (and thus text direction) changes.
 */
@memo
export function textDirection(): TextDirection {
    return textDirectionForLocale(ambientLocale())
}

/**
 * Convenience: returns true if the current locale context is RTL.
 */
@memo
export function isRTL(): boolean {
    return textDirection() === TextDirection.RTL
}
