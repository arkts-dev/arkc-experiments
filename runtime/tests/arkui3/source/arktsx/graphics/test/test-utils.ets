/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

import { Assert } from "@koalaui/harness"
import {
    ColorType,
    Data,
    Image,
    ImageInfo,
    SurfaceProps,
    ColorAlphaType,
    ColorInfo,
    ColorSpace,
    Pixmap,
    Rect,
    Extension,
} from "arktsx.graphics"

export function assertBuffersEqual(buffer1: ArrayBuffer, buffer2: ArrayBuffer, message?: string): void {
    Assert.deepEqual(Array.from(new Uint8Array(buffer1)), Array.from(new Uint8Array(buffer2)), message)
}

export function assertBufferEqualArray(buf: ArrayBuffer, array: Uint8Array, message?: string): void {
    Assert.deepEqual(Array.from(new Uint8Array(buf)), Array.from(array), message)
}

export function assertBuffersNotEqual(buffer1: ArrayBuffer, buffer2: ArrayBuffer, message?: string): void {
    Assert.notDeepEqual(Array.from(new Uint8Array(buffer1)), Array.from(new Uint8Array(buffer2)), message)
}

export get minRowBytes(this: ImageInfo): int {
    return this.width * bytesPerPixel(this.colorInfo.colorType)
}

export function assertCloseTo(actual: number, expected: number, delta: number = 1e-6): void {
    Assert.isTrue(Math.abs(actual - expected) <= delta, `Expected ${actual} to be close to ${expected} within ${delta}`)
}

export function computeByteSize_(this: ImageInfo, rowBytes: int): int {
    return ((this.height > 0) ? (this.height - 1) * rowBytes : 0) +
        this.width * bytesPerPixel(this.colorInfo.colorType)
}

export function bytesPerPixel(value: ColorType): int {
    switch (value) {
        case ColorType.UNKNOWN: return 0
        case ColorType.ALPHA_8: return 1
        case ColorType.RGB_565: return 2
        case ColorType.ARGB_4444: return 2
        case ColorType.RGBA_8888: return 4
        case ColorType.BGRA_8888: return 4
        case ColorType.RGB_888X: return 4
        case ColorType.RGBA_1010102: return 4
        case ColorType.RGB_101010X: return 4
        case ColorType.BGRA_1010102: return 4
        case ColorType.BGR_101010X: return 4
        case ColorType.BGR_101010X_XR: return 4
        case ColorType.BGRA_10101010_XR: return 8
        case ColorType.RGBA_10X6: return 8
        case ColorType.GRAY_8: return 1
        case ColorType.RGBA_F16NORM: return 8
        case ColorType.RGBA_F16: return 8
        case ColorType.RGB_F16F16F16X: return 8
        case ColorType.RGBA_F32: return 16
        case ColorType.R8G8_UNORM: return 2
        case ColorType.A16_UNORM: return 2
        case ColorType.A16_FLOAT: return 2
        case ColorType.R16_FLOAT: return 2
        case ColorType.R16G16_FLOAT: return 4
        case ColorType.R16_UNORM: return 2
        case ColorType.R16G16_UNORM: return 4
        case ColorType.R16G16B16A16_UNORM: return 8
        case ColorType.SRGBA_8888: return 4
        case ColorType.R8_UNORM: return 1
    }
    throw new Error(`unexpected ColorType: ${value}`)
}

export namespace ColorInfoExt {
    export function make(colorType: ColorType, alphaType: ColorAlphaType, colorSpace?: ColorSpace): ColorInfo {
        return new ColorInfo(colorType, alphaType, colorSpace ?? ColorSpace.makeSRGB())
    }
}

export namespace ColorTypeExt {
    let _N32: ColorType = ColorType.UNKNOWN

    export get N32(): ColorType {
        if (_N32 == ColorType.UNKNOWN) {
            _N32 = ColorType.fromValue(Extension.ColorType_GetN32())
        }
        return _N32
    }
}

export namespace ImageInfoExt {
    export function make(width: int, height: int, colorType: ColorType, alphaType: ColorAlphaType, colorSpace?: ColorSpace): ImageInfo {
        return new ImageInfo(
            ColorInfoExt.make(colorType, alphaType, colorSpace),
            width,
            height,
        )
    }

    export function makeN32(width: int, height: int, alphaType: ColorAlphaType, colorSpace?: ColorSpace): ImageInfo {
        return make(width, height, ColorTypeExt.N32, alphaType, colorSpace)
    }
}

export namespace RectExt {
    export function isEmpty(this: Rect): boolean {
        return this.right == this.left || this.top == this.bottom
    }
}

export namespace SurfacePropsExt {
    export const Default: SurfaceProps = SurfaceProps.empty()
}

export function toUnsigned(value: int): int {
    return value >>> 0
}

export function loadTestResource(relativePath: string): Data {
    // cwd is the package root under `arkts test`. The fixtures stay at their
    // historical packages/test/resources path: moving the large binary files
    // makes git re-send them (15 MB pack) on the next push, which Gitee stalls
    // on. See Testing_Guide → Graphics_Subsystem.
    const data = Data.makeFromFileName(`packages/test/resources/${relativePath}`)
    if (!data) {
        throw new Error(`Failed to load test resource: ${relativePath}`)
    }
    return data
}

export function peekPixels_(this: Image): Pixmap | undefined {
    const raster = this.makeRasterImage()
    const pixmap = Pixmap.makeNull()
    const success = raster.peekPixelsToPixmap(pixmap)
    if (success) {
        return pixmap
    } else {
        return undefined
    }
}

// native function _TextBlob_GetFirstBaseline(self: pointer, result: FixedArray<float>): boolean
//
// export function getFirstBaseline(this: TextBlob): float | undefined {
//     const firstBaseline: FixedArray<float> = new float[1]
//     const res: boolean = _TextBlob_GetFirstBaseline(this.ptr, firstBaseline)
//     if (res) {
//         return firstBaseline[0]
//     }
//     return undefined
// }

// native function _TextBlob_GetLastBaseline(self: pointer, result: FixedArray<float>): boolean
//
// export function getLastBaseline(this: TextBlob): float | undefined {
//     const lastBaseline: FixedArray<float> = new float[1]
//     const res: boolean = _TextBlob_GetLastBaseline(this.ptr, lastBaseline)
//     if (res) {
//         return lastBaseline[0]
//     }
//     return undefined
// }

export function rgbColor(r: int, g: int, b: int, a: int = 0xFF): int {
    return ((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)
}
