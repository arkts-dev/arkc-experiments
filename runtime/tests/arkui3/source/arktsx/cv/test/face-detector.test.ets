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
import { ScrfdFaceDetector, EyeTracker } from "arktsx.cv"
import { readFileBinarySync } from "arktsx.io"

const MODEL_PARAM = "models/scrfd_10g_kps-opt2.param"
const MODEL_BIN = "models/scrfd_10g_kps-opt2.bin"
const FACE_RGB = "test/face.rgb"
const FACE_W = 320
const FACE_H = 320

export function main(): void {
    suite("face detector") {

        test("detects a face with eye landmarks") {
            const detector = new ScrfdFaceDetector()
            Assert.isTrue(detector.load(MODEL_PARAM, MODEL_BIN), "failed to load SCRFD model")

            const rgb = readFileBinarySync(FACE_RGB)
            const faces = detector.detect(rgb, FACE_W, FACE_H, 3)
            Assert.isTrue(faces.length > 0, "expected at least one face")

            const face = faces[0]
            Assert.isTrue(face.confidence > 0.5, `low confidence: ${face.confidence}`)
            Assert.equal(face.landmarks.length, 5)

            const gaze = new EyeTracker().estimate(face)
            Assert.isTrue(gaze !== undefined, "expected a gaze result")

            detector.close()
        }
    }
}
