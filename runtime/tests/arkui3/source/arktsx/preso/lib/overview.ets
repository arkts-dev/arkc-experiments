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
import { MutableState, remember, RepeatByArray } from "arkui.incremental.runtime"
import {
    Alignment,
    Color,
    Column,
    Container,
    HorizontalAlignment,
    Row,
    SizePolicy,
    Text,
} from "arktsx.ui"
import { PointerEvent } from "arktsx.graphics"
import { PresoDeck } from "./deck"
import { SlideCursor } from "./presentation"

const OVERVIEW_COLUMNS: int = 3

/**
 * Slide overview grid (O key): one cell per slide, current slide highlighted,
 * click to jump. Rendered in screen space over the stage.
 */
@memo
export function SlideOverview(deck: PresoDeck, cursor: MutableState<SlideCursor>): void {
    // int division truncates, so (n + c - 1) / c computes ceil(n / c)
    const rowCount: int = (deck.slideCount + OVERVIEW_COLUMNS - 1) / OVERVIEW_COLUMNS
    const rows: Array<int> = remember((): Array<int> => rangeBelow(rowCount))
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: Color.rgba(12, 12, 16, 235),
        zOrder: 300,
        alignment: Alignment.Center,
    }) {
        Column({
            contentGap: 10,
            contentHorizontalAlignment: HorizontalAlignment.Center,
        }) {
            RepeatByArray(rows, (row: int) => row, (row: int) => {
                OverviewRow(deck, cursor, row)
            })
        }
    }
}

@memo
function OverviewRow(deck: PresoDeck, cursor: MutableState<SlideCursor>, row: int): void {
    const indices: Array<int> = remember((): Array<int> => rowIndices(row, deck.slideCount))
    Row({ contentGap: 10 }) {
        RepeatByArray(indices, (index: int) => index, (index: int) => {
            OverviewCell(deck, cursor, index)
        })
    }
}

@memo
function OverviewCell(deck: PresoDeck, cursor: MutableState<SlideCursor>, index: int): void {
    const slide = deck.slideAt(index)
    const current = cursor.value.slideIndex == index
    Container({
        width: 280,
        height: 158,
        alignment: Alignment.LeftTop,
        backgroundColor: current ? Color.rgb(40, 90, 220) : Color.gray(48),
        onClick: (event: PointerEvent): void => {
            cursor.value = cursor.value.atSlide(index, deck)
        },
    }) {
        Text(`${(index + 1).toString()}. ${slide.title}`, {
            fontSize: 14,
            color: Color.White,
        })
    }
}

function rangeBelow(count: int): Array<int> {
    const result = new Array<int>()
    for (let i = 0; i < count; i++) {
        result.push(i)
    }
    return result
}

function rowIndices(row: int, slideCount: int): Array<int> {
    const start = row * OVERVIEW_COLUMNS
    const end = Math.min(start + OVERVIEW_COLUMNS, slideCount).toInt()
    const result = new Array<int>()
    for (let i = start; i < end; i++) {
        result.push(i)
    }
    return result
}
