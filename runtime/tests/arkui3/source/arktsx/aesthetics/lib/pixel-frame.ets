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
 * L1 input plumbing — a rendered screen reduced to a plain RGBA buffer the
 * pixel metrics and the local neural scorer can consume.
 */

import { Base64, DirectBuffer } from "arktsx.io"
import { Bitmap, Codec, ColorAlphaType, ColorType, Data, Image } from "arktsx.graphics"
import { ImageInfoExt } from "arktsx.graphics/extensions"

const PNG_SIG: int = 0x474E5089
const PNG_SIG2: int = 0x0A1A0A0D

/**
 * A frame of non-premultiplied RGBA_8888 pixels. The buffer is caller-owned:
 * PixelFrame never closes it, and it must outlive every assessment made from
 * it (native FrameOps and the ncnn session read it in place).
 */
export class PixelFrame {
    readonly rgba: DirectBuffer
    readonly width: int
    readonly height: int

    constructor(rgba: DirectBuffer, width: int, height: int) {
        this.rgba = rgba
        this.width = width
        this.height = height
    }
}

/**
 * Decode PNG bytes (e.g. FrameData.toPNG()) into a canonical RGBA_8888
 * PixelFrame. Returns undefined for anything that is not a decodable PNG.
 * The returned buffer owns its Data; close it via frame.rgba.close().
 */
export function pixelFrameFromPng(png: DirectBuffer): PixelFrame | undefined {
    if (png.length() < 8) return undefined
    if (png.readInt32(0) !== PNG_SIG || png.readInt32(4) !== PNG_SIG2) return undefined
    const encoded = Data.makeFromBytes(png.asArrayBuffer(), 0, png.length())
    let codec: Codec | undefined = undefined
    let bitmap: Bitmap | undefined = undefined
    try {
        codec = Codec.makeFromData(encoded)
        const info = codec.imageInfo
        if (info.width <= 0 || info.height <= 0) return undefined
        const width = info.width
        const height = info.height
        // Decode into a bitmap first: the codec yields whatever N32 layout the
        // platform picked, then readPixelsToData converts into an explicit
        // unpremultiplied RGBA_8888 row layout so downstream byte order is fixed.
        bitmap = Bitmap.make()
        bitmap.allocPixelsRowBytes(info, width * 4)
        codec.readPixels(bitmap, 0, -1)
        const rgbaInfo = ImageInfoExt.make(width, height, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
        const converted = Data.makeUninitialized(width * height * 4)
        if (!bitmap.readPixelsToData(rgbaInfo, width * 4, 0, 0, converted)) {
            converted.release()
            return undefined
        }
        return new PixelFrame(new DirectBuffer(converted.writableData(), converted.size, converted), width, height)
    } finally {
        // Decode-only intermediates are caller-owned here; the PixelFrame's
        // DirectBuffer owns `converted` and releases it on close.
        if (bitmap !== undefined) bitmap.release()
        if (codec !== undefined) codec.release()
        encoded.release()
    }
}

/**
 * Sub-rect of a frame as a new independently-owned PixelFrame (row-strided
 * copy; the source keeps its buffer). The rect is clamped to the frame —
 * e.g. cropping a whole-window capture down to the case preview the L1/L3
 * layers should judge. Returns undefined for an empty intersection, and the
 * input frame itself when the rect already covers it all.
 */
export function cropPixelFrame(frame: PixelFrame, x: int, y: int, width: int, height: int): PixelFrame | undefined {
    // Int clamps by comparison — Math.min/max return Double.
    let x0 = x
    if (x0 < 0) x0 = 0
    if (x0 > frame.width) x0 = frame.width
    let y0 = y
    if (y0 < 0) y0 = 0
    if (y0 > frame.height) y0 = frame.height
    let x1 = x + width
    if (x1 < x0) x1 = x0
    if (x1 > frame.width) x1 = frame.width
    let y1 = y + height
    if (y1 < y0) y1 = y0
    if (y1 > frame.height) y1 = frame.height
    const w = x1 - x0
    const h = y1 - y0
    if (w <= 0 || h <= 0) return undefined
    if (w === frame.width && h === frame.height) return frame
    const out = new DirectBuffer(w * h * 4)
    const sourceStride = frame.width * 4
    const destinationStride = w * 4
    for (let row = 0; row < h; row++) {
        out.copyFrom(frame.rgba, (y0 + row) * sourceStride + x0 * 4, row * destinationStride, destinationStride)
    }
    return new PixelFrame(out, w, h)
}

/**
 * Encode a frame's RGBA pixels to a JPEG and return it as base64 — the L3
 * vision-judge payload. Encodes straight from the buffer pointer via the
 * static `Image.encodeRgbaToJpeg` (no Image wrapper to close, no intermediate
 * ArrayBuffer copy); the returned Data is released when the wrapping
 * DirectBuffer closes.
 */
export function jpegBase64OfFrame(frame: PixelFrame): string {
    const data = Image.encodeRgbaToJpeg(frame.rgba.address(), frame.width, frame.height, 80)
    const wrapper = new DirectBuffer(data.writableData(), data.size, data)
    const base64 = Base64.encodeBuffer(wrapper)
    wrapper.close()
    return base64
}
