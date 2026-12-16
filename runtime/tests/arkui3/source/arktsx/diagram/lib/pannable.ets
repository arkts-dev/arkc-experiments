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
import { memoize, remember } from 'arkui.incremental.runtime'
import { Canvas, RoundedRectangle } from 'arktsx.graphics'
import {
    CanvasCore,
    Column,
    Container,
    Orientation,
    Row,
    Scrollable,
    ScrollBar,
    ScrollBarDisplayMode,
    SizePolicy,
    rememberScrollAdapter,
    roundedCorners,
} from 'arktsx.ui'
import { parseMermaid } from './mermaid/parse'
import { layoutDiagram } from './layout/layout'
import { makeFontCollection, ParagraphTextMeasurer } from './layout/measure'
import { defaultTheme, DiagramTheme, drawDiagram } from './render/draw'

// scale must be a positive multiplier; anything else falls back to 1 (natural).
function resolveScale(scale?: float): float {
    // @SuppressWarnings("redundant-non-null-assertion")
    return scale !== undefined && scale > 0 ? scale! : 1
}

// A diagram drawn at its natural size inside nested Scrollables — vertical
// outside, horizontal inside — with a scrollbar on each axis. Scrolling is
// entirely the framework's: the Scrollables' adapters provide drag, wheel,
// fling, clamping and keyboard, and the framework ScrollBars track them like
// anywhere else.
//
// The canvas is a fixed-size child (the diagram's measured bounds), so the
// horizontal Scrollable wraps it in width and the vertical one in height;
// an axis that does not overflow simply does not scroll and shows no thumb.
@memo
export function PannableDiagram(source: string, theme?: DiagramTheme, scale?: float): void {
    const fontCollection = remember(() => makeFontCollection())
    const measurer = remember(() => new ParagraphTextMeasurer(fontCollection))
    const positioned = memoize(() => layoutDiagram(parseMermaid(source), measurer))
    // @SuppressWarnings("redundant-non-null-assertion")
    const resolvedTheme = theme !== undefined ? theme! : defaultTheme()
    const resolvedScale = resolveScale(scale)
    const adapterX = rememberScrollAdapter()
    const adapterY = rememberScrollAdapter()

    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                Scrollable(adapterY, {
                    orientation: Orientation.Vertical,
                    widthSpec: "100%",
                    heightSpec: "100%",
                }) {
                    // Wrapped height: the default Stretched policy would make
                    // this inner Scrollable exactly viewport-tall, so the
                    // outer adapter would see no content to scroll. It must
                    // wrap the diagram's full height instead.
                    Scrollable(adapterX, {
                        orientation: Orientation.Horizontal,
                        heightPolicy: SizePolicy.Wrapped,
                    }) {
                        CanvasCore({
                            width: (positioned.width * resolvedScale).toInt(),
                            height: (positioned.height * resolvedScale).toInt(),
                        }, (canvas: Canvas, rect: RoundedRectangle): void => {
                            drawDiagram(canvas, rect, positioned, resolvedTheme, fontCollection)
                        })
                    }
                }
            }
            ScrollBar(adapterY, Orientation.Vertical, {
                displayMode: ScrollBarDisplayMode.On,
                width: 16,
                thumbStyle: { corners: roundedCorners(8) },
            })
        }
        ScrollBar(adapterX, Orientation.Horizontal, {
            displayMode: ScrollBarDisplayMode.On,
            height: 16,
            thumbStyle: { corners: roundedCorners(8) },
        })
    }
}
