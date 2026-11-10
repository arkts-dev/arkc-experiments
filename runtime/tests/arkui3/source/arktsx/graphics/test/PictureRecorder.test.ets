/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
import { PictureRecorder, Paint } from "arktsx.graphics"

export function main(): void {
    suite("PictureRecorder") {
        test("make and beginRecording") {
            const recorder = PictureRecorder.make()
            Assert.isDefined(recorder)
            const canvas = recorder.beginRecording(0, 0, 100, 100)
            Assert.isDefined(canvas)
        }

        test("finishRecordingAsPicture") {
            const recorder = PictureRecorder.make()
            const canvas = recorder.beginRecording(0, 0, 100, 100)
            const paint = Paint.make()
            paint.color = 0xff000000.toInt()
            canvas.drawRect(0, 0, 50, 50, paint)
            const picture = recorder.finishRecordingAsPicture()
            Assert.isDefined(picture)
        }

        test("recording canvas is valid") {
            const recorder = PictureRecorder.make()
            const canvas = recorder.beginRecording(0, 0, 200, 200)
            Assert.isTrue(canvas.saveCount > 0)
        }
    }
}
