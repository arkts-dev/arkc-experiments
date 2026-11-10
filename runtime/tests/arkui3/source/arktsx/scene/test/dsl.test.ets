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

// Headless tests for the koala.scene.v1 DSL: parsing, Euler rotations, the
// named material palette and the enum/string parse helpers. No native engine is
// created — these exercise pure ArkTS only.

import { Assert, suite, test } from "@koalaui/harness"
import {
    materialFromName,
    parsePrimitiveType,
    parseScenePreset,
    parseSceneSpec,
    parseSceneSpecElement,
    Position,
    PrimitiveType,
    Rotation,
    rotationFromDirection,
    ScenePreset,
} from "arktsx.scene"

export function main(): void {
    suite("scene DSL") {
        test("parseSceneSpec parses environment, camera, lights, nodes and motion") {
            const json = `{
                "environment": {"clearColor": [0.1, 0.2, 0.3, 1.0], "ambientIntensity": 40000},
                "camera": {"position": [0, 1, 5], "lookAt": [0, 0, 0], "up": [0, 1, 0], "fovY": 50},
                "lights": [{"id": "key", "type": "directional", "intensity": 100000, "direction": [0, -1, 0]}],
                "nodes": [{"id": "hero", "position": [1, 2, 3], "rotationDegrees": [0, 90, 0]}],
                "motion": {"duration": 4, "tracks": [{"target": "hero", "property": "rotation", "times": [0, 4], "values": [0, 0, 0, 1, 0, 1, 0, 0]}]}
            }`
            const spec = parseSceneSpec(json)
            Assert.equal(spec.environment.ambientIntensity.toDouble(), 40000.0)
            Assert.isTrue(Math.abs(spec.environment.clearColor.r.toDouble() - 0.1) < 0.001)
            Assert.equal(spec.camera.fovY.toDouble(), 50.0)
            Assert.equal(spec.lights.length, 1)
            Assert.equal(spec.lights[0].id, "key")
            Assert.equal(spec.nodes.length, 1)
            Assert.isTrue(Math.abs(spec.nodes[0].rotation.y.toDouble() - 0.7071) < 0.001)
            Assert.equal(spec.motion.duration.toDouble(), 4.0)
            Assert.equal(spec.motion.tracks.length, 1)
        }

        test("parseSceneSpecElement accepts a jsonx element") {
            const root = JSON.parseJsonElement(`{"nodes": [{"id": "a", "scale": [2, 3, 4]}]}`)
            const spec = parseSceneSpecElement(root)
            Assert.equal(spec.nodes.length, 1)
            Assert.equal(spec.nodes[0].scale.x.toDouble(), 2.0)
            Assert.equal(spec.nodes[0].scale.z.toDouble(), 4.0)
        }

        test("rotationDegrees parses Euler angles to a quaternion") {
            const spec = parseSceneSpec(`{"nodes": [{"id": "a", "rotationDegrees": [0, 180, 0]}]}`)
            const rotation = spec.nodes[0].rotation
            Assert.isTrue(Math.abs(rotation.y.toDouble() - 1.0) < 0.001)
            Assert.isTrue(Math.abs(rotation.w.toDouble()) < 0.001)
        }

        test("materialFromName maps known names and rejects unknown") {
            const gold = materialFromName("gold")
            Assert.isDefined(gold)
            Assert.equal(gold!.metallic.toDouble(), 0.0)
            Assert.isTrue(Math.abs(gold!.roughness.toDouble() - 0.4) < 0.001)
            Assert.isTrue(materialFromName("unknown") === undefined)
        }

        test("parsePrimitiveType and parseScenePreset parse known names") {
            Assert.equal(parsePrimitiveType("sphere"), PrimitiveType.SPHERE)
            Assert.isTrue(parsePrimitiveType("bogus") === undefined)
            Assert.equal(parseScenePreset("orbit"), ScenePreset.ORBIT)
            Assert.isTrue(parseScenePreset("bogus") === undefined)
        }

        test("Rotation.fromEulerDegrees and compose") {
            const yaw = Rotation.fromEulerDegrees(0.0f, 90.0f, 0.0f)
            Assert.isTrue(Math.abs(yaw.y.toDouble() - 0.7071) < 0.001)
            Assert.isTrue(Math.abs(yaw.w.toDouble() - 0.7071) < 0.001)
            const composed = Rotation.compose(Rotation.identity(), yaw)
            Assert.isTrue(Math.abs(composed.y.toDouble() - yaw.y.toDouble()) < 0.001)
            Assert.isTrue(Math.abs(composed.w.toDouble() - yaw.w.toDouble()) < 0.001)
        }

        test("rotationFromDirection maps straight-down to identity") {
            const down = rotationFromDirection(new Position(0.0f, -1.0f, 0.0f))
            Assert.isTrue(Math.abs(down.x.toDouble()) < 0.001)
            Assert.isTrue(Math.abs(down.y.toDouble()) < 0.001)
            Assert.isTrue(Math.abs(down.z.toDouble()) < 0.001)
            Assert.isTrue(Math.abs(down.w.toDouble() - 1.0) < 0.001)
        }
    }
}
