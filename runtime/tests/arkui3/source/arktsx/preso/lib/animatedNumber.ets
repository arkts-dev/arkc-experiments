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

import { memo } from "arkui.incremental.runtime.annotations"
import { Easing, rememberNumberTransition } from "arkui.incremental.runtime"
import { Color, Container, SizePolicy, Text, TextAlignment, TextOverflow } from "arktsx.ui"
import { currentSlideTheme } from "./theme"

// Count-up numbers: a stat's leading number counts from 0 to its target as the
// enclosing reveal fires. The parse/format helpers are pure (unit-tested); the
// reveal-synced component lives here so a slide's number animates on appearance.

/** A stat value split into its numeric target, trailing suffix, and precision. */
export interface ParsedStat {
    value: double
    suffix: string
    decimals: int
}

/**
 * Splits a stat string (`"92%"`, `"1,234"`, `"3.5x"`) into its numeric target,
 * remaining suffix, and fractional-digit count. Thousands separators are ignored.
 */
export function parseStatValue(raw: string): ParsedStat {
    let cleaned = ""
    for (let i = 0; i < raw.length; i++) {
        const c = raw.substring(i, i + 1)
        if (c != ",") cleaned += c
    }
    let numLen = 0
    let decimals = 0
    let sawDot = false
    while (numLen < cleaned.length) {
        const c = cleaned.substring(numLen, numLen + 1)
        if (c >= "0" && c <= "9") {
            numLen++
            if (sawDot) decimals++
        } else if (c == "." && !sawDot) {
            sawDot = true
            numLen++
        } else {
            break
        }
    }
    const numericPart = cleaned.substring(0, numLen)
    const suffix = cleaned.substring(numLen)
    return { value: Number.parseFloat(numericPart), suffix: suffix, decimals: decimals }
}

/** Formats a count-up value: thousands separators on the integer part (optional), then suffix. */
export function formatStatValue(n: double, decimals: int, suffix: string, groupThousands: boolean = true): string {
    const fixed = n.toFixed(decimals)
    const dot = fixed.indexOf(".")
    const intPart = dot >= 0 ? fixed.substring(0, dot) : fixed
    const fracPart = dot >= 0 ? fixed.substring(dot) : ""
    const grouped = groupThousands ? withThousandsSeparators(intPart) : intPart
    return grouped + fracPart + suffix
}

function withThousandsSeparators(intPart: string): string {
    let result = ""
    let count = 0
    for (let i = intPart.length - 1; i >= 0; i--) {
        result = intPart.substring(i, i + 1) + result
        count++
        if (count % 3 == 0 && i > 0) result = "," + result
    }
    return result
}

/**
 * A stat number that counts up to `target` when `revealed` flips true. The
 * progress value is read inside the content lambda so the number tracks the
 * animation; `suffix`/`decimals` come from [parseStatValue].
 */
@memo
export function CountUp(
    target: double,
    decimals: int,
    suffix: string,
    revealed: boolean,
    fontSize: int,
    color: Color,
): void {
    // The count must finish inside the exporters' 350ms post-reveal settle —
    // a still frame captured mid-count would freeze the column at the partial
    // value's width and clip the final digits.
    const progress = rememberNumberTransition(revealed, 300, Easing.EaseOut)
    const theme = currentSlideTheme()
    // Wrapped containers measure once (at the count's start), and a value that
    // grows past that measure wraps mid-number. Reserve the FINAL string's
    // width up front: digits ~0.64em each, plus fraction and suffix.
    const integerDigits: int = digitsOfInt(target)
    const finalChars = integerDigits + (decimals > 0 ? decimals + 1 : 0) + suffix.length
    const reservedWidth = Math.ceil(finalChars.toFloat() * fontSize.toFloat() * 0.64f).toInt()
    Container({ width: reservedWidth, heightPolicy: SizePolicy.Wrapped }) {
        Text(formatStatValue(progress.value * target, decimals, suffix, false), {
            fontSize: fontSize,
            color: color,
            fontFamily: theme.fontFamily,
            textAlign: TextAlignment.Center,
            maxLines: 1,
            textOverflow: TextOverflow.Overflow,
        })
    }
}

function digitsOfInt(value: double): int {
    let remaining = value
    let digits: int = 1
    while (remaining >= 10.0f.toDouble()) {
        remaining = remaining / 10.0f.toDouble()
        digits++
    }
    return digits
}
