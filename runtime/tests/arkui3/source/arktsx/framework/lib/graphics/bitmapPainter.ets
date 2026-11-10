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

import { ImagePainter, ImagePainterType } from "./imagePainter"
import {
    Bitmap,
    Canvas,
    FilterTileMode,
    Matrix33,
    Paint,
    Rect,
    Rectangle,
    SamplingMode,
    samplingModeDefault,
} from "arktsx.graphics"

/**
 * @internal
 */
export class BitmapPainter implements ImagePainter {
    type?: ImagePainterType
    private bitmap: Bitmap

    constructor(bitmap: Bitmap) {
        this.bitmap = bitmap
        this.type = ImagePainterType.Custom
    }

    paintTiled(canvas: Canvas, tileRect: Rect, dstRect: Rect, paint: Paint, sampling?: SamplingMode): void {
        let image = this.bitmap.makeImage()
        let scaleX = (tileRect.right - tileRect.left) / this.width
        let scaleY = (tileRect.bottom - tileRect.top) / this.height
        let mat = Matrix33.create(
            scaleX.toFloat(), 0.0f, tileRect.left.toFloat(),
            0.0f, scaleY.toFloat(), tileRect.top.toFloat(),
            0.0f, 0.0f, 1.0f
        );
        let shader = image.makeShader(mat, FilterTileMode.REPEAT, FilterTileMode.REPEAT, sampling ?? samplingModeDefault)
        paint.shader = shader
        canvas.drawRect(dstRect.left, dstRect.top, dstRect.right, dstRect.bottom, paint)
        paint.shader = undefined
        shader.close()
        image.close()
    }

    get width(): number {
        return this.bitmap.imageInfo.width.toFloat()
    }

    get height(): number {
        return this.bitmap.imageInfo.height.toFloat()
    }

    paint(canvas: Canvas, rect: Rect, paint: Paint, sampling?: SamplingMode, fill?: boolean): void {
        let image = this.bitmap.makeImage()
        canvas.drawImageRect(image, Rectangle.makeWH(this.width.toFloat(), this.height.toFloat()), rect, sampling ?? samplingModeDefault, paint, true)
        image.close()
    }

    close(): void {
        this.bitmap.close()
    }
}
