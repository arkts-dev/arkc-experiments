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

import { Assert, suite, test } from "@koalaui/harness"
import {
     Drawable,
     Paint,
     Pixmap,
     Surface,
     Matrix33,
     PictureRecorder,
     CanvasBase
} from "arktsx.graphics"
import { peekPixels_, rgbColor } from "./test-utils"

export function main(): void {
    suite("Drawable", () => {
        test("Check methods", () => {
            const width: int = 16
            const height: int = 16
            let fgColor: int = rgbColor(0xCC, 0xAA, 0xBB)
            let drawable: Drawable = makeRectDrawable(fgColor, width, height)
            let id: number = drawable.generationId
            drawable.notifyDrawingChanged()

            Assert.equal(id + 1, drawable.generationId, "Generation ID should not decrease")
        })

        test("Create Drawable", () => {
            const width: int = 16
            const height: int = 16

            const clearColor: int = rgbColor(0xAA, 0xBB, 0xCC)

            const fgColor: int = rgbColor(0xCC, 0xAA, 0xBB)

            let drawable: Drawable = makeRectDrawable(fgColor, width, height)

            let surface: Surface = Surface.makeRasterN32Premul(width, height)

            let pixels: Pixmap | null | undefined = draw(surface, (canvas: CanvasBase) => {
                canvas.clear(clearColor)
                canvas.drawDrawable(drawable, undefined, 1f)
            })

            for (let i: int = 0; i < height; i++) {
                for (let j: int = 0; j < width; j++) {
                    Assert.equal(pixels!.getColor(j, i), fgColor)
                }
            }
        })

        test("Draw Drawable", () => {
            const width: int = 16
            const height: int = 16
            const clearColor: int = rgbColor(0xAA, 0xBB, 0xCC)
            const fgColor: int = rgbColor(0xCC, 0xAA, 0xBB)
            let drawable: Drawable = makeRectDrawable(fgColor, width, height)

            // draw with identity matrix
            let surface: Surface = Surface.makeRasterN32Premul(width, height)
            let pixels: Pixmap | null | undefined = draw(surface, (canvas: CanvasBase) => {
                canvas.clear(clearColor)
                drawable.draw(canvas, Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1))
            })

            for (let i: int = 0; i < height; i++) {
                for (let j: int = 0; j < width; j++) {
                    Assert.equal(pixels!.getColor(j, i), fgColor)
                }
            }

            // draw with matrix
            surface = Surface.makeRasterN32Premul(width, height)
            pixels = draw(surface, (canvas: CanvasBase) => {
                canvas.clear(clearColor)
                drawable.draw(canvas, Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1))
            })

            for (let i: int = 0; i < height; i++) {
                for (let j: int = 0; j < width; j++) {
                    Assert.equal(pixels!.getColor(j, i), fgColor)
                }
            }
        })

        test("Make picture screenshot", () => {
            const width: int = 16
            const height: int = 16
            const clearColor: int = rgbColor(0xAA, 0xBB, 0xCC)
            let fgColor: int = rgbColor(0xCC, 0xAA, 0xBB)
            let drawable: Drawable = makeRectDrawable(fgColor, width, height)

            let picture = drawable.makePictureSnapshot()
            let surface: Surface = Surface.makeRasterN32Premul(width, height)
            let pixels: Pixmap | null | undefined = draw(surface, (canvas: CanvasBase) => {
                canvas.clear(clearColor)
                let paint: Paint = Paint.make()
                canvas.drawPicture(picture, Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1), 1f,  paint)
            })

            for (let i: int = 0; i < height; i++) {
                for (let j: int = 0; j < width; j++) {
                    Assert.equal(pixels!.getColor(j, i), fgColor)
                }
            }
        })
    })
}

function makeRectDrawable(color: int, width: int, height: int): Drawable {
    let recorder: PictureRecorder = PictureRecorder.make()
    let canvas = recorder.beginRecording(0, 0, width.toFloat(), height.toFloat())

    let paint: Paint = Paint.make()
    paint.color = color
    canvas.drawRect(0, 0, width.toFloat(), height.toFloat(), paint)

    let drawable: Drawable = recorder.finishRecordingAsDrawable()
    return drawable
}

function draw(surface: Surface, draw: (canvas: CanvasBase) => void): Pixmap | null | undefined {
    let canvas: CanvasBase = surface.canvas

    draw(canvas)

    let image = surface.makeImageSnapshot()

    let pixels: Pixmap | null | undefined = image.peekPixels_()

    Assert.isDefined(pixels)

    return pixels
}
