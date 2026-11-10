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

// Headless tests for the keyframe motion evaluator: property widths, sampling
// (single keyframe, linear, step) and duration wrapping.

import { Assert, suite, test } from "@koalaui/harness"
import {
    Interpolation,
    KeyframeTrack,
    MotionProperty,
    motionWidth,
    SceneMotion,
} from "arktsx.scene"

export function main(): void {
    suite("scene motion") {
        test("motionWidth maps properties to keyframe widths") {
            Assert.equal(motionWidth(MotionProperty.POSITION), 3)
            Assert.equal(motionWidth(MotionProperty.ROTATION), 4)
            Assert.equal(motionWidth(MotionProperty.SCALE), 3)
            Assert.equal(motionWidth(MotionProperty.INTENSITY), 1)
            Assert.equal(motionWidth(MotionProperty.COLOR), 3)
            Assert.equal(motionWidth(MotionProperty.FOVY), 1)
        }

        test("single keyframe returns that keyframe for any time") {
            const track = new KeyframeTrack()
            track.property = MotionProperty.POSITION
            track.width = 3
            track.times = [0.0f]
            track.values = [1.0f, 2.0f, 3.0f]
            const out = [0.0f, 0.0f, 0.0f]
            track.sampleInto(5.0f, out)
            Assert.equal(out[0].toDouble(), 1.0)
            Assert.equal(out[1].toDouble(), 2.0)
            Assert.equal(out[2].toDouble(), 3.0)
        }

        test("linear interpolation blends between keyframes") {
            const track = new KeyframeTrack()
            track.property = MotionProperty.POSITION
            track.width = 3
            track.times = [0.0f, 10.0f]
            track.values = [0.0f, 0.0f, 0.0f, 10.0f, 0.0f, 0.0f]
            track.interpolation = Interpolation.LINEAR
            const out = [0.0f, 0.0f, 0.0f]
            track.sampleInto(5.0f, out)
            Assert.isTrue(Math.abs(out[0].toDouble() - 5.0) < 0.001)
            Assert.isTrue(Math.abs(out[1].toDouble()) < 0.001)
        }

        test("step interpolation holds the earlier keyframe") {
            const track = new KeyframeTrack()
            track.property = MotionProperty.POSITION
            track.width = 3
            track.times = [0.0f, 10.0f]
            track.values = [0.0f, 0.0f, 0.0f, 10.0f, 0.0f, 0.0f]
            track.interpolation = Interpolation.STEP
            const out = [0.0f, 0.0f, 0.0f]
            track.sampleInto(5.0f, out)
            Assert.isTrue(Math.abs(out[0].toDouble()) < 0.001)
        }

        test("SceneMotion.wrap wraps time into the duration") {
            Assert.equal(SceneMotion.wrap(12.0f, 8.0f).toDouble(), 4.0)
            Assert.equal(SceneMotion.wrap(-2.0f, 8.0f).toDouble(), 6.0)
            Assert.equal(SceneMotion.wrap(3.0f, 0.0f).toDouble(), 3.0)
        }
    }
}
