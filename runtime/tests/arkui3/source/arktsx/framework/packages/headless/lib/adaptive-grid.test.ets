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

import { memo } from 'arkui.incremental.runtime.annotations'
import { Repeat } from "arkui.incremental.runtime"
import {
    ApplicationContext,
    ApplicationControl,
    AdaptiveGrid,
    Column,
    Container,
    Text,
    Color,
    GridDirection,
    SizePolicy,
    indents,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep, HeadlessTestOptions } from "arktsx.ui"

// Anchor instance: fixed 200 px wide, so its geometry must not change
// between the narrow and wide steps. minCellWidth 60, gap 5 -> 3 columns
// of (200 - 2*5) / 3 = 63.33.
@memo
function FixedWidthGrid() {
    Container({
        width: 200,
        heightPolicy: SizePolicy.Wrapped,
        color: Color.White,
    }) {
        AdaptiveGrid({ minCellWidth: 60, columnsGap: 5, rowsGap: 5 }) {
            GridCell(6, "A", 30)
        }
    }
}

// Adaptive instance: stretched to the frame width, so the column count
// differs between the narrow (400 px -> 4 columns) and wide (800 px ->
// 8 columns) steps.
@memo
function FillWidthGrid() {
    AdaptiveGrid({ minCellWidth: 90, columnsGap: 10, rowsGap: 6 }) {
        GridCell(8, "B", 40)
    }
}

// Horizontal instance: fixed 150 px tall, minCellHeight 60, gap 5 ->
// 2 rows of (150 - 5) / 2 = 72.5, items flowing top-to-bottom. Cells carry
// an explicit width: with auto-sized columns the grid measures children
// with unbounded width, so a default stretched child would blow up to the
// viewport width.
@memo
function HorizontalGrid() {
    Container({
        height: 150,
        color: Color.White,
    }) {
        AdaptiveGrid({ minCellHeight: 60, columnsGap: 5, rowsGap: 5, direction: GridDirection.Column }) {
            GridCell(6, "C", 50, 50)
        }
    }
}

@memo
function GridCell(count: int, label: string, cellHeight: int, cellWidth?: number) {
    Repeat(count, (i: int): void => {
        Container({
            height: cellHeight,
            width: cellWidth,
            color: Color.rgb(90 + i * 20, 130, 170),
        }) {
            Text(`${label}${i}`, { fontSize: 12, foreground: Color.White })
        }
    })
}

@memo
function AdaptiveGridTestApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 10,
        padding: indents(10, 10),
    }) {
        FixedWidthGrid()
        FillWidthGrid()
        HorizontalGrid()
    }
}

export function testAdaptiveGrid(goldenDir?: string): void {
    const steps: HeadlessTestStep[] = [
        {
            // The tree builds across the first frames; advance several
            // frames without capturing so both captured steps see settled
            // layouts.
            name: "warmup-1",
            action: undefined,
            captureFrame: false,
            captureSemantics: false,
        },
        {
            name: "warmup-2",
            action: undefined,
            captureFrame: false,
            captureSemantics: false,
        },
        {
            name: "warmup-3",
            action: undefined,
            captureFrame: false,
            captureSemantics: false,
        },
        {
            name: "narrow",
            action: (control: ApplicationControl) => {
                control.resizeFrame(400, 430)
            },
        },
        {
            name: "wide",
            action: (control: ApplicationControl) => {
                control.resizeFrame(800, 320)
            },
        },
    ]
    const options: HeadlessTestOptions = {
        testName: "adaptive-grid",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 300,
        captureSemantics: true,
    }
    if (goldenDir !== undefined) {
        options.goldenDir = goldenDir
    }
    runHeadlessTest(AdaptiveGridTestApp, steps, options)
}
