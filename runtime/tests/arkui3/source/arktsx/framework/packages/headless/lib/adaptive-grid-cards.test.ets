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
import { Repeat, remember, rememberMutableState } from "arkui.incremental.runtime"
import { readFileSync } from "arktsx.io"
import {
    ApplicationContext,
    AdaptiveGrid,
    Column,
    Container,
    ComponentBoundsChangedEvent,
    SVGImage,
    ImageFit,
    SizePolicy,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep, HeadlessTestOptions } from "arktsx.ui"

/*
Parity test for AdaptiveGrid against the reference adaptive-grid rule the
inspiration gallery uses:

    grid-template-columns: repeat(auto-fill, minmax(256px, 1fr)); gap: 16px

The gallery cards (12 square SVG designs, assets/gallery/card-XX.svg) are
rendered through AdaptiveGrid with the same minimum and gaps; each card
scales to its cell width and keeps its square aspect via onResize-driven
sizing. The expected geometry equals the closed form of the reference rule:

    columns = floor((width + gap) / (min + gap))
    cell    = (width - (columns-1)*gap) / columns   (never below min)
    pitch   = cell + gap                            (both axes; cards square)

Each frame width is its own test entry (starting the app at that size)
because resizing a window that renders SVG pictures currently crashes the
renderer (SIGSEGV in DrawPictureWithDamageSync; reproduced with a single
SVGImage and one resizeFrame call). Once that is fixed the three entries
can collapse back into one resized sequence.

    adaptive-grid-cards-narrow (600 px)  -> 2 columns of 292, row pitch 308
    adaptive-grid-cards-mid    (850 px)  -> 3 columns of 272.67, pitch 288.67
    adaptive-grid-cards-wide   (1120 px) -> 4 columns of 268, row pitch 284
*/

const CARD_COUNT: int = 12
const MIN_CELL: number = 256
const GRID_GAP: number = 16

@memo
function GalleryCard(index: int) {
    // remember() caches the file read across memo re-evaluations
    const svg = remember((): string => readFileSync(cardPath(index)))
    const cellWidth = rememberMutableState<number>(MIN_CELL)
    Container({
        widthPolicy: SizePolicy.Stretched,
        // reads inside the literal are tracked, so the card sizes itself to
        // whatever cell width the adaptive grid provides
        height: cellWidth.value,
        onResize: (event: ComponentBoundsChangedEvent) => {
            cellWidth.value = event.width
        },
    }) {
        SVGImage(svg, {
            width: cellWidth.value,
            height: cellWidth.value,
            imageFit: ImageFit.Contain,
        })
    }
}

function cardPath(index: int): string {
    const twoDigits = index < 10 ? "0" + index.toString() : index.toString()
    return "assets/gallery/card-" + twoDigits + ".svg"
}

@memo
function AdaptiveGridCardsApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
    }) {
        AdaptiveGrid({ minCellWidth: MIN_CELL, columnsGap: GRID_GAP, rowsGap: GRID_GAP }) {
            Repeat(CARD_COUNT, (i: int): void => {
                GalleryCard(i)
            })
        }
    }
}

export function testAdaptiveGridCardsNarrow(goldenDir?: string): void {
    runAdaptiveGridCardsTest("narrow", 600, 1900, goldenDir)
}

export function testAdaptiveGridCardsMid(goldenDir?: string): void {
    runAdaptiveGridCardsTest("mid", 850, 1220, goldenDir)
}

export function testAdaptiveGridCardsWide(goldenDir?: string): void {
    runAdaptiveGridCardsTest("wide", 1120, 880, goldenDir)
}

function runAdaptiveGridCardsTest(label: string, frameWidth: int, frameHeight: int, goldenDir?: string): void {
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
        {
            name: "warmup-3",
            action: undefined,
            captureFrame: false,
            captureSemantics: false,
        },
        { name: "initial", action: undefined },
    ]
    const options: HeadlessTestOptions = {
        testName: "adaptive-grid-cards-" + label,
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: frameWidth,
        frameHeight: frameHeight,
        captureSemantics: true,
    }
    if (goldenDir !== undefined) {
        options.goldenDir = goldenDir
    }
    runHeadlessTest(AdaptiveGridCardsApp, steps, options)
}
