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

// Scene presets: a compact authoring surface over the koala.scene.v1 DSL. A
// language model says "a gold sphere on a turntable" and the client expands
// that into the full scene document — framed camera, three-point light rig and
// keyframed motion — so the author never emits quaternions, light rigs or
// camera lookAt math by hand. The low-level `spec` document stays available as
// an escape hatch for exact scenes.

import { LightType, Position, PrimitiveType, Scale } from "./types"
import { ColorRGBA, LightSpec, materialFromName, NodeSpec, SceneSpec } from "./sceneDsl"
import { Interpolation, KeyframeTrack, MotionProperty, SceneMotion } from "./motion"

/** The built-in scene shapes a preset expands to. */
export enum ScenePreset {
    TURNTABLE = 0, // hero object, slowly rotating about Y
    SHOWCASE = 1,  // static hero object
    ORBIT = 2,     // camera orbits a static hero
}

/** Parses the wire spelling of a preset; unknown names return undefined. */
export function parseScenePreset(value: string): ScenePreset | undefined {
    if (value === "turntable") return ScenePreset.TURNTABLE
    if (value === "showcase") return ScenePreset.SHOWCASE
    if (value === "orbit") return ScenePreset.ORBIT
    return undefined
}

/** The knobs a compact scene author sets; everything else is owned by the preset. */
export class ScenePresetOptions {
    preset: ScenePreset = ScenePreset.TURNTABLE
    /** Bundled asset name or URL of the hero model; empty when a primitive is used instead. */
    model?: string
    /** Procedural hero shape, used when no model is given. */
    primitive?: PrimitiveType
    /** Named material from the DSL palette ("gold", "copper", …). */
    material?: string
    /** Uniform hero scale (models carry wildly different native sizes). */
    scale: float = 1.0f
    /** Turntable only: whether the hero rotates. */
    autoRotate: boolean = true
    /** Clear color override; the preset's default when absent. */
    background?: ColorRGBA
}

// The proven demo rig: neutral clear color, a camera just above the horizon
// looking at the origin, and a key/fill/rim light rig that reads on any
// material. Shared by every preset so the look stays consistent.
const AMBIENT_INTENSITY: float = 30000.0f
const TURNTABLE_DURATION: float = 8.0f

function threePointRig(): LightSpec[] {
    const key = new LightSpec()
    key.id = "key"
    key.type = LightType.DIRECTIONAL
    key.intensity = 110000.0f
    key.color = new ColorRGBA(1.0f, 0.98f, 0.94f, 1.0f)
    key.direction = new Position(-0.4f, -0.85f, -0.35f)

    const fill = new LightSpec()
    fill.id = "fill"
    fill.type = LightType.DIRECTIONAL
    fill.intensity = 20000.0f
    fill.color = new ColorRGBA(0.73f, 0.82f, 1.0f, 1.0f)
    fill.direction = new Position(0.6f, -0.5f, 0.55f)

    const rim = new LightSpec()
    rim.id = "rim"
    rim.type = LightType.POINT
    rim.intensity = 600000.0f
    rim.color = new ColorRGBA(1.0f, 0.71f, 0.39f, 1.0f)
    rim.position = new Position(1.8f, 2.0f, 1.4f)

    return [key, fill, rim]
}

// A full turn about Y, sampled through three keyframes (0, 180, 360 degrees)
// so the quaternion lerp never passes through the degenerate zero quaternion
// and the loop wraps seamlessly.
function turntableMotion(): SceneMotion {
    const motion = new SceneMotion()
    motion.duration = TURNTABLE_DURATION
    const track = new KeyframeTrack()
    track.target = "hero"
    track.property = MotionProperty.ROTATION
    track.width = 4
    track.interpolation = Interpolation.LINEAR
    track.times = [0.0f, 4.0f, 8.0f]
    track.values = [
        0.0f, 0.0f, 0.0f, 1.0f,
        0.0f, 1.0f, 0.0f, 0.0f,
        0.0f, 0.0f, 0.0f, -1.0f,
    ]
    motion.tracks.push(track)
    return motion
}

// The camera circles the hero at a fixed height, always looking at the origin
// (the camera spec's lookAt is fixed, so the motion only moves the eye).
function orbitMotion(): SceneMotion {
    const motion = new SceneMotion()
    motion.duration = TURNTABLE_DURATION
    const track = new KeyframeTrack()
    track.target = "camera"
    track.property = MotionProperty.POSITION
    track.width = 3
    track.interpolation = Interpolation.LINEAR
    track.times = [0.0f, 2.0f, 4.0f, 6.0f, 8.0f]
    track.values = [
        0.0f, 0.4f, 5.0f,
        5.0f, 0.4f, 0.0f,
        0.0f, 0.4f, -5.0f,
        -5.0f, 0.4f, 0.0f,
        0.0f, 0.4f, 5.0f,
    ]
    motion.tracks.push(track)
    return motion
}

/**
 * Expands a compact scene description into a full koala.scene.v1 {@link SceneSpec}
 * ready for {@link SceneRuntime}. The rig (environment, camera, lights) is owned
 * by the preset; the author only supplies the hero and its motion.
 */
export function expandScenePreset(options: ScenePresetOptions): SceneSpec {
    const spec = new SceneSpec()
    spec.environment.ambientIntensity = AMBIENT_INTENSITY
    // Fresh instances per expansion: module-level `const` holds a mutable
    // ColorRGBA/Position by reference, and sharing it across specs would let a
    // later in-place mutation corrupt every already-built scene.
    spec.environment.clearColor = options.background ?? new ColorRGBA(0.25f, 0.28f, 0.35f, 1.0f)

    spec.camera.position = new Position(0.0f, 0.4f, 5.0f)
    spec.camera.lookAt = Position.zero()
    spec.camera.up = new Position(0.0f, 1.0f, 0.0f)
    spec.camera.fovY = 45.0f

    const hero = new NodeSpec()
    hero.id = "hero"
    hero.model = options.model
    hero.primitive = options.primitive
    hero.scale = Scale.uniform(options.scale)
    const materialName = options.material
    if (materialName !== undefined) hero.material = materialFromName(materialName)
    spec.nodes.push(hero)

    spec.lights = threePointRig()

    if (options.preset === ScenePreset.TURNTABLE && options.autoRotate) {
        spec.motion = turntableMotion()
    } else if (options.preset === ScenePreset.ORBIT) {
        spec.motion = orbitMotion()
    }
    return spec
}
