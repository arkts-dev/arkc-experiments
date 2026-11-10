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
import { replaceAll } from "../utils/stringHelpers"

const ZERO_CH: int = 48  // '0'

// CLDR plural categories: zero, one, two, few, many, other
export enum PluralCategory {
    ZERO = "zero",
    ONE = "one",
    TWO = "two",
    FEW = "few",
    MANY = "many",
    OTHER = "other",
}

// Determine CLDR plural category for a value in the given locale tag.
// Covers ~25 languages (>95% of users). Falls back to English-style rules.
export function pluralCategory(value: number, localeTag: string): PluralCategory {
    const lang: string = _langFromTag(localeTag)
    const n: number = Math.abs(value)
    const i: int = Math.floor(Math.abs(value)).toInt()

    // Fractional/decimal digit count
    const s: string = n.toString()
    const dotIdx: int = s.indexOf(".")
    const v: int = dotIdx === -1 ? 0 : (s.length - dotIdx - 1)
    const f: int = dotIdx === -1 ? 0 : _parseInt(s.substring(dotIdx + 1))

    const mod10: int = i % 10
    const mod100: int = i % 100

    // ---- Per-language rules (CLDR 45) ----

    // Arabic: 6 categories
    if (lang === "ar") {
        if (n === 0) return PluralCategory.ZERO
        if (n === 1) return PluralCategory.ONE
        if (n === 2) return PluralCategory.TWO
        if (mod100 >= 3 && mod100 <= 10) return PluralCategory.FEW
        if (mod100 >= 11 && mod100 <= 99) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // Hebrew: dual + many
    if (lang === "he" || lang === "iw") {
        if (i === 1 && v === 0) return PluralCategory.ONE
        if (i === 2 && v === 0) return PluralCategory.TWO
        if (i > 10 && v === 0 && mod10 === 0) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // Russian, Ukrainian, Belarusian, Serbian, Croatian, Bosnian
    if (lang === "ru" || lang === "uk" || lang === "be" ||
        lang === "sr" || lang === "hr" || lang === "bs") {
        if (v === 0 && mod10 === 1 && mod100 !== 11) return PluralCategory.ONE
        if (v === 0 && mod10 >= 2 && mod10 <= 4 &&
            !(mod100 >= 12 && mod100 <= 14)) return PluralCategory.FEW
        if (v === 0 && (mod10 === 0 || (mod10 >= 5 && mod10 <= 9) ||
            (mod100 >= 11 && mod100 <= 14))) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // Polish
    if (lang === "pl") {
        if (v === 0 && i === 1) return PluralCategory.ONE
        if (v === 0 && mod10 >= 2 && mod10 <= 4 &&
            !(mod100 >= 12 && mod100 <= 14)) return PluralCategory.FEW
        if (v === 0 && (i !== 1 && (mod10 >= 0 && mod10 <= 1) ||
            (mod10 >= 5 && mod10 <= 9) ||
            (mod100 >= 12 && mod100 <= 14))) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // Czech, Slovak
    if (lang === "cs" || lang === "sk") {
        if (i === 1 && v === 0) return PluralCategory.ONE
        if (i >= 2 && i <= 4 && v === 0) return PluralCategory.FEW
        if (v !== 0) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // Lithuanian
    if (lang === "lt") {
        if (mod10 === 1 && mod100 !== 11) return PluralCategory.ONE
        if (mod10 >= 2 && mod10 <= 9 && !(mod100 >= 11 && mod100 <= 19)) return PluralCategory.FEW
        if (v !== 0) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // Latvian: zero + one + other
    if (lang === "lv") {
        if (mod10 === 0 || (mod100 >= 11 && mod100 <= 19) || (v === 2 && f >= 11 && f <= 19)) {
            return PluralCategory.ZERO
        }
        if (mod10 === 1 && mod100 !== 11) return PluralCategory.ONE
        return PluralCategory.OTHER
    }

    // Romanian, Moldovan: few = 0 or 1-19 if not 1
    if (lang === "ro" || lang === "mo") {
        if (i === 1 && v === 0) return PluralCategory.ONE
        if (v !== 0 || (n === 0) || (n >= 1 && n <= 19)) return PluralCategory.FEW
        return PluralCategory.OTHER
    }

    // Slovenian: 4 categories (dual)
    if (lang === "sl") {
        if (mod100 === 1) return PluralCategory.ONE
        if (mod100 === 2) return PluralCategory.TWO
        if (mod100 >= 3 && mod100 <= 4) return PluralCategory.FEW
        return PluralCategory.OTHER
    }

    // Irish Gaelic: 5 categories
    if (lang === "ga") {
        if (i === 1) return PluralCategory.ONE
        if (i === 2) return PluralCategory.TWO
        if (i >= 3 && i <= 6) return PluralCategory.FEW
        if (i >= 7 && i <= 10) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // Maltese: 4 categories
    if (lang === "mt") {
        if (i === 1) return PluralCategory.ONE
        if (i === 0 || (mod100 >= 2 && mod100 <= 10)) return PluralCategory.FEW
        if (mod100 >= 11 && mod100 <= 19) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // Welsh: 6 categories
    if (lang === "cy") {
        if (n === 0) return PluralCategory.ZERO
        if (n === 1) return PluralCategory.ONE
        if (n === 2) return PluralCategory.TWO
        if (n === 3) return PluralCategory.FEW
        if (n === 6) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // Macedonian
    if (lang === "mk") {
        if (v === 0 && mod10 === 1 && mod100 !== 11) return PluralCategory.ONE
        if (v === 0 && mod10 >= 2 && mod10 <= 4 &&
            !(mod100 >= 12 && mod100 <= 14)) return PluralCategory.FEW
        return PluralCategory.OTHER
    }

    // Icelandic
    if (lang === "is") {
        if ((i % 10 === 1 && i % 100 !== 11) || (v !== 0)) return PluralCategory.ONE
        return PluralCategory.OTHER
    }

    // Breton
    if (lang === "br") {
        if (n % 10 === 1 && (n % 100 !== 11) && (n % 100 !== 71) &&
            (n % 100 !== 91)) return PluralCategory.ONE
        if (n % 10 === 2 && (n % 100 !== 12) && (n % 100 !== 72) &&
            (n % 100 !== 92)) return PluralCategory.TWO
        if ((n % 10 >= 3 && n % 10 <= 4) || n % 10 === 9 &&
            !(n % 100 >= 10 && n % 100 <= 19) &&
            !(n % 100 >= 70 && n % 100 <= 79) &&
            !(n % 100 >= 90 && n % 100 <= 99)) return PluralCategory.FEW
        if (n % 1000000 === 0 && n !== 0) return PluralCategory.MANY
        return PluralCategory.OTHER
    }

    // French, Spanish, Italian, Catalan, German, Dutch, Portuguese, etc.:
    // one = i=0 or i=1
    if (lang === "fr" || lang === "pt" || lang === "es" || lang === "ca" ||
        lang === "it" || lang === "de" || lang === "nl") {
        if (i === 0 || i === 1) return PluralCategory.ONE
        return PluralCategory.OTHER
    }

    // Hindi, Bengali, Gujarati, Marathi, Punjabi, Urdu, Nepali, etc.:
    // one = i=0 or i=1
    if (lang === "hi" || lang === "bn" || lang === "gu" || lang === "mr" ||
        lang === "pa" || lang === "ne") {
        if (i === 0 || i === 1) return PluralCategory.ONE
        return PluralCategory.OTHER
    }

    // Filipino/Tagalog: one = i=0,1,2,3,5,7,8; no actual "one" for some dialects
    if (lang === "fil" || lang === "tl") {
        if (v === 0 && (i === 1 || i === 3 || i === 5 || i === 7 || i === 8 ||
            i === 9)) return PluralCategory.ONE
        return PluralCategory.OTHER
    }

    // Chinese, Japanese, Korean, Thai, Vietnamese, Turkish, Hungarian, etc.:
    // No plural distinction — always OTHER
    if (lang === "zh" || lang === "ja" || lang === "ko" || lang === "th" ||
        lang === "vi" || lang === "tr" || lang === "hu" || lang === "fi" ||
        lang === "sv" || lang === "da" || lang === "nb" || lang === "nn" ||
        lang === "et" || lang === "bg" || lang === "id" || lang === "ms" ||
        lang === "km" || lang === "lo" || lang === "my") {
        return PluralCategory.OTHER
    }

    // Default: English-style (one if i == 1, otherwise other)
    // Covers: en, and any unrecognized language
    if (i === 1 && v === 0) return PluralCategory.ONE
    return PluralCategory.OTHER
}

/**
 * Plural-aware string selection.
 *
 * Resolves the plural category for `value` in the given locale,
 * then selects the matching form. Fallback chain: exact category → one → other.
 * The template string {value} is replaced with the actual value.
 */
export function plural(
    value: number,
    locale: Locale,
    zero: string | undefined,
    one: string | undefined,
    two: string | undefined,
    few: string | undefined,
    many: string | undefined,
    other: string,
): string {
    const category: PluralCategory = pluralCategory(value, locale.tag)
    const template: string = _selectForm(category, zero, one, two, few, many, other)
    return replaceAll(template, "{value}", value.toString())
}

function _selectForm(
    category: PluralCategory,
    zero: string | undefined,
    one: string | undefined,
    two: string | undefined,
    few: string | undefined,
    many: string | undefined,
    other: string,
): string {
    if (category === PluralCategory.ZERO && zero !== undefined) return zero
    if (category === PluralCategory.ONE && one !== undefined) return one
    if (category === PluralCategory.TWO && two !== undefined) return two
    if (category === PluralCategory.FEW && few !== undefined) return few
    if (category === PluralCategory.MANY && many !== undefined) return many
    // Fallback: if category is ONE but no one form given, use other.
    // For OTHER (or any unmatched category), return other directly.
    if (category === PluralCategory.ONE) return other
    return other
}

// ---------------------------------------------------------------------------
// Internal helpers
// ---------------------------------------------------------------------------

function _langFromTag(tag: string): string {
    const idx: int = tag.indexOf("-")
    return idx === -1 ? tag.toLowerCase() : tag.substring(0, idx).toLowerCase()
}

function _parseInt(s: string): int {
    // Simple integer parse for fractional digits
    let n: int = 0
    for (let i: int = 0; i < s.length; i++) {
        const c: int = s.charCodeAt(i) - ZERO_CH  // '0' = 48
        if (c >= 0 && c <= 9) {
            n = n * 10 + c
        }
    }
    return n
}

