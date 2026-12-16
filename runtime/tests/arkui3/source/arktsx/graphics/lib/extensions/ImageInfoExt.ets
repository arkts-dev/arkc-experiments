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

import { ColorType } from "../generated/ColorType"
import { ColorAlphaType } from "../generated/ColorAlphaType"
import { ImageInfo } from "../generated/ImageInfo"
import { ColorSpace } from "../generated/ColorSpace"
import { ColorInfo } from "../generated/ColorInfo"
import { ColorTypeExt } from "./ColorTypeExt"

export namespace ImageInfoExt {
    export function make(width: int, height: int, colorType: ColorType, alphaType: ColorAlphaType, colorSpace?: ColorSpace): ImageInfo {
        return new ImageInfo(
            new ColorInfo(
                colorType,
                alphaType, 
                colorSpace ?? ColorSpace.makeSRGB() // TODO default param should be replace with optional in ets class
            ),
            width, 
            height
        )
    }


    export function bytesPerPixel(value: ColorType): int {
        return ColorTypeExt.bytesPerPixel(value)
    }
}

export function minRowBytes(this: ImageInfo): int {
    // @SuppressWarnings("redundant-non-null-assertion")
    return this.width * ColorTypeExt.bytesPerPixel(this.colorInfo!.colorType)
}

export function computeByteSize(this: ImageInfo, rowBytes: int): int {
    return ((this.height > 0) ? (this.height - 1) * rowBytes : 0) + 
            // @SuppressWarnings("redundant-non-null-assertion")
            this.width * ColorTypeExt.bytesPerPixel(this.colorInfo!.colorType)
}