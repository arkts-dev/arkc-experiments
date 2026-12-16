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

// Options for number formatting.
export interface NumberFormatOptions {
    // Minimum fraction digits (default: 0).
    // @SuppressWarnings("optional-interface-property")
    minimumFractionDigits?: int
    // Maximum fraction digits (default: minimumFractionDigits or 3).
    // @SuppressWarnings("optional-interface-property")
    maximumFractionDigits?: int
}

// Format a number with locale-aware grouping and decimal separators.
export function formatNumber(value: number, locale: Locale, options?: NumberFormatOptions): string {
    const fmt: NumberFormat = _numberFormatForLocale(locale)

    const minFrac: int = options?.minimumFractionDigits ?? 0
    const maxFrac: int = options?.maximumFractionDigits ??
        (minFrac > 0 ? minFrac : _fractionDigits(value))

    return _formatNumberImpl(Math.abs(value), value < 0, fmt, minFrac, maxFrac)
}

// Format a currency amount.
export function formatCurrency(amount: number, currencyCode: string, locale: Locale): string {
    const symbol: string = _currencySymbol(currencyCode)
    const formatted: string = formatNumber(amount, locale, {
        minimumFractionDigits: 2,
        maximumFractionDigits: 2,
    })

    if (_isCurrencySuffixLocale(locale.language)) {
        return formatted + " " + symbol
    }
    return symbol + formatted
}

function _isCurrencySuffixLocale(lang: string): boolean {
    const suffixes: string[] = ["de", "fr", "es", "it", "pt", "nl", "fi",
        "sv", "nb", "da", "ru", "pl", "cs", "sk"]
    for (let i: int = 0; i < suffixes.length; i++) {
        if (suffixes[i] === lang) return true
    }
    return false
}

function _currencySymbol(code: string): string {
    const upper: string = code.toUpperCase()
    if (upper === "USD") return "$"
    if (upper === "EUR") return "€"
    if (upper === "GBP") return "£"
    if (upper === "JPY" || upper === "CNY") return "¥"
    if (upper === "RUB") return "₽"
    if (upper === "KRW") return "₩"
    if (upper === "INR") return "₹"
    if (upper === "BRL") return "R$"
    return upper
}

// Format a Date as a localized string.
// Supports styles: "short", "medium" (default), "long", "full", "iso".
export function formatDate(date: Date, locale: Locale, style?: string): string {
    const st: string = style ?? "medium"
    return _formatDateImpl(date, locale, st)
}

function _formatDateImpl(d: Date, locale: Locale, st: string): string {
    if (st === "iso") {
        return _pad2(d.getFullYear().toInt()) + "-" +
            _pad2((d.getMonth() + 1).toInt()) + "-" +
            _pad2(d.getDate().toInt())
    }
    // "short" and "medium" use abbreviated; "long" and "full" use full names
    const abbreviated: boolean = st === "short" || st === "medium"
    const monthNames: string[] = _monthNamesForLocale(locale, abbreviated)
    const dayNames: string[] = _dayNamesForLocale(locale, abbreviated)

    const month: string = monthNames[d.getMonth().toInt()]
    const day: string = d.getDate().toString()
    const year: string = d.getFullYear().toString()

    if (st === "short") {
        return _pad2((d.getMonth() + 1).toInt()) + "/" + _pad2(d.getDate().toInt()) +
            "/" + (d.getFullYear() % 100).toString()
    }
    if (st === "long") {
        return month + " " + day + ", " + year
    }
    if (st === "full") {
        const dayName: string = dayNames[d.getDay().toInt()]
        return dayName + ", " + month + " " + day + ", " + year
    }
    // medium (default)
    return month + " " + day + ", " + year
}

// Format a percentage.
export function formatPercent(value: number, locale: Locale, fractionDigits: int = 0): string {
    return formatNumber(value * 100, locale, {
        minimumFractionDigits: fractionDigits,
        maximumFractionDigits: fractionDigits,
    }) + "%"
}

// ---------------------------------------------------------------------------
// Number format internals
// ---------------------------------------------------------------------------

interface NumberFormat {
    decimal: string
    group: string
    groupSizes: int[]
}

function _numberFormatForLocale(locale: Locale): NumberFormat {
    const lang: string = locale.language.toLowerCase()

    // Indian numbering: first 3, then 2
    if (lang === "hi" || lang === "bn" || lang === "gu" || lang === "mr" ||
        lang === "pa" || lang === "ne") {
        return { decimal: ".", group: ",", groupSizes: [3, 2] }
    }

    // European: comma decimal, space grouping
    if (_isEuropeanNumberLocale(lang)) {
        return { decimal: ",", group: " ", groupSizes: [3] }
    }

    // Default English-style: dot decimal, comma grouping
    return { decimal: ".", group: ",", groupSizes: [3] }
}

function _isEuropeanNumberLocale(lang: string): boolean {
    const list: string[] = ["de", "fr", "es", "it", "pt", "nl", "fi", "sv",
        "nb", "da", "ru", "uk", "pl", "cs", "sk", "ro", "hu", "bg", "sr",
        "hr", "tr", "el"]
    for (let i: int = 0; i < list.length; i++) {
        if (list[i] === lang) return true
    }
    return false
}

function _formatNumberImpl(
    absValue: number,
    negative: boolean,
    fmt: NumberFormat,
    minFrac: int,
    maxFrac: int,
): string {
    const intPart: string = _integerPart(absValue, fmt)
    let fracPart: string = _fractionPart(absValue, minFrac, maxFrac)
    if (fracPart.length > 0) {
        fracPart = fmt.decimal + fracPart
    }
    return (negative ? "-" : "") + intPart + fracPart
}

function _integerPart(value: number, fmt: NumberFormat): string {
    if (value < 1) return "0"

    let digits: string = Math.floor(value).toString()
    const dotIdx: int = digits.indexOf(".")
    if (dotIdx >= 0) {
        digits = digits.substring(0, dotIdx)
    }

    const parts: string[] = []
    let pos: int = digits.length
    let groupIdx: int = 0

    while (pos > 0) {
        const size: int = groupIdx < fmt.groupSizes.length
            ? fmt.groupSizes[groupIdx]
            : fmt.groupSizes[fmt.groupSizes.length - 1]
        const start: int = pos - size
        if (start < 0) {
            parts.push(digits.substring(0, pos))
            break
        }
        parts.push(digits.substring(start, pos))
        pos = start
        groupIdx++
    }

    // Build result in reverse (parts are right-to-left)
    let result: string = parts[parts.length - 1]
    for (let i: int = parts.length - 2; i >= 0; i--) {
        result = result + fmt.group + parts[i]
    }
    return result
}

function _fractionPart(value: number, minDigits: int, maxDigits: int): string {
    if (maxDigits <= 0) return ""

    const s: string = value.toString()
    const dotIdx: int = s.indexOf(".")
    let frac: string = dotIdx === -1 ? "" : s.substring(dotIdx + 1)

    if (frac.length > maxDigits) {
        frac = frac.substring(0, maxDigits)
    }
    while (frac.length < minDigits) {
        frac = frac + "0"
    }

    return frac
}

function _fractionDigits(value: number): int {
    const s: string = value.toString()
    const dotIdx: int = s.indexOf(".")
    return dotIdx === -1 ? 0 : s.length - dotIdx - 1
}

// ---------------------------------------------------------------------------
// Date format internals
// ---------------------------------------------------------------------------

function _pad2(n: int): string {
    const s: string = n.toString()
    return s.length === 1 ? "0" + s : s
}

function _monthNamesForLocale(locale: Locale, abbreviated: boolean): string[] {
    const lang: string = locale.language.toLowerCase()
    if (lang === "zh" || lang === "ja" || lang === "ko") {
        if (abbreviated) {
            return ["1月", "2月", "3月", "4月", "5月", "6月",
                    "7月", "8月", "9月", "10月", "11月", "12月"]
        }
        return ["一月", "二月", "三月", "四月", "五月", "六月",
                "七月", "八月", "九月", "十月", "十一月", "十二月"]
    }
    if (abbreviated) {
        return ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    }
    return ["January", "February", "March", "April", "May", "June",
            "July", "August", "September", "October", "November", "December"]
}

function _dayNamesForLocale(locale: Locale, abbreviated: boolean): string[] {
    if (abbreviated) {
        return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    }
    return ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
}
