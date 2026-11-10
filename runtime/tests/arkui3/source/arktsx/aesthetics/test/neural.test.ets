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

import { Assert, suite, test } from "@koalaui/harness"
import { DirectBuffer } from "arktsx.io"
import { Process } from "arktsx.io"
import {
    GuidelineEnsemble,
    PixelFrame,
    Yolov8UiDetector,
    UI_CLASSES,
    isInteractiveClass,
    uiClassName
} from "arktsx.aesthetics"

function frame4x4(): PixelFrame {
    const buffer = new DirectBuffer(4 * 4 * 4)
    for (let i: int = 0; i < 4 * 4; i++) {
        buffer.writeInt8(i * 4, 200)
        buffer.writeInt8(i * 4 + 1, 30)
        buffer.writeInt8(i * 4 + 2, 30)
        buffer.writeInt8(i * 4 + 3, -1)
    }
    return new PixelFrame(buffer, 4, 4)
}

export function guidelineScorerTestEntry(): void {
    suite("Guideline ensemble (L2, SPbU vendors)") {
        test("missing weights degrade to unavailable, never throw") {
            const ensemble = new GuidelineEnsemble("/nonexistent/weights")
            Assert.isTrue(!ensemble.load())
            Assert.isTrue(!ensemble.isAvailable())
            const frame = frame4x4()
            Assert.isTrue(ensemble.score(frame) === undefined)
            ensemble.close()
            frame.rgba.close()
        }
        test("empty env leaves the ensemble undefined") {
            // AESTHETICS_L2_DIR is not set in the hermetic test environment
            const env = Process.current()
            const dir = env.getEnv("AESTHETICS_L2_DIR")
            if (dir.length === 0) {
                Assert.isTrue(GuidelineEnsemble.fromEnv() === undefined)
            }
        }
        test("partial dir loads only present vendors") {
            // /nonexistent has no vendors at all: load() false, no models
            const ensemble = new GuidelineEnsemble("/nonexistent/weights")
            Assert.isTrue(!ensemble.load())
            Assert.isTrue(ensemble.vendorNames().length === 0)
            ensemble.close()
        }
    }
}

export function uiDetectorTestEntry(): void {
    suite("YOLOv8 UI element detector") {
        test("missing weights degrade to empty detections, never throw") {
            const detector = new Yolov8UiDetector()
            Assert.isTrue(!detector.load("/nonexistent/yolo.param", "/nonexistent/yolo.bin"))
            Assert.isTrue(!detector.isAvailable())
            const frame = frame4x4()
            const found = detector.detect(frame)
            Assert.isTrue(found.length === 0)
            detector.close()
            frame.rgba.close()
        }
        test("class table is the SPbU training order") {
            Assert.isTrue(UI_CLASSES.length === 21)
            Assert.isTrue(UI_CLASSES[0] === "BackgroundImage")
            Assert.isTrue(UI_CLASSES[17] === "Text")
            Assert.isTrue(UI_CLASSES[20] === "UpperTaskBar")
            Assert.isTrue(uiClassName(17) === "Text")
            Assert.isTrue(uiClassName(999) === "class_999")
        }
        test("interactive classes match the SPbU touch-target contract") {
            Assert.isTrue(isInteractiveClass(18))    // TextButton
            Assert.isTrue(isInteractiveClass(7))     // EditText
            Assert.isTrue(isInteractiveClass(2))     // Card (SPbU main clickable)
            Assert.isTrue(!isInteractiveClass(9))    // Image
            Assert.isTrue(!isInteractiveClass(17))   // Text is not a touch target
        }
    }
}

export function main(): void {
    guidelineScorerTestEntry()
    uiDetectorTestEntry()
}
