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
import { RepeatByArray, toCallsiteID } from "arkui.incremental.runtime"
import {
    Alignment,
    Column,
    Container,
    HorizontalAlignment,
    Image,
    ImageFit,
    indents,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    Text,
    VerticalAlignment,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"
import { currentSlideTheme } from "./theme"
import { HighlightedText, HighlightedTextMode, StatChip } from "./dense"

// Report-deck composition atoms — the recurring beats of Chinese corporate
// status decks beyond the dense scaffolds: evidence walls of screenshots,
// the figure-over-caption-columns evolution slide, and the journey-diagram
// kit (node tiles, takeaways, corner legend).

/**
 * A row of same-size framed screenshots — the "we shipped this" evidence wall
 * (phone screenshots especially). Renders `urls` left-to-right at the given
 * size; pair with a caption column above or below.
 */
@memo
export function ScreenshotWall(urls: Array<string>, itemWidth: int, itemHeight: int): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: 7,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        horizontalAlignment: HorizontalAlignment.Start,
    }) {
        RepeatByArray(urls, (url: string, index: int): int => toCallsiteID(`${url}|${index}`),
            (url: string, index: int): void => {
                Image(url, {
                    width: itemWidth,
                    height: itemHeight,
                    imageFit: ImageFit.Cover,
                    corners: RoundedCorners.dp(theme.radius),
                })
            })
    }
}

/** One caption column of a [FigureColumns] — chip + accent title + body lines. */
export interface FigureColumn {
    /** Optional stat chip pinned above the title ("" renders none). */
    chip: string
    /** Accent-colored bold subheader. */
    title: string
    /** Body lines at caption size; 【…】 runs render in the accent color. */
    lines: Array<string>
}

/**
 * The evolution slide: one wide figure band over N aligned caption columns —
 * the "three eras / three phases" beat of status decks. Each column carries
 * an optional stat chip, an accent subheader, and wrapping body lines.
 */
@memo
export function FigureColumns(figure: string, bandHeight: int, columns: Array<FigureColumn>, size: int = 0): void {
    const theme = currentSlideTheme()
    const textSize = size > 0 ? size : theme.captionSize
    Column({
        contentGap: 12,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Image(figure, {
            widthPolicy: SizePolicy.Stretched,
            height: bandHeight,
            imageFit: ImageFit.Contain,
            corners: RoundedCorners.dp(theme.radius),
        })
        Row({
            contentGap: 16,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            RepeatByArray(columns, (column: FigureColumn, index: int): int => toCallsiteID(`${column.chip}|${column.title}|${index}`),
                (column: FigureColumn, index: int): void => {
                    Column({
                        contentGap: 8,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                    }) {
                        if (column.chip != "") {
                            StatChip(column.chip)
                        }
                        Text(column.title, { fontSize: textSize, color: theme.accent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
                        RepeatByArray(column.lines, (line: string, lineIndex: int): int => toCallsiteID(`${line}|${lineIndex}`),
                            (line: string, lineIndex: int): void => {
                                HighlightedText(line, textSize, theme.textSecondary, HighlightedTextMode.Paragraph)
                            })
                    }
                })
        }
    }
}

/** A small hairline node tile — the input/output stations of a journey diagram. */
@memo
export function NodeTile(label: string): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(4),
        padding: indents(10, 8),
        alignment: Alignment.Center,
    }) {
        Text(label, { fontSize: theme.captionSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
    }
}

/**
 * A takeaway block — the numbered callouts pinned over a journey diagram's
 * side rails: a bold lead line ("1. Ready-to-use out of the box") over muted
 * detail lines.
 */
@memo
export function Takeaway(lead: string, lines: Array<string>): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Text(lead, { fontSize: theme.captionSize, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD })
        RepeatByArray(lines, (line: string, index: int): int => toCallsiteID(`${line}|${index}`),
            (line: string, index: int): void => {
                Text(line, { fontSize: theme.captionSize, color: theme.textSecondary, fontFamily: theme.fontFamily })
            })
    }
}

/** A tiny muted corner legend — `Tool · Skill · Agent` under a journey diagram. */
@memo
export function LegendRow(labels: Array<string>): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: 18,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        horizontalAlignment: HorizontalAlignment.End,
        verticalAlignment: VerticalAlignment.Center,
    }) {
        RepeatByArray(labels, (label: string, index: int): int => toCallsiteID(`${label}|${index}`),
            (label: string, index: int): void => {
                Text(label, { fontSize: theme.captionSize, color: theme.textMuted, fontFamily: theme.fontFamily })
            })
    }
}
