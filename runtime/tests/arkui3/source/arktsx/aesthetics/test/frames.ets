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
 * The known-preference corpus for cascade validation: synthetic frames whose
 * quality ordering is obvious by construction. Every estimator in the module
 * (L1 heuristics, composite, L3 judge) must reproduce these orderings — the
 * repeatable guard against metric rot and prompt rot.
 *
 * Frames are fill-only (no dark strokes): a strong stroke minority absorbs
 * the Otsu split and merges light surfaces into the background.
 */

import { DirectBuffer, Base64 } from "arktsx.io"
import { Image } from "arktsx.graphics"
import { ColorAlphaType, ColorType, EncodedImageFormat } from "arktsx.graphics"
import { ImageInfoExt } from "arktsx.graphics/extensions"
import { PixelFrame } from "arktsx.aesthetics"

const WIDTH: int = 240
const HEIGHT: int = 400

type SetPixel = (x: int, y: int, r: int, g: int, b: int) => void

export function cleanFrame(): PixelFrame {
    return paintedFrame((setPixel) => {
        for (let c: int = 0; c < 3; c++) {
            card(setPixel, 16 + c * 70, 40, 56, 120)
        }
        card(setPixel, 16, 200, 196, 100)
    })
}

export function clutteredFrame(): PixelFrame {
    return paintedFrame((setPixel) => {
        card(setPixel, 14, 38, 56, 120)
        card(setPixel, 89, 45, 56, 118)
        card(setPixel, 157, 33, 58, 122)
        card(setPixel, 21, 203, 190, 96)
    })
}

function card(setPixel: SetPixel, x: int, y: int, w: int, h: int): void {
    for (let j: int = y; j < y + h; j++) {
        for (let i: int = x; i < x + w; i++) {
            setPixel(i, j, 208, 208, 218)
        }
    }
}

function paintedFrame(paint: (setPixel: SetPixel) => void): PixelFrame {
    const buffer = new DirectBuffer(WIDTH * HEIGHT * 4)
    for (let i: int = 0; i < WIDTH * HEIGHT; i++) {
        buffer.writeInt8(i * 4, 255)
        buffer.writeInt8(i * 4 + 1, 255)
        buffer.writeInt8(i * 4 + 2, 255)
        buffer.writeInt8(i * 4 + 3, 255)
    }
    const setPixel = (x: int, y: int, r: int, g: int, b: int): void => {
        if (x < 0 || x >= WIDTH || y < 0 || y >= HEIGHT) return
        const i = (y * WIDTH + x) * 4
        buffer.writeInt8(i, r.toByte())
        buffer.writeInt8(i + 1, g.toByte())
        buffer.writeInt8(i + 2, b.toByte())
    }
    paint(setPixel)
    return new PixelFrame(buffer, WIDTH, HEIGHT)
}

/** JPEG payload for L3 validation of the same corpus frames. */
export function frameJpegBase64(frame: PixelFrame): string {
    const info = ImageInfoExt.make(frame.width, frame.height, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
    const image = Image.makeRaster(info, frame.rgba.asArrayBuffer(), frame.width * 4)
    const data = image.encodeToData(EncodedImageFormat.JPEG, 80)
    const wrapper = new DirectBuffer(data!.writableData(), data!.size, data!)
    const base64 = Base64.encodeBuffer(wrapper)
    wrapper.close()
    return base64
}
