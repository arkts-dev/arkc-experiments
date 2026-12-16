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

import { Image, Paint, CanvasBase } from "../generated"
import { RectExt } from "./RectExt"
import { SamplingModeExt } from "./SamplingModeExt"

export function drawImage(this: CanvasBase, image: Image, left: float, top: float, paint: Paint): void {
    this.drawImageRect(
        image,
        RectExt.makeWH(image.imageInfo.width.toFloat(), image.imageInfo.height.toFloat()),
        RectExt.makeXYWH(left, top, image.imageInfo.width.toFloat(), image.imageInfo.height.toFloat()),
        SamplingModeExt.linear(),
        paint,
        false
    )
}
