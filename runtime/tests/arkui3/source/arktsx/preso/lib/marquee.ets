/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
import { periodicAnimation, rememberAnimatedState, TimeAnimation } from "arkui.incremental.runtime"
import {
    Color,
    Container,
    FontFamily,
    SizePolicy,
    Text,
    UseStyle,
    indents,
} from "arktsx.ui"

// Signage ticker: a full-bleed strip that rotates through items, showing one
// at a time in full. A text wider than its container trips layout validation,
// so instead of scrolling one overwide string an item longer than the strip is
// split on word boundaries into chunks that fit and the rotation walks them.

/** Glyph-width factor shared with CountUp's reserved width (digits ~0.64em). */
const GLYPH_WIDTH_FACTOR = 0.64

/** Splits one item into chunks of at most `charsPerChunk`, breaking at spaces when possible. */
export function splitMarqueeItem(item: string, charsPerChunk: int): string[] {
    if (item.length <= charsPerChunk) return [item]
    const parts: string[] = []
    let start = 0
    while (start < item.length) {
        let end = start + charsPerChunk
        if (end < item.length) {
            // Back off to the last space inside the window; hard-split when none.
            const space = item.lastIndexOf(" ", end)
            if (space > start) end = space
        } else {
            end = item.length
        }
        parts.push(item.substring(start, end))
        start = end < item.length && item.substring(end, end + 1) == " " ? end + 1 : end
    }
    return parts
}

/** Flattens items into display chunks: short items stay whole, long ones split. */
export function marqueeChunks(items: string[], charsPerChunk: int): string[] {
    const chunks: string[] = []
    for (let i = 0; i < items.length; i++) {
        const item = items[i].trim()
        if (item.length == 0) continue
        const parts = splitMarqueeItem(item, charsPerChunk)
        for (let j = 0; j < parts.length; j++) chunks.push(parts[j])
    }
    return chunks
}

/**
 * The ticker strip. `width` is the design-space width available to the strip
 * (the chunk-size budget derives from it); `dwellMs` is how long each chunk
 * stays on screen before the rotation advances.
 */
@memo
export function Marquee(items: string[], width: double, fontSize: int, color: Color, fontFamily: FontFamily, dwellMs: int = 4000): void {
    const rawChunk = (width / (fontSize.toDouble() * GLYPH_WIDTH_FACTOR)).toInt()
    const charsPerChunk: int = rawChunk > 20 ? rawChunk : 20
    const chunks = marqueeChunks(items, charsPerChunk)
    if (chunks.length == 0) chunks.push(" ")
    const chunkCount: int = chunks.length
    const tick = rememberAnimatedState((): TimeAnimation<int> => periodicAnimation(dwellMs > 250 ? dwellMs : 4000, (count: long): int => {
        return (count % chunkCount).toInt()
    }))
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: Color.Transparent,
    }) {
        UseStyle({ padding: indents(0, 8, 0, 8) })
        Text(chunks[tick.value], {
            fontSize: fontSize,
            color: color,
            fontFamily: fontFamily,
            maxLines: 1,
        })
    }
}
