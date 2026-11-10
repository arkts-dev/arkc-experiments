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

export function splitString(s: string, delimiter: string): string[] {
    if (delimiter.length === 0) {
        const result: string[] = []
        for (let i: int = 0; i < s.length; i++) {
            result.push(s.substring(i, i + 1))
        }
        return result
    }
    const result: string[] = []
    let start: int = 0
    while (start <= s.length) {
        const idx: int = s.indexOf(delimiter, start)
        if (idx === -1) {
            result.push(s.substring(start))
            break
        }
        result.push(s.substring(start, idx))
        start = idx + delimiter.length
    }
    return result
}

export function joinStrings(parts: string[], separator: string): string {
    if (parts.length === 0) return ""
    let result: string = parts[0]
    for (let i: int = 1; i < parts.length; i++) {
        result = result + separator + parts[i]
    }
    return result
}

export function formatNumber(value: number, suffix: string = ""): string {
    const s: string = value.toString()
    if (suffix.length === 0) return s
    return s + suffix
}

export function formatInt(value: int, suffix: string = ""): string {
    const s: string = value.toString()
    if (suffix.length === 0) return s
    return s + suffix
}

export function padStart(s: string, targetLength: int, padChar: string = " "): string {
    if (s.length >= targetLength) return s
    let result: string = s
    while (result.length < targetLength) {
        result = padChar + result
    }
    return result
}

export function padEnd(s: string, targetLength: int, padChar: string = " "): string {
    if (s.length >= targetLength) return s
    let result: string = s
    while (result.length < targetLength) {
        result = result + padChar
    }
    return result
}

/**
 * Replace all occurrences of `from` with `to` in string `s`.
 * Collects parts into an array and joins at the end to avoid
 * repeated string concatenation on the growing accumulator.
 */
export function replaceAll(s: string, from: string, to: string): string {
    const parts: string[] = []
    let i: int = 0
    while (i < s.length) {
        const idx: int = s.indexOf(from, i)
        if (idx === -1) {
            parts.push(s.substring(i))
            break
        }
        parts.push(s.substring(i, idx))
        parts.push(to)
        i = idx + from.length
    }
    return joinStrings(parts, "")
}

export function trimString(s: string): string {
    let start: int = 0
    let end: int = s.length
    while (start < end && (s.substring(start, start + 1) === " " || s.substring(start, start + 1) === "\t" || s.substring(start, start + 1) === "\n")) {
        start++
    }
    while (end > start && (s.substring(end - 1, end) === " " || s.substring(end - 1, end) === "\t" || s.substring(end - 1, end) === "\n")) {
        end--
    }
    return s.substring(start, end)
}
