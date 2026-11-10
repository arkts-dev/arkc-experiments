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
    ReadableState,
    contextLocal,
    contextLocalScope,
} from "arkui.incremental.runtime"
import { LocalizedStrings } from "./localizedStrings"

// Context key for the active LocalizedStrings instance
const LOCALIZED_STRINGS_KEY: string = "ohos.arkui3.localizedStrings"

/**
 * A key representing a localized string, resolved at render time
 * against the nearest `LocalizedStrings` in context.
 *
 * The key itself is lightweight and immutable — it carries no
 * resolved value, only the lookup key and optional positional arguments.
 * Resolution happens reactively inside `Text()` or `tr()`.
 *
 * Positional arguments use `{0}`, `{1}`, etc. placeholders in
 * translation strings.
 *
 * @example
 * Text(new LocalizedStringKey("hello"))
 * Text(new LocalizedStringKey("greeting", ["Alice"]))
 */
export class LocalizedStringKey {
    /** The property key to look up on the LocalizedStrings object. */
    readonly key: string
    /** Positional string arguments for {0}, {1}, etc. interpolation. */
    readonly args: string[]

    constructor(key: string, args?: string[]) {
        this.key = key
        this.args = args ?? []
    }

    /**
     * Resolve this key against a localized strings instance.
     *
     * Falls back to the key itself if no translation is found.
     * Interpolates positional {0}, {1}, etc. placeholders in a single pass
     * so that arg values are never re-scanned for later placeholders.
     */
    resolve(strings: LocalizedStrings): string {
        const template: string = strings.lookup(this.key) ?? this.key
        if (this.args.length === 0) {
            return template
        }
        const LBRACE: int = 123  // '{'
        const RBRACE: int = 125  // '}'
        const ZERO: int = 48     // '0'
        const NINE: int = 57     // '9'
        let result: string = ""
        let i: int = 0
        while (i < template.length) {
            if (template.charCodeAt(i) === LBRACE && i + 2 < template.length) {
                let j: int = i + 1
                let n: int = 0
                while (j < template.length) {
                    const cc: int = template.charCodeAt(j)
                    if (cc === RBRACE && j > i + 1) {
                        if (n < this.args.length) {
                            result = result + this.args[n]
                        }
                        i = j + 1
                        break
                    }
                    if (cc >= ZERO && cc <= NINE) {
                        n = n * 10 + (cc - ZERO)
                        j++
                    } else {
                        break
                    }
                }
                if (j < template.length && template.charCodeAt(j) === RBRACE) {
                    continue
                }
            }
            result = result + template.substring(i, i + 1)
            i++
        }
        return result
    }
}

/**
 * Provide localized strings to the subtree.
 *
 * Components that call `tr()` or render `Text(LocalizedStringKey)` within
 * this scope will resolve translations against the provided strings instance.
 *
 * When the locale changes, create a new LocalizedStrings instance and
 * wrap in a new `withLocalizedStrings()` call — the reactive memo system
 * will recompose all affected Text components.
 *
 * @example
 * withLocale(new Locale("zh-CN")) {
 *   withLocalizedStrings(new AppStringsZh()) {
 *     Text(trKey("hello"))  // renders "你好世界"
 *   }
 * }
 */
@memo
export function withLocalizedStrings(
    strings: LocalizedStrings,
    @memo content: () => void,
): void {
    contextLocalScope(LOCALIZED_STRINGS_KEY, strings, content)
}

/**
 * Get the current localized strings from context.
 * Returns undefined if no `withLocalizedStrings()` ancestor exists.
 */
@memo
export function ambientLocalizedStrings(): ReadableState<LocalizedStrings> | undefined {
    return contextLocal<LocalizedStrings>(LOCALIZED_STRINGS_KEY)
}

/**
 * Translate a key into the current locale's string.
 *
 * This is a `@memo` function — reads ambientLocalizedStrings()?.value
 * at the CALL site, creating a reactive subscription in the caller's
 * @memo scope. When locale changes, the caller auto-revalidates.
 *
 * Returns the key itself if no translation is available.
 *
 * @example
 * Text(tr("hello"))                    // simple key
 * Text(tr("greeting", ["Alice"]))      // with positional args
 */
@memo
export function tr(key: string, args?: string[]): string {
    const strings = ambientLocalizedStrings()?.value
    if (strings === undefined) {
        return key
    }
    return new LocalizedStringKey(key, args).resolve(strings)
}

/**
 * Translate a key using explicit strings (no context lookup).
 *
 * This is a plain function — safe to call from `remember()` blocks,
 * helper functions, data constructors, or anywhere `@memo` functions
 * are not allowed. For reactivity, ensure the *caller* reads a reactive
 * state so the whole expression re-evaluates on locale change.
 *
 * @example
 * function buildItems(strings: LocalizedStrings): Item[] {
 *     return [{ label: translate(strings, "hello") }]
 * }
 */
export function translate(strings: LocalizedStrings, key: string, args?: string[]): string {
    return new LocalizedStringKey(key, args).resolve(strings)
}

/**
 * Create a LocalizedStringKey.
 *
 * Unlike tr() which resolves immediately, trKey() returns a lightweight
 * key object. The key can be resolved later by calling resolve() with
 * a LocalizedStrings instance.
 */
export function trKey(key: string, args?: string[]): LocalizedStringKey {
    return new LocalizedStringKey(key, args)
}
