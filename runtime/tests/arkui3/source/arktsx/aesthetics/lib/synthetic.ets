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
 * Synthetic known-preference fixtures: rasters + their component trees with
 * an obvious quality ordering, shared by tests and demos. The canonical pair
 * is the aligned card grid vs the same content jittered off the lattice —
 * identical content, identical spectra, different craft.
 */

import { DirectBuffer } from "arktsx.io"
import { MeasuredBox } from "./types"
import { PixelFrame } from "./pixel-frame"

const FRAME_W: int = 240
const FRAME_H: int = 400

/** Deterministic Lehmer LCG — reproducible rasters across runs. */
class Lcg {
    private state: double
    constructor(seed: double) {
        this.state = seed
    }
    next(): double {
        this.state = (this.state * 16807.0) % 2147483647.0
        return this.state / 2147483647.0
    }
}
const CARD_R: int = 208
const CARD_G: int = 208
const CARD_B: int = 218

/** Clean lattice: three equal cards in a row, one wide card below. */
function cleanCards(): double[][] {
    // {x, y, w, h}
    return [
        [16.0, 40.0, 56.0, 120.0],
        [86.0, 40.0, 56.0, 120.0],
        [156.0, 40.0, 56.0, 120.0],
        [16.0, 200.0, 196.0, 100.0],
    ]
}

/** Same content, jittered off the lattice (odd offsets, uneven sizes). */
function clutteredCards(): double[][] {
    return [
        [14.0, 38.0, 56.0, 120.0],
        [89.0, 45.0, 56.0, 118.0],
        [157.0, 33.0, 58.0, 122.0],
        [21.0, 203.0, 190.0, 96.0],
    ]
}

function cardRaster(cards: double[][]): PixelFrame {
    const buffer = new DirectBuffer(FRAME_W * FRAME_H * 4)
    for (let i: int = 0; i < FRAME_W * FRAME_H; i++) {
        buffer.writeInt8(i * 4, 255)
        buffer.writeInt8(i * 4 + 1, 255)
        buffer.writeInt8(i * 4 + 2, 255)
        buffer.writeInt8(i * 4 + 3, 255)
    }
    for (let c: int = 0; c < cards.length; c++) {
        const x0 = Math.max(0.0, cards[c][0]).toInt()
        const y0 = Math.max(0.0, cards[c][1]).toInt()
        const x1 = Math.min(FRAME_W.toDouble(), cards[c][0] + cards[c][2]).toInt()
        const y1 = Math.min(FRAME_H.toDouble(), cards[c][1] + cards[c][3]).toInt()
        for (let y: int = y0; y < y1; y++) {
            for (let x: int = x0; x < x1; x++) {
                const i = (y * FRAME_W + x) * 4
                buffer.writeInt8(i, CARD_R.toByte())
                buffer.writeInt8(i + 1, CARD_G.toByte())
                buffer.writeInt8(i + 2, CARD_B.toByte())
            }
        }
    }
    return new PixelFrame(buffer, FRAME_W, FRAME_H)
}

/** The aligned card grid raster — the "known good" preference. */
export function cleanCardRaster(): PixelFrame {
    return cardRaster(cleanCards())
}

/** The jittered card raster — same content, off the lattice. */
export function clutteredCardRaster(): PixelFrame {
    return cardRaster(clutteredCards())
}

/**
 * Sparse misregistration pair: one card box in a wide-open frame, rendered
 * ~7 cells away from where its tree claims it. The dense card grid cannot
 * express this — neighboring leaf halos and edge credit bands absorb any
 * displacement the gaps allow — so the leak detector's positive case is a
 * lone card adrift in whitespace.
 */
export function misregisteredCardRaster(): PixelFrame {
    return cardRaster([[96.0, 140.0, 80.0, 130.0]])
}

/** The tree the misregistered raster is judged against: that one card at
 *  (40, 60) — the render puts it at (96, 140). */
export function singleCardBoxes(): MeasuredBox[] {
    return [
        new MeasuredBox("root", "Column", "root", "", 0.0, 0.0, FRAME_W.toDouble(), FRAME_H.toDouble(), true, false, "", "", "#111111", "#FFFFFF", 0.0),
        new MeasuredBox("card-0", "Card", "root/card-0", "root", 40.0, 60.0, 80.0, 130.0, true, false, "", "", "#111111", "#D0D0DA", 0.0),
    ]
}

/**
 * The structure pair: a mushy block (dense small random speckle — what
 * low-contrast text soup looks like at cell scale) beside one crisp card.
 * The verdict layer must call the mush "unstructured" and leave the card
 * "content" (or "heavy"), never the reverse.
 */
export function mushVersusCrispRaster(): PixelFrame {
    const random = new Lcg(4242.0)
    const buffer = new DirectBuffer(FRAME_W * FRAME_H * 4)
    for (let i: int = 0; i < FRAME_W * FRAME_H; i++) {
        buffer.writeInt8(i * 4, 255)
        buffer.writeInt8(i * 4 + 1, 255)
        buffer.writeInt8(i * 4 + 2, 255)
        buffer.writeInt8(i * 4 + 3, 255)
    }
    // Left half: per-2px random gray speckle — high energy, no orientation,
    // no rhythm.
    for (let y: int = 30; y < 330; y += 2) {
        for (let x: int = 16; x < 110; x += 2) {
            const g = (110 + random.next() * 80.0).toInt()
            for (let dy: int = 0; dy < 2; dy++) {
                for (let dx: int = 0; dx < 2; dx++) {
                    const i = ((y + dy) * FRAME_W + x + dx) * 4
                    buffer.writeInt8(i, g.toByte())
                    buffer.writeInt8(i + 1, g.toByte())
                    buffer.writeInt8(i + 2, g.toByte())
                }
            }
        }
    }
    // Right: one crisp card on the same baseline.
    for (let y: int = 30; y < 330; y++) {
        for (let x: int = 140; x < 210; x++) {
            const i = (y * FRAME_W + x) * 4
            buffer.writeInt8(i, CARD_R.toByte())
            buffer.writeInt8(i + 1, CARD_G.toByte())
            buffer.writeInt8(i + 2, CARD_B.toByte())
        }
    }
    return new PixelFrame(buffer, FRAME_W, FRAME_H)
}

/** A uniform gray raster — no structure at all. */
export function blankRaster(size: int): PixelFrame {
    const buffer = new DirectBuffer(size * size * 4)
    for (let i: int = 0; i < size * size; i++) {
        buffer.writeInt8(i * 4, 137)
        buffer.writeInt8(i * 4 + 1, 137)
        buffer.writeInt8(i * 4 + 2, 137)
        buffer.writeInt8(i * 4 + 3, 255)
    }
    return new PixelFrame(buffer, size, size)
}

/**
 * The tree the *clean* raster renders from: root column + four leaf cards.
 * Feeding this tree with the cluttered raster is the misregistration case —
 * the leak detector must flag the rendered-off-lattice edges.
 */
export function cleanCardBoxes(): MeasuredBox[] {
    const boxes: MeasuredBox[] = []
    boxes.push(new MeasuredBox("root", "Column", "root", "", 0.0, 0.0, FRAME_W.toDouble(), FRAME_H.toDouble(), true, false, "", "", "#111111", "#FFFFFF", 0.0))
    const cards = cleanCards()
    for (let c: int = 0; c < cards.length; c++) {
        boxes.push(new MeasuredBox(
            `card-${c}`,
            "Card",
            `root/card-${c}`,
            "root",
            cards[c][0],
            cards[c][1],
            cards[c][2],
            cards[c][3],
            true,
            false,
            "",
            "",
            "#111111",
            "#D0D0DA",
            0.0
        ))
    }
    return boxes
}
