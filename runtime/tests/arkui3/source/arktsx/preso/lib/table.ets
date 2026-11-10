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
import { RepeatByArray } from "arkui.incremental.runtime"
import { FontStyle } from "arktsx.graphics"
import {
    Color,
    Column,
    Container,
    indents,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    Text,
    TextAlignment,
} from "arktsx.ui"
import { RevealDirection, RevealFrom } from "./fragment"
import { SlideHeader } from "./slides"
import { currentSlideTheme } from "./theme"

/** Tables for slides: header + zebra-striped body rows in a themed card; `Table` is the panel, `TableSlide` adds the header and reveals rows. */

// A fixed table face — bodySize (26) is too large for a dense matrix and wraps
// long labels ("audio comments") into uneven rows. Tables with many rows
// (resource budgets, feature matrices) step down to compact metrics so the
// card still fits a slide body; the threshold leaves zebra tables untouched.
const TABLE_FONT_SIZE: int = 22
const TABLE_FONT_SIZE_COMPACT: int = 18
const COMPACT_ROW_THRESHOLD: int = 8

/** Whether a body row index is in the highlight set (whole-row accent tint). */
function isHighlightedRow(index: int, highlightRows: Array<int> | undefined): boolean {
    if (highlightRows === undefined) return false
    for (let i = 0; i < highlightRows.length; i++) {
        if (highlightRows[i] == index) return true
    }
    return false
}

/**
 * One cell's text: muted label or primary data.
 *
 * Headers are set in the body's own ink rather than the accent. A table's header
 * is a label row, and a red header line at the top of every table competes with
 * the slide's one accent — the title bar — for the same job. Weight carries the
 * header instead: bold above the rule, regular below it.
 */
@memo
function CellText(cell: string, isHeader: boolean, muted: boolean, align: TextAlignment, fontSize: int): void {
    const theme = currentSlideTheme()
    Text(cell, {
        fontSize: fontSize,
        color: muted ? theme.textSecondary : theme.textPrimary,
        fontStyle: isHeader ? FontStyle.BOLD : FontStyle.NORMAL,
        widthPolicy: SizePolicy.Stretched,
        textAlign: align,
    })
}

/** One cell's content: every column is left-aligned — tables read down a column edge, not a ragged centre line. */
@memo
function TableCell(cell: string, isHeader: boolean, isLabel: boolean, compact: boolean): void {
    const vPad = compact ? 6 : 10
    if (isLabel) {
        Container({
            width: 220.0,
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(16, vPad, 16, vPad),
        }) {
            CellText(cell, isHeader, true, TextAlignment.Start, compact ? TABLE_FONT_SIZE_COMPACT : TABLE_FONT_SIZE)
        }
    } else {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(16, vPad, 16, vPad),
        }) {
            CellText(cell, isHeader, false, TextAlignment.Start, compact ? TABLE_FONT_SIZE_COMPACT : TABLE_FONT_SIZE)
        }
    }
}

/** One table row: the background spans the whole row so a highlight reads as one stripe. */
@memo
function TableRow(cells: Array<string>, isHeader: boolean, background: Color, compact: boolean): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: background,
    }) {
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            RepeatByArray(cells, (cell: string, index: int): int => index,
                (cell: string, index: int): void => {
                    TableCell(cell, isHeader, index == 0, compact)
                })
        }
    }
}

/** The themed surface card holding the header + body rows; `startAt > 0` reveals body rows in turn. */
@memo
function TableCard(header: Array<string>, rows: Array<Array<string>>, startAt: int, highlightRows?: Array<int>): void {
    const theme = currentSlideTheme()
    const compact = rows.length >= COMPACT_ROW_THRESHOLD
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: theme.surface,
        stroke: stroke(1, theme.surfaceBorder),
        corners: RoundedCorners.dp(theme.radius),
        clippable: true,
    }) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            TableRow(header, true, theme.surface, compact)
            Container({
                widthPolicy: SizePolicy.Stretched,
                height: 1,
                backgroundColor: theme.surfaceBorder,
            })
            RepeatByArray(rows, (row: Array<string>, index: int): int => index,
                (row: Array<string>, index: int): void => {
                    // Highlighted rows get a whole-row accent tint; the rest zebra.
                    // A highlighted row is a tonal container, not a translucent
                    // accent: `primaryContainer` is the accent's own hue a tone band
                    // away, so it reads whatever the deck's lightness. The zebra band
                    // takes the third surface rung rather than a border colour at 28%,
                    // which is a hairline pretending to be a fill.
                    const background = isHighlightedRow(index, highlightRows)
                        ? theme.primaryContainer
                        : (index % 2 == 0 ? theme.surface : theme.surfaceAlt)
                    if (startAt > 0) {
                        RevealFrom(startAt + index, RevealDirection.Fade) {
                            TableRow(row, false, background, compact)
                        }
                    } else {
                        TableRow(row, false, background, compact)
                    }
                })
        }
    }
}

/** A plain table (header + zebra rows), dropped into any slide body. */
@memo
export function Table(header: Array<string>, rows: Array<Array<string>>, highlightRows?: Array<int>): void {
    TableCard(header, rows, 0, highlightRows)
}

/** Full-slide table: themed background + optional header, body rows revealed in turn. */
@memo
export function TableSlide(
    title: string,
    header: Array<string>,
    rows: Array<Array<string>>,
    kicker: string = "",
    subtitle: string = "",
    startAt: int = 0,
    highlightRows?: Array<int>,
): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.background,
        padding: indents(theme.gutter),
    }) {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            SlideHeader(title, kicker, subtitle)
            TableCard(header, rows, startAt, highlightRows)
        }
    }
}
