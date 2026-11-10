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

import { Assert, suite, test } from "@koalaui/harness"
import { Picture, PictureRecorder, Rect, Canvas, Paint } from "arktsx.graphics"

export function main(): void {
    suite("Picture") {
        test("placeholder works") {
            let rect = Rect.create(1, 3, 7, 11)
            let placeholder = Picture.makePlaceholder(rect)
            Assert.equal(placeholder.cullRect.left, rect.left)
            Assert.equal(placeholder.cullRect.top, rect.top)
            Assert.equal(placeholder.cullRect.right, rect.right)
            Assert.equal(placeholder.cullRect.bottom, rect.bottom)
        }

        test("uniqueId works properly") {
            let rect = Rect.create(1, 3, 7, 11)
            let placeholder = Picture.makePlaceholder(rect)
            Assert.equal(placeholder.uniqueId, placeholder.uniqueId)

            let anotherPlaceholder = Picture.makePlaceholder(rect)
            Assert.equal(anotherPlaceholder.uniqueId, anotherPlaceholder.uniqueId)
            Assert.notEqual(placeholder.uniqueId, anotherPlaceholder.uniqueId)
        }

        test("approximateOpCount is available") {
            let rect = Rect.create(0, 0, 4, 4)
            let placeholder = Picture.makePlaceholder(rect)
            let opCount = placeholder.approximateOpCount
            Assert.isTrue(opCount >= 0)
        }

        test("approximateBytesUsed is available") {
            let rect = Rect.create(0, 0, 4, 4)
            let placeholder = Picture.makePlaceholder(rect)
            let bytesUsed = placeholder.approximateBytesUsed
            Assert.isTrue(bytesUsed >= 0)
        }
    }

    suite("PictureRecorder") {
        test("recording canvas is undefined by default") {
            let recorder = PictureRecorder.make()
            Assert.isUndefined(recorder.recordingCanvas)
        }

        test("recording canvas is defined after beginRecording") {
            let recorder = PictureRecorder.make()
            let canvas = recorder.beginRecording(0, 0, 4, 4)
            Assert.isDefined(recorder.recordingCanvas)
            Assert.isDefined(canvas)
        }

        test("picture cull rect matches recorder rect") {
            let recorder = PictureRecorder.make()
            let canvas = recorder.beginRecording(0, 0, 4, 4)
            canvas.clear(0xffaabbcc.toInt())
            let picture = recorder.finishRecordingAsPicture()

            Assert.equal(picture.cullRect.left, 0)
            Assert.equal(picture.cullRect.top, 0)
            Assert.equal(picture.cullRect.right, 4)
            Assert.equal(picture.cullRect.bottom, 4)
        }

        test("can record drawable") {
            let recorder = PictureRecorder.make()
            let canvas = recorder.beginRecording(0, 0, 4, 4)
            canvas.clear(0xff00ff00.toInt())
            let drawable = recorder.finishRecordingAsDrawable()

            Assert.isDefined(drawable)
        }

        test("multiple pictures have different uniqueIds") {
            let recorder1 = PictureRecorder.make()
            let canvas1 = recorder1.beginRecording(0, 0, 4, 4)
            let picture1 = recorder1.finishRecordingAsPicture()

            let recorder2 = PictureRecorder.make()
            let canvas2 = recorder2.beginRecording(0, 0, 4, 4)
            let picture2 = recorder2.finishRecordingAsPicture()

            Assert.notEqual(picture1.uniqueId, picture2.uniqueId)
        }
    }
}
