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
import {
    ApplicationContext,
    AdaptiveGrid,
    Column,
    Container,
    GridItem,
    Text,
    Color,
    SizePolicy,
    indents,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep, HeadlessTestOptions } from "arktsx.ui"

/*
Joined-cells test: the layout pattern the inspiration gallery cards use —
a regular cross-axis grid where children occupy single cells or rectangular
combinations of them via GridItem spans.

All sections render in a 256 px box with minCellWidth 55 and gap 4, which
yields 4 columns of (256 - 3*4) / 4 = 61 (column pitch 65):

    section 1 (right join, card-00 pattern): C(0) B(1) A(2-3 joined)
        A: x=130 w=126   B: x=65 w=61   C: x=0 w=61
    section 2 (row of joins, card-07 pattern): A(0-2) B(0-3, next row) C(3)
        A: x=0 w=191 h=60   C: x=195 w=61   B: x=0 y=64 w=256 h=40
    section 3 (rowSpan rail): R(rowSpan 2) A(1,0) B(2,0) C(3,0) D(1,1) E(2,1)
        both rows filled beside the rail (the gallery rail pattern);
        rows 60/50 grow to 78/68 distributing the rail's 150 px
        R: x=0 h=150   grid height 150
*/

const BOX_WIDTH: number = 256

@memo
function Cell(label: string, width: number, height: number) {
    // sized cells: explicit geometry so the golden pins placement, not text
    Container({
        width: width,
        height: height,
        color: Color.rgb(70, 130, 180),
    }) {
        Text(label, { fontSize: 12, foreground: Color.White })
    }
}

@memo
function JoinedCellsSection(title: string, content: @memo () => void) {
    Column({
        contentGap: 6,
    }) {
        Text(title, { fontSize: 10, foreground: Color.Gray })
        Container({
            width: BOX_WIDTH,
            heightPolicy: SizePolicy.Wrapped,
            color: Color.White,
            padding: indents(0),
        }, content)
    }
}

@memo
function RightJoinSection() {
    AdaptiveGrid({ minCellWidth: 55, columnsGap: 4, rowsGap: 4 }) {
        Cell("S1C", 61, 80)
        Cell("S1B", 61, 80)
        GridItem({ columnSpan: 2, rowSpan: 1 }) {
            Cell("S1A", 126, 80)
        }
    }
}

@memo
function RowOfJoinsSection() {
    AdaptiveGrid({ minCellWidth: 55, columnsGap: 4, rowsGap: 4 }) {
        GridItem({ columnSpan: 3, rowSpan: 1 }) {
            Cell("S2A", 191, 60)
        }
        GridItem({ columnSpan: 4, rowSpan: 1 }) {
            Cell("S2B", 256, 40)
        }
        Cell("S2C", 61, 60)
    }
}

@memo
function RowSpanRailSection() {
    AdaptiveGrid({ minCellWidth: 55, columnsGap: 4, rowsGap: 4 }) {
        GridItem({ columnSpan: 1, rowSpan: 2 }) {
            Cell("S3R", 61, 150)
        }
        Cell("S3A", 61, 60)
        Cell("S3B", 61, 60)
        Cell("S3C", 61, 60)
        Cell("S3D", 61, 50)
        Cell("S3E", 61, 50)
    }
}

@memo
function AdaptiveGridSpansApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 14,
        padding: indents(10, 10),
    }) {
        JoinedCellsSection("section-1", RightJoinSection)
        JoinedCellsSection("section-2", RowOfJoinsSection)
        JoinedCellsSection("section-3", RowSpanRailSection)
    }
}

export function testAdaptiveGridSpans(goldenDir?: string): void {
    const steps: HeadlessTestStep[] = [
        {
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
        { name: "initial", action: undefined },
    ]
    const options: HeadlessTestOptions = {
        testName: "adaptive-grid-spans",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 300,
        frameHeight: 620,
        captureSemantics: true,
    }
    if (goldenDir !== undefined) {
        options.goldenDir = goldenDir
    }
    runHeadlessTest(AdaptiveGridSpansApp, steps, options)
}
