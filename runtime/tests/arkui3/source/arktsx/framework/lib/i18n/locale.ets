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

import { splitString } from "../utils/stringHelpers"

/**
 * Text direction for layout and paragraph rendering.
 */
export enum TextDirection {
    LTR,
    RTL,
}

/**
 * A BCP 47 language tag representing a locale.
 *
 * Supports tags like "en", "en-US", "zh-Hans-CN", "ar", "pt-BR".
 * Parses into language, optional script, and optional region components.
 *
 * @example
 * const locale = new Locale("zh-Hans-CN")
 * locale.language  // "zh"
 * locale.script    // "Hans"
 * locale.region    // "CN"
 */
export class Locale {
    /** Full BCP 47 tag, e.g. "en-US" */
    readonly tag: string
    /** ISO 639-1/2 language code, e.g. "en" */
    readonly language: string
    /** ISO 15924 script code, e.g. "Hans", "Hant". Undefined if not present. */
    readonly script: string | undefined
    /** ISO 3166-1 region code, e.g. "US", "CN". Undefined if not present. */
    readonly region: string | undefined

    constructor(tag: string) {
        this.tag = tag
        const parts = splitString(tag, "-")
        if (parts.length === 0) {
            this.language = "en"
            this.script = undefined
            this.region = undefined
            return
        }
        this.language = parts[0].toLowerCase()
        if (parts.length >= 2 && parts[1].length === 4) {
            // Second part is a 4-character script code (e.g. "Hans", "Hant", "Latn")
            this.script = parts[1]
            this.region = parts.length >= 3 ? parts[2].toUpperCase() : undefined
        } else {
            this.script = undefined
            this.region = parts.length >= 2 ? parts[1].toUpperCase() : undefined
        }
    }

    /** Create a Locale from a language code only. */
    static of(language: string): Locale {
        return new Locale(language)
    }

    /** Create a Locale from language and region codes. */
    static ofLanguageRegion(language: string, region: string): Locale {
        return new Locale(language + "-" + region)
    }

    /** Whether this locale exactly matches another by tag. */
    equals(other: Locale): boolean {
        return this.tag === other.tag
    }

    /** Whether this locale matches another by language code only. */
    matchesLanguage(other: Locale): boolean {
        return this.language === other.language
    }

    toString(): string {
        return this.tag
    }

    static readonly EN_US: Locale = new Locale("en-US")
    static readonly ZH_CN: Locale = new Locale("zh-Hans-CN")
    static readonly RU_RU: Locale = new Locale("ru-RU")
    static readonly DEFAULT: Locale = new Locale("en-US")
}

/**
 * Languages known to use right-to-left script.
 * Based on CLDR data. Covers all major RTL languages.
 */
const RTL_LANGUAGES: string[] = [
    "ar",  // Arabic
    "arc", // Aramaic
    "dv",  // Divehi
    "fa",  // Persian (Farsi)
    "ha",  // Hausa (also uses Latin, but Ajami is RTL)
    "he",  // Hebrew
    "iw",  // Hebrew (legacy code)
    "ji",  // Yiddish (legacy code)
    "ps",  // Pashto
    "sd",  // Sindhi
    "syr", // Syriac
    "ug",  // Uyghur
    "ur",  // Urdu
    "yi",  // Yiddish
]

function isRTLLanguage(language: string): boolean {
    for (let i: int = 0; i < RTL_LANGUAGES.length; i++) {
        if (RTL_LANGUAGES[i] === language) {
            return true
        }
    }
    return false
}

/**
 * Determine the text direction associated with a locale.
 * Returns TextDirection.RTL for Arabic, Hebrew, Persian, Urdu, etc.
 * Returns TextDirection.LTR for all other locales.
 */
export function textDirectionForLocale(locale: Locale): TextDirection {
    return isRTLLanguage(locale.language) ? TextDirection.RTL : TextDirection.LTR
}

/**
 * Detect text direction from the content of a string using Unicode block heuristics.
 * Checks for characters in the Arabic, Hebrew, Syriac, and Thaana Unicode blocks
 * (U+0590 through U+08FF) as well as Arabic presentation forms (U+FB1D through U+FEFF).
 *
 * @returns TextDirection.RTL if the text contains any RTL characters, otherwise TextDirection.LTR
 */
export function detectTextDirection(text: string): TextDirection {
    for (let i: int = 0; i < text.length; i++) {
        const cp: int = text.charCodeAt(i)
        // Hebrew block:       U+0590 - U+05FF
        // Arabic block:       U+0600 - U+06FF
        // Syriac block:       U+0700 - U+074F
        // Arabic Supplement:  U+0750 - U+077F
        // Thaana:             U+0780 - U+07BF
        // N'Ko:               U+07C0 - U+07FF
        // Samaritan:          U+0800 - U+083F
        // Mandaic:            U+0840 - U+085F
        // Syriac Supplement:  U+0860 - U+086F
        // Arabic Extended-B:  U+0870 - U+089F
        // Arabic Extended-A:  U+08A0 - U+08FF
        if (cp >= 0x0590 && cp <= 0x08FF) {
            return TextDirection.RTL
        }
        // Hebrew presentation forms:  U+FB1D - U+FB4F
        // Arabic presentation forms-A: U+FB50 - U+FDFF
        // Arabic presentation forms-B: U+FE70 - U+FEFF
        if (cp >= 0xFB1D && cp <= 0xFEFF) {
            return TextDirection.RTL
        }
    }
    return TextDirection.LTR
}

/**
 * Resolve the best locale from user-preferred locales against app-supported locales.
 *
 * Algorithm:
 *   1. Exact BCP 47 tag match
 *   2. Language + region + script match (if all three present)
 *   3. Language + region match
 *   4. Language-only match (first registered)
 *   5. Fallback to first supported locale
 *   6. Ultimate fallback to defaultLocale parameter
 *
 * @param preferredLocales User's preferred locales in priority order
 * @param supportedLocales App's supported locales
 * @param defaultLocale Fallback locale (defaults to en-US)
 * @returns The best matching supported locale
 */
export function resolveLocale(
    preferredLocales: Locale[],
    supportedLocales: Locale[],
    defaultLocale: Locale = Locale.DEFAULT,
): Locale {
    if (supportedLocales.length === 0) {
        return defaultLocale
    }

    for (let pi: int = 0; pi < preferredLocales.length; pi++) {
        const pref: Locale = preferredLocales[pi]

        // 1. Exact tag match
        for (let si: int = 0; si < supportedLocales.length; si++) {
            if (supportedLocales[si].tag === pref.tag) {
                return supportedLocales[si]
            }
        }

        // 2. Language + region + script match (all three present in both)
        if (pref.script !== undefined && pref.region !== undefined) {
            for (let si: int = 0; si < supportedLocales.length; si++) {
                const sup: Locale = supportedLocales[si]
                if (sup.language === pref.language &&
                    sup.region === pref.region &&
                    sup.script === pref.script) {
                    return sup
                }
            }
        }

        // 3. Language + region match
        if (pref.region !== undefined) {
            for (let si: int = 0; si < supportedLocales.length; si++) {
                const sup: Locale = supportedLocales[si]
                if (sup.language === pref.language && sup.region === pref.region) {
                    return sup
                }
            }
        }

        // 4. Language-only match (first registered)
        for (let si: int = 0; si < supportedLocales.length; si++) {
            if (supportedLocales[si].language === pref.language) {
                return supportedLocales[si]
            }
        }
    }

    // 5. Fallback to first supported locale
    return supportedLocales[0]
}
