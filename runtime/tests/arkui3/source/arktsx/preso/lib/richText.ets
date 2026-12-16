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
import { memoize, RepeatByArray } from "arkui.incremental.runtime"
import { FontStyle } from "arktsx.graphics"
import {
    Color,
    FontFamily,
    SizePolicy,
    Text,
    TextFragment,
} from "arktsx.ui"
import { currentSlideTheme } from "./theme"

/** Inline rich text: `RichText` parses light markup into styled runs; `RichRuns` renders pre-built runs. */

export interface RichSegment {
    text: string
    // @SuppressWarnings("optional-interface-property")
    bold?: boolean
    // @SuppressWarnings("optional-interface-property")
    italic?: boolean
    // @SuppressWarnings("optional-interface-property")
    code?: boolean
    // @SuppressWarnings("optional-interface-property")
    underline?: boolean
    /** Explicit color for this run; overrides the line color and the code accent. */
    // @SuppressWarnings("optional-interface-property")
    color?: Color
    /** Explicit size for this run; overrides the line size. */
    // @SuppressWarnings("optional-interface-property")
    fontSize?: int
}

function segment(text: string, bold: boolean, italic: boolean, code: boolean, underline: boolean): RichSegment {
    return { text: text, bold: bold, italic: italic, code: code, underline: underline }
}

// The framework's markdown.ets parseInline tokenizes the same **bold**/*italic*/
// /`code` markers, but its block parser neither models __underline__ nor per-run
// color/fontSize, so preso keeps this single-line parser rather than reuse it
// (extending the markdown segment model would be a worse abstraction here).
/** Splits markup into styled runs. Pure — unit-tested. */
export function parseRichText(text: string): Array<RichSegment> {
    const segments: Array<RichSegment> = []
    let plain = ""
    let i = 0
    while (i < text.length) {
        let matched = false
        // Longest markers first so `**` wins over `*`.
        if (i + 1 < text.length && text.substring(i, i + 2) == "**") {
            const end = text.indexOf("**", i + 2)
            if (end >= 0) {
                if (plain != "") { segments.push(segment(plain, false, false, false, false)); plain = "" }
                segments.push(segment(text.substring(i + 2, end), true, false, false, false))
                i = end + 2
                matched = true
            }
        }
        if (!matched && i + 1 < text.length && text.substring(i, i + 2) == "__") {
            const end = text.indexOf("__", i + 2)
            if (end >= 0) {
                if (plain != "") { segments.push(segment(plain, false, false, false, false)); plain = "" }
                segments.push(segment(text.substring(i + 2, end), false, false, false, true))
                i = end + 2
                matched = true
            }
        }
        if (!matched && text.substring(i, i + 1) == "`") {
            const end = text.indexOf("`", i + 1)
            if (end >= 0) {
                if (plain != "") { segments.push(segment(plain, false, false, false, false)); plain = "" }
                segments.push(segment(text.substring(i + 1, end), false, false, true, false))
                i = end + 1
                matched = true
            }
        }
        if (!matched && text.substring(i, i + 1) == "*") {
            const end = text.indexOf("*", i + 1)
            if (end >= 0) {
                if (plain != "") { segments.push(segment(plain, false, false, false, false)); plain = "" }
                segments.push(segment(text.substring(i + 1, end), false, true, false, false))
                i = end + 1
                matched = true
            }
        }
        if (!matched) {
            plain += text.substring(i, i + 1)
            i++
        }
    }
    if (plain != "") {
        segments.push(segment(plain, false, false, false, false))
    }
    return segments
}

@memo
function RichSegmentText(segment: RichSegment, fontSize: int, color: Color, fontFamily: FontFamily): void {
    const theme = currentSlideTheme()
    let fontStyle = FontStyle.NORMAL
    if (segment.bold === true && segment.italic === true) fontStyle = FontStyle.BOLD_ITALIC
    else if (segment.bold === true) fontStyle = FontStyle.BOLD
    else if (segment.italic === true) fontStyle = FontStyle.ITALIC
    TextFragment(segment.text, {
        fontSize: segment.fontSize ?? fontSize,
        color: segment.color ?? (segment.code === true ? theme.accentAlt : color),
        fontStyle: fontStyle,
        underline: segment.underline,
        fontFamily: fontFamily,
    })
}

/** One line of pre-built [RichSegment] runs (the API path — per-run `color`/`fontSize`). */
@memo
export function RichRuns(segments: Array<RichSegment>, fontSize: int, color: Color, fontFamily: FontFamily = FontFamily.Default): void {
    // One wrapping Text with fragment spans (the framework's markdown shape) so a
    // multi-run line wraps as a unit instead of clipping at the container edge.
    Text("", {
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        RepeatByArray(segments, (s: RichSegment, index: int): int => index,
            (s: RichSegment, index: int): void => {
                RichSegmentText(s, fontSize, color, fontFamily)
            })
    }
}

/** One line of markup, rendered as styled runs. */
@memo
export function RichText(text: string, fontSize: int, color: Color, fontFamily: FontFamily = FontFamily.Default): void {
    const segments = memoize((): Array<RichSegment> => parseRichText(text))
    RichRuns(segments, fontSize, color, fontFamily)
}
