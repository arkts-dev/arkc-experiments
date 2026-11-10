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

// Headless tests for the compact preset layer: expandScenePreset owns the rig
// (framed camera, three-point lights, motion), so these assert that structure
// without touching the native engine.

import { Assert, suite, test } from "@koalaui/harness"
import {
    ColorRGBA,
    expandScenePreset,
    MotionProperty,
    PrimitiveType,
    ScenePreset,
    ScenePresetOptions,
} from "arktsx.scene"

export function main(): void {
    suite("scene presets") {
        test("turntable expands to hero + three-point rig + rotation motion") {
            const options = new ScenePresetOptions()
            options.preset = ScenePreset.TURNTABLE
            options.model = "Fox.glb"
            const spec = expandScenePreset(options)
            Assert.equal(spec.nodes.length, 1)
            Assert.equal(spec.nodes[0].id, "hero")
            Assert.equal(spec.nodes[0].model as string, "Fox.glb")
            Assert.equal(spec.lights.length, 3)
            Assert.equal(spec.motion.tracks.length, 1)
            Assert.equal(spec.motion.tracks[0].target, "hero")
            Assert.equal(spec.motion.tracks[0].property, MotionProperty.ROTATION)
        }

        test("turntable with autoRotate false produces no motion") {
            const options = new ScenePresetOptions()
            options.preset = ScenePreset.TURNTABLE
            options.primitive = PrimitiveType.SPHERE
            options.autoRotate = false
            const spec = expandScenePreset(options)
            Assert.equal(spec.motion.tracks.length, 0)
        }

        test("showcase produces a static hero with the full rig") {
            const options = new ScenePresetOptions()
            options.preset = ScenePreset.SHOWCASE
            options.primitive = PrimitiveType.CUBE
            const spec = expandScenePreset(options)
            Assert.equal(spec.nodes.length, 1)
            Assert.equal(spec.lights.length, 3)
            Assert.equal(spec.motion.tracks.length, 0)
        }

        test("orbit moves the camera around a static hero") {
            const options = new ScenePresetOptions()
            options.preset = ScenePreset.ORBIT
            options.primitive = PrimitiveType.SPHERE
            const spec = expandScenePreset(options)
            Assert.equal(spec.motion.tracks.length, 1)
            Assert.equal(spec.motion.tracks[0].target, "camera")
            Assert.equal(spec.motion.tracks[0].property, MotionProperty.POSITION)
        }

        test("material and background overrides reach the hero and environment") {
            const options = new ScenePresetOptions()
            options.preset = ScenePreset.SHOWCASE
            options.primitive = PrimitiveType.SPHERE
            options.material = "copper"
            options.background = new ColorRGBA(0.5f, 0.5f, 0.5f, 1.0f)
            const spec = expandScenePreset(options)
            Assert.isDefined(spec.nodes[0].material)
            Assert.isTrue(Math.abs(spec.nodes[0].material!.roughness.toDouble() - 0.45) < 0.001)
            Assert.isTrue(Math.abs(spec.environment.clearColor.r.toDouble() - 0.5) < 0.001)
        }
    }
}
