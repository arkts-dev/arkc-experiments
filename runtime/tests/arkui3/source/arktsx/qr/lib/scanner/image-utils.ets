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

// Image utilities: RGBA to grayscale conversion and pixel reading.

import { DirectBuffer } from "arktsx.io"

// Weighted luminance: Y = (R*77 + G*150 + B*29) >> 8
// Reads RGBA bytes at the given offset in the buffer and returns grayscale value 0-255.
export function rgbaToGray(rgba: DirectBuffer, offset: int): int {
    const r: int = rgba.readInt8(offset) & 0xFF
    const g: int = rgba.readInt8(offset + 1) & 0xFF
    const b: int = rgba.readInt8(offset + 2) & 0xFF
    return (r * 77 + g * 150 + b * 29) >> 8
}

// Read single grayscale byte with bounds masking.
export function readPixel(buffer: DirectBuffer, offset: int): int {
    return buffer.readInt8(offset) & 0xFF
}

// Convert RGBA buffer to grayscale (1 byte per pixel).
// rgbaStride is the byte stride between rows in the RGBA buffer (typically width * 4).
// Returns a new DirectBuffer of size width*height containing grayscale data.
// The caller is responsible for closing the returned buffer.
export function extractGrayscale(rgba: DirectBuffer, width: int, height: int, rgbaStride: int): DirectBuffer {
    const graySize: int = width * height
    const gray: DirectBuffer = new DirectBuffer(graySize)
    for (let y: int = 0; y < height; y++) {
        const rgbaRowOff: int = y * rgbaStride
        const grayRowOff: int = y * width
        for (let x: int = 0; x < width; x++) {
            gray.writeInt8(grayRowOff + x, rgbaToGray(rgba, rgbaRowOff + x * 4))
        }
    }
    return gray
}
