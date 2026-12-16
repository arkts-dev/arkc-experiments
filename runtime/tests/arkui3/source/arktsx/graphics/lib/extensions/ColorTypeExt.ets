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

export namespace ColorTypeExt {
    export function bytesPerPixel(value: ColorType): int {
        // @SuppressWarnings("non-exhaustive-switch")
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
        case ColorType.GRAY_8: return 1
        case ColorType.RGBA_F16NORM: return 8
        case ColorType.RGBA_F16: return 8
        case ColorType.RGBA_F32: return 16
        case ColorType.R8G8_UNORM: return 2
        case ColorType.A16_UNORM: return 2
        case ColorType.R16G16_UNORM: return 4
        case ColorType.A16_FLOAT: return 2
        case ColorType.R16G16_FLOAT: return 4
        case ColorType.R16G16B16A16_UNORM: return 8
        }
        throw new Error(`unexpected ColorType: ${value}`)
    }
}
