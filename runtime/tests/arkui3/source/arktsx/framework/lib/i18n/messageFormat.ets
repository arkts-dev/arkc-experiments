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
import { pluralCategory, PluralCategory } from "./pluralRules"

const LBRACE: int = 123   // '{'
const RBRACE: int = 125   // '}'
const MINUS: int = 45     // '-'
const DOT: int = 46       // '.'
const EQUALS: int = 61    // '='
const ZERO: int = 48      // '0'
const NINE: int = 57      // '9'
const SPACE: int = 32     // ' '
const TAB: int = 9        // '\t'
const A_UPPER: int = 65   // 'A'
const Z_UPPER: int = 90   // 'Z'
const A_LOWER: int = 97   // 'a'
const Z_LOWER: int = 122  // 'z'

// Simplified ICU MessageFormat.
// Supports {name} placeholders and {count, plural, one{...} other{...}} blocks.
export function formatMessage(
    pattern: string,
    args: MessageArgs,
    locale: Locale,
): string {
    // Step 1: Resolve plural blocks
    let result: string = _resolvePlurals(pattern, args, locale)

    // Step 2: Simple {name} interpolation
    result = _interpolateSimple(result, args)

    return result
}

// Named arguments for message formatting. Keys are placeholder names.
export class MessageArgs {
    private keys: string[] = []
    private values: (number | string)[] = []

    set(key: string, value: number | string): void {
        for (let i: int = 0; i < this.keys.length; i++) {
            if (this.keys[i] === key) {
                this.values[i] = value
                return
            }
        }
        this.keys.push(key)
        this.values.push(value)
    }

    get(key: string): number | string | undefined {
        for (let i: int = 0; i < this.keys.length; i++) {
            if (this.keys[i] === key) {
                return this.values[i]
            }
        }
        return undefined
    }

    has(key: string): boolean {
        return this.get(key) !== undefined
    }

    // Get numeric value, or 0 if not found.
    getNumber(key: string): number {
        const val: number | string | undefined = this.get(key)
        if (val instanceof number) {
            return val
        }
        if (val instanceof string) {
            const n: number = _parseFloat(val)
            if (!isNaN(n)) return n
        }
        return 0
    }
}

function _parseFloat(s: string): number {
    // Simple parseFloat for MVP
    let result: number = 0
    let frac: number = 0
    let fracDiv: number = 1
    let inFrac: boolean = false
    let sign: number = 1
    let i: int = 0
    if (s.length > 0 && s.charCodeAt(0) === MINUS) {
        sign = -1
        i = 1
    }
    while (i < s.length) {
        const c: int = s.charCodeAt(i)
        if (c === DOT) {
            inFrac = true
        } else if (c >= ZERO && c <= NINE) {
            if (inFrac) {
                fracDiv *= 10
                frac = frac * 10 + (c - ZERO)
            } else {
                result = result * 10 + (c - ZERO)
            }
        }
        i++
    }
    return sign * (result + frac / fracDiv)
}

// ---------------------------------------------------------------------------
// Plural resolution
// ---------------------------------------------------------------------------

function _resolvePlurals(pattern: string, args: MessageArgs, locale: Locale): string {
    let result: string = ""
    let i: int = 0

    while (i < pattern.length) {
        const open: int = pattern.indexOf("{", i)
        if (open === -1) {
            result = result + pattern.substring(i)
            break
        }

        result = result + pattern.substring(i, open)

        const contentEnd: int = _findMatchingClose(pattern, open)
        if (contentEnd < 0) {
            result = result + "{"
            i = open + 1
            continue
        }

        const content: string = pattern.substring(open + 1, contentEnd)
        const pluralMatch: PluralMatch | undefined = _tryParsePlural(content)

        if (pluralMatch !== undefined) {
            const numValue: number = args.getNumber(pluralMatch.varName)
            const category: PluralCategory = pluralCategory(numValue, locale.tag)

            let selected: string | undefined = undefined
            const exactKey: string = "=" + numValue.toString()
            selected = _getForm(pluralMatch, exactKey)
            if (selected === undefined) {
                selected = _getForm(pluralMatch, category)
            }
            if (selected === undefined) {
                selected = _getForm(pluralMatch, PluralCategory.ONE)
            }
            if (selected === undefined) {
                selected = _getForm(pluralMatch, PluralCategory.OTHER)
            }

            if (selected !== undefined) {
                const subArgs: MessageArgs = new MessageArgs()
                subArgs.set(pluralMatch.varName, numValue)
                result = result + _interpolateSimple(selected, subArgs)
            }

            i = contentEnd + 1
        } else {
            result = result + "{" + content + "}"
            i = contentEnd + 1
        }
    }

    return result
}

interface PluralFormEntry {
    key: string    // "one", "other", "=0", etc.
    value: string  // the template for this form
}

interface PluralMatch {
    varName: string
    forms: PluralFormEntry[]
}

function _getForm(m: PluralMatch, key: string): string | undefined {
    for (let i: int = 0; i < m.forms.length; i++) {
        if (m.forms[i].key === key) return m.forms[i].value
    }
    return undefined
}

function _tryParsePlural(content: string): PluralMatch | undefined {
    // Pattern: varName, plural, form1{...} form2{...} ...
    const comma1: int = content.indexOf(",")
    if (comma1 === -1) return undefined
    const varName: string = _trim(content.substring(0, comma1))
    const rest: string = _trim(content.substring(comma1 + 1))

    const comma2: int = rest.indexOf(",")
    if (comma2 === -1) return undefined
    const keyword: string = _trim(rest.substring(0, comma2))
    if (keyword !== "plural") return undefined

    const formsStr: string = rest.substring(comma2 + 1)
    const forms: PluralFormEntry[] = _parsePluralForms(formsStr)

    if (forms.length === 0) return undefined

    const match: PluralMatch = { varName: varName, forms: forms }
    return match
}

function _parsePluralForms(s: string): PluralFormEntry[] {
    const forms: PluralFormEntry[] = []
    let i: int = 0
    const len: int = s.length

    while (i < len) {
        // Skip whitespace
        while (i < len && _isSpace(s.charCodeAt(i))) i++
        if (i >= len) break

        // Read form key
        const keyStart: int = i
        if (s.charCodeAt(i) === EQUALS) {
            i++
            while (i < len && _isDigitChar(s.charCodeAt(i))) i++
        } else {
            while (i < len && _isAlphaChar(s.charCodeAt(i))) i++
        }
        const key: string = s.substring(keyStart, i)

        // Skip whitespace before {
        while (i < len && _isSpace(s.charCodeAt(i))) i++
        if (i >= len || s.charCodeAt(i) !== LBRACE) break

        const value: string = _extractBraceContent(s, i)
        const entry: PluralFormEntry = { key: key, value: value }
        forms.push(entry)

        const close: int = _findMatchingClose(s, i)
        i = close >= 0 ? close + 1 : i + 1
    }

    return forms
}

// ---------------------------------------------------------------------------
// Simple interpolation
// ---------------------------------------------------------------------------

function _interpolateSimple(pattern: string, args: MessageArgs): string {
    let result: string = ""
    let i: int = 0

    while (i < pattern.length) {
        const open: int = pattern.indexOf("{", i)
        if (open === -1) {
            result = result + pattern.substring(i)
            break
        }

        result = result + pattern.substring(i, open)

        const close: int = pattern.indexOf("}", open + 1)
        if (close === -1) {
            result = result + pattern.substring(open)
            break
        }

        const key: string = _trim(pattern.substring(open + 1, close))
        const val: number | string | undefined = args.get(key)
        if (val !== undefined) {
            // @SuppressWarnings("union-call")
            result = result + val.toString()
        } else {
            result = result + "{" + key + "}"
        }

        i = close + 1
    }

    return result
}

// ---------------------------------------------------------------------------
// String utilities
// ---------------------------------------------------------------------------

function _extractBraceContent(s: string, open: int): string {
    if (s.charCodeAt(open) !== LBRACE) return "" // '{'
    const close: int = _findMatchingClose(s, open)
    if (close < 0) return ""
    return s.substring(open + 1, close)
}

function _findMatchingClose(s: string, open: int): int {
    if (s.charCodeAt(open) !== LBRACE) return -1 // '{'
    let depth: int = 1
    let pos: int = open + 1
    while (pos < s.length && depth > 0) {
        const c: int = s.charCodeAt(pos)
        if (c === LBRACE) depth++        // '{'
        else if (c === RBRACE) depth--   // '}'
        if (depth === 0) return pos
        pos++
    }
    return -1
}

function _trim(s: string): string {
    let start: int = 0
    let end: int = s.length
    while (start < end && _isSpace(s.charCodeAt(start))) start++
    while (end > start && _isSpace(s.charCodeAt(end - 1))) end--
    return s.substring(start, end)
}

function _isSpace(c: int): boolean {
    return c === 32 || c === 9  // space or tab
}

function _isDigitChar(c: int): boolean {
    return c >= ZERO && c <= NINE  // '0'..'9'
}

function _isAlphaChar(c: int): boolean {
    return (c >= 65 && c <= 90) || (c >= 97 && c <= 122)  // 'A'..'Z', 'a'..'z'
}
