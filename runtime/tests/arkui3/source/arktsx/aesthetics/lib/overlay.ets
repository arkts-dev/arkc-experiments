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

/**
 * Bad-energy overlay rendering: the frame with its flagged zones painted
 * back on top — the "show me WHERE" companion to the region records.
 * Heat cells tint every cell above the reporting floor (score ∝ alpha);
 * region outlines box the connected zones the directives refer to.
 */

import {
    ColorAlphaType,
    ColorType,
    Data,
    EncodedImageFormat,
    Image,
    ImageInfo,
    Paint,
    PaintMode,
    Rect,
    SamplingMode,
    Surface,
} from "arktsx.graphics"
import { ImageInfoExt } from "arktsx.graphics/extensions"
import { DirectBuffer } from "arktsx.io"
import { PixelFrame } from "./pixel-frame"
import { BadEnergyMap } from "./bad-energy"
import { PyramidDecomposition, decompose, frameToGrayDoubles } from "./spectral"

/** Cells below this normalized score are not worth tinting. */
const CELL_DRAW_FLOOR: double = 0.15
const HEAT_ARGB: int = 0xE64632
const OUTLINE_ARGB: int = 0xE01D18

/**
 * Render the frame with its bad-energy overlay to a PNG. Caller owns the
 * returned Data. Cell tint alpha scales with the score up to `maxAlpha`.
 */
export function renderBadEnergyOverlayPng(frame: PixelFrame, map: BadEnergyMap, maxAlpha: int = 120): Data | undefined {
    const surface = Surface.makeRasterN32Premul(frame.width, frame.height)
    try {
        const canvas = surface.getCanvas()
        const info = ImageInfoExt.make(frame.width, frame.height, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
        const image = Image.makeRaster(info, frame.rgba.asArrayBuffer(), frame.width * 4)
        try {
            canvas.drawImageRect(
                image,
                Rect.create(0f, 0f, frame.width.toFloat(), frame.height.toFloat()),
                Rect.create(0f, 0f, frame.width.toFloat(), frame.height.toFloat()),
                SamplingMode.empty(),
                undefined,
                false
            )
        } finally {
            image.close()
        }

        const tint = Paint.make()
        tint.setMode(PaintMode.FILL)
        for (let row: int = 0; row < map.rows; row++) {
            for (let col: int = 0; col < map.cols; col++) {
                const score = map.scoreAt(col, row)
                if (score <= CELL_DRAW_FLOOR) continue
                const alpha = Math.max(24.0, score * maxAlpha.toDouble()).toInt()
                tint.setColor(((alpha & 0xFF) << 24 | (HEAT_ARGB & 0xFFFFFF)).toInt())
                const left = (col.toDouble() * map.cellW).toFloat()
                const top = (row.toDouble() * map.cellH).toFloat()
                const right = ((col + 1).toDouble() * map.cellW).toFloat()
                const bottom = ((row + 1).toDouble() * map.cellH).toFloat()
                canvas.drawRect(left, top, right, bottom, tint)
            }
        }
        tint.close()

        const outline = Paint.make()
        outline.setColor(OUTLINE_ARGB)
        outline.setMode(PaintMode.STROKE)
        outline.setStrokeWidth(2f)
        for (let i: int = 0; i < map.regions.length; i++) {
            const region = map.regions[i]
            canvas.drawRect(
                region.minX.toFloat(),
                region.minY.toFloat(),
                region.maxX.toFloat(),
                region.maxY.toFloat(),
                outline
            )
        }
        outline.close()

        const snapshot = surface.makeImageSnapshot()
        try {
            return snapshot.encodeToData(EncodedImageFormat.PNG, 100)
        } finally {
            snapshot.close()
        }
    } finally {
        surface.close()
    }
}


// ---------------------------------------------------------------------------
// Haar pyramid tableau (shared by the demo figure and live overlays)
// ---------------------------------------------------------------------------

const TABLEAU_SIZE: int = 256

/** Fire colormap: t=0 dark, through red/orange to pale yellow. */
function fireColor(t: double): int {
    const r = Math.min(255.0, t * 510.0).toInt()
    const g = Math.min(255.0, Math.max(0.0, (t - 0.35) * 470.0)).toInt()
    const b = Math.min(255.0, Math.max(0.0, (t - 0.75) * 620.0)).toInt()
    return (0xFF000000 | (r << 16) | (g << 8) | b).toInt()
}

function setRgba(buffer: DirectBuffer, size: int, x: int, y: int, r: int, g: int, b: int): void {
    const i = (y * size + x) * 4
    buffer.writeInt8(i, r.toByte())
    buffer.writeInt8(i + 1, g.toByte())
    buffer.writeInt8(i + 2, b.toByte())
    buffer.writeInt8(i + 3, 255)
}

/** One detail tile: |coefficient| per-tile-normalized, fire colormap. */
function drawTile(buffer: DirectBuffer, size: int, dim: int, coefs: double[], ox: int, oy: int): void {
    let max: double = 0.0
    for (let i: int = 0; i < coefs.length; i++) {
        const a = Math.abs(coefs[i])
        if (a > max) max = a
    }
    if (max <= 0.0) {
        for (let y: int = 0; y < dim; y++) {
            for (let x: int = 0; x < dim; x++) {
                setRgba(buffer, size, ox + x, oy + y, 18, 18, 24)
            }
        }
        return
    }
    for (let y: int = 0; y < dim; y++) {
        for (let x: int = 0; x < dim; x++) {
            const argb = fireColor(Math.abs(coefs[y * dim + x]) / max)
            setRgba(buffer, size, ox + x, oy + y, (argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF)
        }
    }
}

/** Recursive tableau placement: LL top-left, H/V/D in the other quadrants. */
function placeTiles(buffer: DirectBuffer, size: int, dec: PyramidDecomposition, x: int, y: int, sub: int, level: int): void {
    if (level >= dec.bands.length) {
        for (let r: int = 0; r < sub; r++) {
            for (let c: int = 0; c < sub; c++) {
                let v = dec.ll[r * sub + c] + 128.0
                if (v < 0.0) v = 0.0
                if (v > 255.0) v = 255.0
                setRgba(buffer, size, x + c, y + r, v.toInt(), v.toInt(), v.toInt())
            }
        }
        return
    }
    const band = dec.bands[level]
    const half = sub / 2
    drawTile(buffer, size, half, band.h, x + half, y)
    drawTile(buffer, size, half, band.v, x, y + half)
    drawTile(buffer, size, half, band.d, x + half, y + half)
    placeTiles(buffer, size, dec, x, y, half, level + 1)
}

/**
 * The wavelet tableau of a frame as a size×size RGBA raster (caller owns
 * the buffer): LL approximation top-left, H/V/D detail tiles per scale in
 * a fire colormap, each tile normalized to its own max.
 */
export function pyramidTableauRgba(frame: PixelFrame, size: int = TABLEAU_SIZE): DirectBuffer {
    const gray = frameToGrayDoubles(frame, size)
    const dec = decompose(gray, size)
    const buffer = new DirectBuffer(size * size * 4)
    placeTiles(buffer, size, dec, 0, 0, size, 0)
    return buffer
}
