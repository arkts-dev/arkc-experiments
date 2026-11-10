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
    Color,
    Column,
    SizePolicy,
    Text,
    TileCard,
    TileCardArea,
    indents,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"
import { runHeadlessTest, HeadlessTestStep, HeadlessTestOptions } from "arktsx.ui"

/*
TileCard golden: pins the card chrome (white card + stroke) and the
TileCardArea regular-cell placement — a 2x2 hero, two 1x1 tiles and a 2x1
footer strip, first-fit with no overlap. The regular rows come from the
context-local cellHeight each area reads to set its minHeight, so the golden
also freezes that mechanism.

Two frame sizes prove responsive reflow:
    tile-card-phone  (440x900)   -> hero (2x2) + A + B stacked, footer strip
    tile-card-tablet (1500x1000) -> hero left, A/B/footer in the wider row
*/

@memo
function TileCardMosaic(): void {
    TileCard({ minCellWidth: 120, cellHeight: 96, columnsGap: 8, rowsGap: 8 }) {
        // 2x2 hero.
        TileCardArea({ columnSpan: 2, rowSpan: 2 }, { backgroundColor: Color.rgb(70, 130, 180) }) {
            Text('Hero', { fontSize: 18, fontStyle: FontStyle.BOLD, color: Color.White })
        }
        // Two 1x1 tiles.
        TileCardArea({}, { backgroundColor: Color.rgb(200, 210, 225) }) {
            Text('A', { fontSize: 14, color: Color.DarkSlateGray })
        }
        TileCardArea({}, { backgroundColor: Color.rgb(150, 200, 170) }) {
            Text('B', { fontSize: 14, color: Color.DarkSlateGray })
        }
        // 2x1 strip across two columns.
        TileCardArea({ columnSpan: 2 }, { backgroundColor: Color.rgb(240, 200, 130) }) {
            Text('Footer', { fontSize: 14, color: Color.DarkSlateGray })
        }
    }
}

@memo
function TileCardApp(context: ApplicationContext): void {
    Column({
        color: Color.rgb(240, 242, 245),
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        padding: indents(12),
    }) {
        TileCardMosaic()
    }
}

function runTileCardTest(label: string, frameWidth: int, frameHeight: int, goldenDir?: string): void {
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
        testName: "tile-card-" + label,
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: frameWidth,
        frameHeight: frameHeight,
        captureSemantics: true,
    }
    if (goldenDir !== undefined) {
        options.goldenDir = goldenDir
    }
    runHeadlessTest(TileCardApp, steps, options)
}

export function testTileCard(goldenDir?: string): void {
    runTileCardTest("phone", 440, 900, goldenDir)
}

export function testTileCardWide(goldenDir?: string): void {
    runTileCardTest("tablet", 1500, 1000, goldenDir)
}
