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
import { ScrfdFaceDetector, GazeDetector } from "arktsx.cv"
import { readFileBinarySync } from "arktsx.io"

const SCRFD_PARAM = "models/scrfd_10g_kps-opt2.param"
const SCRFD_BIN = "models/scrfd_10g_kps-opt2.bin"
const GAZE_PARAM = "models/l2cs_gaze360_resnet50.param"
const GAZE_BIN = "models/l2cs_gaze360_resnet50.bin"
const FACE_RGB = "test/face.rgb"
const FACE_W: int = 320
const FACE_H: int = 320

export function main(): void {
    suite("gaze detector") {
        test("regresses pitch/yaw from a detected face") {
            const detector = new ScrfdFaceDetector()
            Assert.isTrue(detector.load(SCRFD_PARAM, SCRFD_BIN), "failed to load SCRFD")

            const rgb = readFileBinarySync(FACE_RGB)
            const faces = detector.detect(rgb, FACE_W, FACE_H, 3)
            Assert.isTrue(faces.length > 0, "expected at least one face")

            const gaze = new GazeDetector()
            Assert.isTrue(gaze.load(GAZE_PARAM, GAZE_BIN), "failed to load L2CS gaze model")

            const angles = gaze.estimate(rgb, FACE_W, FACE_H, 3, faces[0])
            Assert.isTrue(angles !== undefined, "expected gaze angles")
            Assert.isTrue(angles!.pitch >= -180.0f && angles!.pitch <= 180.0f, "pitch out of range")
            Assert.isTrue(angles!.yaw >= -180.0f && angles!.yaw <= 180.0f, "yaw out of range")
            console.log("[GAZE-TEST] pitch=" + angles!.pitch + " yaw=" + angles!.yaw)

            gaze.close()
            detector.close()
        }
    }
}
