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

import { Locale } from "./locale"

/**
 * Base class for locale-specific string resources.
 *
 * Applications subclass this for each supported locale, implementing
 * `get(key)` to return translated strings. The Phase 4 code generation
 * tool can auto-generate these subclasses from ARB files.
 *
 * @example
 * class StringsEn extends LocalizedStrings {
 *   getLocale(): Locale { return Locale.EN_US }
 *   lookup(key: string): string | undefined {
 *     switch (key) {
 *       case "hello": return "Hello World"
 *       case "greeting": return "Hello, {0}"
 *       default: return undefined
 *     }
 *   }
 * }
 *
 * class StringsZh extends LocalizedStrings {
 *   getLocale(): Locale { return Locale.ZH_CN }
 *   lookup(key: string): string | undefined {
 *     switch (key) {
 *       case "hello": return "你好世界"
 *       case "greeting": return "你好, {0}"
 *       default: return undefined
 *     }
 *   }
 * }
 */
export abstract class LocalizedStrings {
    /** The locale for which these strings are written. */
    abstract getLocale(): Locale

    /**
     * Look up a translation by key.
     * Returns undefined if the key is not found (caller falls back to the key itself).
     * Returned strings may contain `{0}`, `{1}`, etc. placeholders for interpolation.
     */
    abstract lookup(key: string): string | undefined
}

/**
 * A delegate that knows which locales it supports and loads
 * the appropriate `LocalizedStrings` for each.
 *
 * The delegate pattern separates resource loading from tree building,
 * allowing multiple translation sources to coexist.
 *
 * @example
 * class MyAppDelegate extends LocalizedStringsDelegate<AppStrings> {
 *   isSupported(locale: Locale): boolean {
 *     return locale.language === "en" || locale.language === "zh"
 *   }
 *   load(locale: Locale): AppStrings {
 *     return locale.language === "zh" ? new AppStringsZh() : new AppStringsEn()
 *   }
 * }
 */
export abstract class LocalizedStringsDelegate<T extends LocalizedStrings> {
    /** Whether this delegate supports the given locale. */
    abstract isSupported(locale: Locale): boolean

    /** Synchronously load strings for the locale. */
    abstract load(locale: Locale): T

    /**
     * Whether this delegate should reload when the locale changes.
     * Default: false.
     */
    shouldReload(oldLocale: Locale, newLocale: Locale): boolean {
        return false
    }
}

/**
 * Base class for async-loadable string delegates (e.g., network-loaded bundles).
 */
export abstract class AsyncLocalizedStringsDelegate<T extends LocalizedStrings>
    extends LocalizedStringsDelegate<T> {
    /** Load strings asynchronously for the given locale. */
    abstract loadAsync(locale: Locale): Promise<T>
}
