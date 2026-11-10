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

import {
    Data,
    EncodedImageFormat,
    FontCollection,
    RoundedRectangle,
    Surface,
} from "arktsx.graphics"
import { PositionedDiagram } from "../layout/layout"
import { DiagramTheme, drawDiagram } from "./draw"

// A single unwrapped label can measure millions of pixels wide; without a cap
// the raster allocation reaches gigabytes and its failure is a native null
// dereference, not a catchable error. The diagram is downscaled to fit.
const MAX_PNG_DIMENSION: float = 8192f
const MAX_PNG_PIXELS: float = 16777216f

export function renderDiagramToPng(
    positioned: PositionedDiagram,
    theme: DiagramTheme,
    fontCollection: FontCollection
): Data | undefined {
    const width = positioned.width.toInt()
    const height = positioned.height.toInt()
    if (width <= 0 || height <= 0) return undefined
    const pixelScale = Math.sqrt(MAX_PNG_PIXELS / (positioned.width * positioned.height))
    const scale = Math.min(1f, Math.min(
        MAX_PNG_DIMENSION / positioned.width,
        Math.min(MAX_PNG_DIMENSION / positioned.height, pixelScale))).toFloat()
    const rasterWidth = Math.max(1, (positioned.width * scale).toInt()).toInt()
    const rasterHeight = Math.max(1, (positioned.height * scale).toInt()).toInt()

    const surface = Surface.makeRasterN32Premul(rasterWidth, rasterHeight)
    try {
        const canvas = surface.getCanvas()
        drawDiagram(
            canvas,
            RoundedRectangle.makeXYWH(0, 0, rasterWidth.toFloat(), rasterHeight.toFloat()),
            positioned,
            theme,
            fontCollection
        )
        const image = surface.makeImageSnapshot()
        try {
            return image.encodeToData(EncodedImageFormat.PNG, 100)
        } finally {
            image.close()
        }
    } finally {
        surface.close()
    }
}
