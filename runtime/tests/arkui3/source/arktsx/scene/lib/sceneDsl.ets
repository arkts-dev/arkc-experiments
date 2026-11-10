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

// koala.scene.v1 — a flat, engine-neutral JSON scene description that a
// language model can emit directly and that this package converts into
// arktsx.scene primitives (Scene facade). The DSL names scene concepts
// (nodes, lights, camera, motion), not a particular engine, so the same
// document could target another backend.
//
// Schema (all sections optional; every vector is JSON floats):
//
// {
//   "version": "koala.scene.v1",
//   "environment": { "clearColor": [r, g, b, a], "ambientIntensity": 30000 },
//   "camera": {
//     "position": [x, y, z], "lookAt": [x, y, z], "up": [x, y, z],
//     "fovY": 45, "near": 0.1, "far": 100
//   },
//   "lights": [
//     {
//       "id": "key", "type": "directional|point|spot",
//       "intensity": 100000, "color": [r, g, b],
//       "position": [x, y, z],      // point/spot
//       "direction": [x, y, z]      // directional — points away from the light
//     }
//   ],
//   "nodes": [
//     {
//       "id": "name", "parent": "otherId",
//       "position": [x, y, z], "rotation": [x, y, z, w], "scale": [x, y, z],
//       "model": "path/to/scene.glb"
//     }
//   ],
//   "motion": {
//     "duration": 8,
//     "tracks": [
//       {
//         "target": "nodeOrLightId|camera",
//         "property": "position|rotation|scale|intensity|color|fovY",
//         "times": [0, 4, 8], "values": [...],   // flat, width floats per key
//         "interpolation": "linear|step"
//       }
//     ]
//   }
// }
//
// Colors are linear RGB(A) in [0, 1]; rotations are quaternions (x, y, z, w).
// `target` "camera" animates the camera (position = eye, fovY = field of view).

import { Color } from "arktsx.ui"
import { LightType, Position, PrimitiveType, Rotation, Scale, rotationFromDirection } from "./types"
import { Scene, SceneFrame } from "./scene"
import { Interpolation, KeyframeTrack, MotionProperty, SceneMotion, motionWidth } from "./motion"

// Resource caps: a scene document is small and authored by a model, so reject
// absurd counts before they exhaust native handles or CPU. Everything above
// these bounds is almost certainly a hostile or malformed document.
const MAX_LIGHTS: int = 1024
const MAX_NODES: int = 4096
const MAX_TRACKS: int = 1024
const MAX_KEYFRAMES: int = 65536
const MAX_FLOAT_ARRAY: int = 262144
const MAX_MODEL_PATH: int = 4096

// Largest keyframe width (a quaternion); the animation path reuses a scratch
// buffer of this size instead of allocating per track per frame.
const MAX_MOTION_WIDTH: int = 4

// A linear RGB(A) color, each channel in [0, 1].
export class ColorRGBA {
    r: float = 0.0f
    g: float = 0.0f
    b: float = 0.0f
    a: float = 1.0f

    constructor(r: float, g: float, b: float, a: float) {
        this.r = r
        this.g = g
        this.b = b
        this.a = a
    }
}

export class EnvironmentSpec {
    clearColor: ColorRGBA = new ColorRGBA(0.0f, 0.0f, 0.0f, 1.0f)
    ambientIntensity: float = 30000.0f
}

export class CameraSpec {
    position: Position = new Position(0.0f, 0.0f, 3.0f)
    lookAt: Position = Position.zero()
    up: Position = new Position(0.0f, 1.0f, 0.0f)
    fovY: float = 45.0f
    near: float = 0.1f
    far: float = 100.0f
}

export class LightSpec {
    id: string = ""
    type: LightType = LightType.DIRECTIONAL
    intensity: float = 1.0f
    color: ColorRGBA = new ColorRGBA(1.0f, 1.0f, 1.0f, 1.0f)
    position?: Position
    direction?: Position
}

export class MaterialSpec {
    color: ColorRGBA = new ColorRGBA(0.72f, 0.74f, 0.78f, 1.0f)
    metallic: float = 1.0f
    roughness: float = 0.25f
}

export class NodeSpec {
    id: string = ""
    parent?: string
    position: Position = Position.zero()
    rotation: Rotation = Rotation.identity()
    scale: Scale = Scale.uniform(1.0f)
    model?: string
    primitive?: PrimitiveType
    material?: MaterialSpec
}

export class SceneSpec {
    environment: EnvironmentSpec = new EnvironmentSpec()
    camera: CameraSpec = new CameraSpec()
    lights: LightSpec[] = []
    nodes: NodeSpec[] = []
    motion: SceneMotion = new SceneMotion()
}

/**
 * A Scene built from a {@link SceneSpec}: the native scene plus the id →
 * node-handle maps needed to drive keyframed motion against the named objects.
 * Call {@link applyMotion} each frame (with elapsed time) then {@link render}.
 */
export class SceneRuntime {
    readonly scene: Scene
    readonly spec: SceneSpec
    private nodeHandles: Map<string, int> = new Map<string, int>()
    private lightHandles: Map<string, int> = new Map<string, int>()
    private modelHandles: Map<string, int> = new Map<string, int>()
    private sampleScratch: float[] = new Array<float>()

    private constructor(scene: Scene, spec: SceneSpec) {
        this.scene = scene
        this.spec = spec
        for (let i = 0; i < MAX_MOTION_WIDTH; i++) {
            this.sampleScratch.push(0.0f)
        }
    }

    /**
     * Builds the static scene (environment, camera, lights, node hierarchy and
     * models) at the given render size. Returns undefined when the native
     * engine could not be created.
     */
    static build(spec: SceneSpec, width: int, height: int): SceneRuntime | undefined {
        const scene = Scene.create(width, height)
        if (scene === undefined) return undefined
        const runtime = new SceneRuntime(scene, spec)
        runtime.applyStatic()
        return runtime
    }

    /** Applies every motion track sampled at `time` (wrapped into duration). */
    applyMotion(time: float): void {
        const motion = this.spec.motion
        if (motion.tracks.length === 0) return
        const wrapped = SceneMotion.wrap(time, motion.duration)
        for (const track of motion.tracks) {
            this.applyTrack(track, wrapped)
        }
    }

    render(): SceneFrame | undefined {
        return this.scene.render()
    }

    resize(width: int, height: int): void {
        this.scene.resize(width, height)
    }

    dispose(): void {
        this.scene.dispose()
    }

    // --- Dynamic construction -------------------------------------------------
    // Mutate the built scene from UI controls (buttons/sliders). These are the
    // same primitives keyframed motion uses, exposed for live editing.

    /** Sets a light's intensity (lux for directionals, candela otherwise). */
    setLightIntensity(id: string, intensity: float): void {
        this.applyIntensity(id, intensity)
    }

    /** Sets a light's color (linear RGB in [0, 1]). */
    setLightColor(id: string, color: ColorRGBA): void {
        this.applyColor(id, [color.r, color.g, color.b])
    }

    /** Moves a node (or the camera when `id` is "camera"). */
    setNodePosition(id: string, position: Position): void {
        this.applyPosition(id, [position.x, position.y, position.z])
    }

    /** Rotates a node (quaternion x, y, z, w). */
    setNodeRotation(id: string, rotation: Rotation): void {
        this.applyNodeRotation(id, [rotation.x, rotation.y, rotation.z, rotation.w])
    }

    /** Scales a node. */
    setNodeScale(id: string, scale: Scale): void {
        this.applyNodeScale(id, [scale.x, scale.y, scale.z])
    }

    /** Adds a node (and its model, if any) to the live scene. */
    addNode(spec: NodeSpec): void {
        const node = this.scene.createNode()
        this.nodeHandles.set(spec.id, node)
        this.scene.setNodePosition(node, spec.position)
        this.scene.setNodeRotation(node, spec.rotation)
        this.scene.setNodeScale(node, spec.scale)
        const parentId = spec.parent
        if (parentId !== undefined) {
            const parent = this.nodeHandles.get(parentId)
            if (parent !== undefined) this.scene.setNodeParent(node, parent)
        }
        const model = spec.model
        if (model !== undefined) {
            const modelId = this.scene.loadModel(node, model)
            if (modelId >= 0) this.modelHandles.set(spec.id, modelId)
        }
        const primitive = spec.primitive
        if (primitive !== undefined) {
            this.scene.createPrimitive(node, primitive)
        }
        const material = spec.material
        if (material !== undefined) {
            this.scene.setPrimitiveMaterial(node, toUiColor(material.color),
                material.metallic, material.roughness)
        }
    }

    /** Removes a node (and its model, if any) from the live scene. */
    removeNode(id: string): void {
        const modelId = this.modelHandles.get(id)
        if (modelId !== undefined) {
            this.scene.destroyModel(modelId)
            this.modelHandles.delete(id)
        }
        const node = this.nodeHandles.get(id)
        if (node !== undefined) {
            this.scene.destroyNode(node)
            this.nodeHandles.delete(id)
        }
    }

    private applyStatic(): void {
        const environment = this.spec.environment
        this.scene.setClearColor(
            environment.clearColor.r,
            environment.clearColor.g,
            environment.clearColor.b,
            environment.clearColor.a
        )
        this.scene.setEnvironmentIntensity(environment.ambientIntensity)

        const camera = this.spec.camera
        this.scene.setCameraProjection(camera.fovY, camera.near, camera.far)
        this.scene.setCameraLookAt(camera.position, camera.lookAt, camera.up)

        // Create all nodes first so parents exist before setNodeParent runs.
        for (const node of this.spec.nodes) {
            this.nodeHandles.set(node.id, this.scene.createNode())
        }
        for (const node of this.spec.nodes) {
            const handle = this.nodeHandles.get(node.id)
            if (handle === undefined) continue
            this.scene.setNodePosition(handle, node.position)
            this.scene.setNodeRotation(handle, node.rotation)
            this.scene.setNodeScale(handle, node.scale)
        }
        for (const node of this.spec.nodes) {
            const parentId = node.parent
            if (parentId === undefined) continue
            const child = this.nodeHandles.get(node.id)
            const parent = this.nodeHandles.get(parentId)
            if (child !== undefined && parent !== undefined) {
                this.scene.setNodeParent(child, parent)
            }
        }
        for (const node of this.spec.nodes) {
            const model = node.model
            if (model === undefined) continue
            const handle = this.nodeHandles.get(node.id)
            if (handle !== undefined) {
                const modelId = this.scene.loadModel(handle, model)
                if (modelId >= 0) this.modelHandles.set(node.id, modelId)
            }
        }
        for (const node of this.spec.nodes) {
            const primitive = node.primitive
            if (primitive === undefined) continue
            const handle = this.nodeHandles.get(node.id)
            if (handle !== undefined) this.scene.createPrimitive(handle, primitive)
        }
        for (const node of this.spec.nodes) {
            const material = node.material
            if (material === undefined) continue
            const handle = this.nodeHandles.get(node.id)
            if (handle !== undefined) {
                this.scene.setPrimitiveMaterial(handle, toUiColor(material.color),
                    material.metallic, material.roughness)
            }
        }

        for (const light of this.spec.lights) {
            const handle = this.scene.createNode()
            this.lightHandles.set(light.id, handle)
            if (light.type === LightType.DIRECTIONAL) {
                const direction = light.direction
                if (direction !== undefined) {
                    this.scene.setNodeRotation(handle, rotationFromDirection(direction))
                }
            } else {
                const position = light.position
                if (position !== undefined) {
                    this.scene.setNodePosition(handle, position)
                }
            }
            this.scene.addLight(handle, light.type, light.intensity, toUiColor(light.color))
        }
    }

    private applyTrack(track: KeyframeTrack, time: float): void {
        track.sampleInto(time, this.sampleScratch)
        const value = this.sampleScratch
        switch (track.property) {
            case MotionProperty.POSITION:
                this.applyPosition(track.target, value)
                break
            case MotionProperty.ROTATION:
                this.applyNodeRotation(track.target, value)
                break
            case MotionProperty.SCALE:
                this.applyNodeScale(track.target, value)
                break
            case MotionProperty.INTENSITY:
                this.applyIntensity(track.target, value[0])
                break
            case MotionProperty.COLOR:
                this.applyColor(track.target, value)
                break
            case MotionProperty.FOVY:
                this.applyFovY(value[0])
                break
        }
    }

    private applyPosition(target: string, value: float[]): void {
        const position = new Position(value[0], value[1], value[2])
        if (target === "camera") {
            this.scene.setCameraLookAt(position, this.spec.camera.lookAt, this.spec.camera.up)
            return
        }
        const handle = this.lookupHandle(target)
        if (handle !== undefined) this.scene.setNodePosition(handle, position)
    }

    private applyNodeRotation(target: string, value: float[]): void {
        const handle = this.lookupHandle(target)
        if (handle === undefined) return
        this.scene.setNodeRotation(handle, new Rotation(value[0], value[1], value[2], value[3]))
    }

    private applyNodeScale(target: string, value: float[]): void {
        const handle = this.lookupHandle(target)
        if (handle === undefined) return
        this.scene.setNodeScale(handle, new Scale(value[0], value[1], value[2]))
    }

    private applyIntensity(target: string, value: float): void {
        const handle = this.lightHandles.get(target)
        if (handle !== undefined) this.scene.setLightIntensity(handle, value)
    }

    private applyColor(target: string, value: float[]): void {
        const handle = this.lightHandles.get(target)
        if (handle === undefined) return
        this.scene.setLightColor(handle, toUiColor(new ColorRGBA(value[0], value[1], value[2], 1.0f)))
    }

    private applyFovY(fovY: float): void {
        this.scene.setCameraProjection(fovY, this.spec.camera.near, this.spec.camera.far)
    }

    private lookupHandle(target: string): int | undefined {
        const node = this.nodeHandles.get(target)
        if (node !== undefined) return node
        return this.lightHandles.get(target)
    }
}

/** Parses a koala.scene.v1 document (a JSON string) into a typed {@link SceneSpec}. */
export function parseSceneSpec(json: string): SceneSpec {
    return parseSceneSpecElement(JSON.parseJsonElement(json))
}

/**
 * Parses a koala.scene.v1 document already decoded as a JSON element into a
 * typed {@link SceneSpec}. Lets a consumer that already holds the document as
 * a jsonx subtree (e.g. an A2UI component prop) avoid a serialize + re-parse
 * round trip.
 */
export function parseSceneSpecElement(root: jsonx.JsonElement): SceneSpec {
    if (root.jsonType !== jsonx.JsonType.JsonObject) {
        throw new Error("scene DSL root must be a JSON object")
    }
    const spec = new SceneSpec()

    const environment = optObject(root, "environment")
    if (environment !== undefined) parseEnvironment(environment, spec.environment)

    const camera = optObject(root, "camera")
    if (camera !== undefined) parseCamera(camera, spec.camera)

    const lights = optArray(root, "lights")
    if (lights !== undefined) {
        for (const lightElem of lights) {
            if (spec.lights.length >= MAX_LIGHTS) break
            const light = parseLight(lightElem)
            if (light !== undefined) spec.lights.push(light)
        }
    }

    const nodes = optArray(root, "nodes")
    if (nodes !== undefined) {
        for (const nodeElem of nodes) {
            if (spec.nodes.length >= MAX_NODES) break
            const node = parseNode(nodeElem)
            if (node !== undefined) spec.nodes.push(node)
        }
    }

    const motion = optObject(root, "motion")
    if (motion !== undefined) parseMotion(motion, spec.motion)

    return spec
}

function parseEnvironment(elem: jsonx.JsonElement, out: EnvironmentSpec): void {
    const clearColor = readColor(elem.tryGetElement("clearColor"))
    if (clearColor !== undefined) out.clearColor = clearColor
    out.ambientIntensity = optFloat(elem, "ambientIntensity", out.ambientIntensity)
}

function parseCamera(elem: jsonx.JsonElement, out: CameraSpec): void {
    const position = readVec3(elem.tryGetElement("position"))
    if (position !== undefined) out.position = position
    const lookAt = readVec3(elem.tryGetElement("lookAt"))
    if (lookAt !== undefined) out.lookAt = lookAt
    const up = readVec3(elem.tryGetElement("up"))
    if (up !== undefined) out.up = up
    out.fovY = optFloat(elem, "fovY", out.fovY)
    out.near = optFloat(elem, "near", out.near)
    out.far = optFloat(elem, "far", out.far)
}

function parseLight(elem: jsonx.JsonElement): LightSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const id = optString(elem, "id")
    const type = parseLightType(optString(elem, "type"))
    if (id === undefined || type === undefined) return undefined
    const light = new LightSpec()
    light.id = id
    light.type = type
    light.intensity = optFloat(elem, "intensity", light.intensity)
    const color = readColor(elem.tryGetElement("color"))
    if (color !== undefined) light.color = color
    light.position = readVec3(elem.tryGetElement("position"))
    light.direction = readVec3(elem.tryGetElement("direction"))
    return light
}

function parseNode(elem: jsonx.JsonElement): NodeSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const id = optString(elem, "id")
    if (id === undefined) return undefined
    const node = new NodeSpec()
    node.id = id
    node.parent = optString(elem, "parent")
    const position = readVec3(elem.tryGetElement("position"))
    if (position !== undefined) node.position = position
    const rotation = readQuat(elem.tryGetElement("rotation"))
    if (rotation !== undefined) {
        node.rotation = rotation
    } else {
        const euler = readVec3(elem.tryGetElement("rotationDegrees"))
        if (euler !== undefined) node.rotation = Rotation.fromEulerDegrees(euler.x, euler.y, euler.z)
    }
    const scale = readVec3(elem.tryGetElement("scale"))
    if (scale !== undefined) node.scale = new Scale(scale.x, scale.y, scale.z)
    const model = optString(elem, "model")
    if (model !== undefined && model.length <= MAX_MODEL_PATH) node.model = model
    const primitive = parsePrimitiveType(optString(elem, "primitive"))
    if (primitive !== undefined) node.primitive = primitive
    const material = optObject(elem, "material")
    if (material !== undefined) {
        node.material = parseMaterial(material)
    } else {
        const materialName = optString(elem, "material")
        if (materialName !== undefined) node.material = materialFromName(materialName)
    }
    return node
}

function parseMotion(elem: jsonx.JsonElement, out: SceneMotion): void {
    out.duration = optFloat(elem, "duration", 0.0f)
    const tracks = optArray(elem, "tracks")
    if (tracks === undefined) return
    for (const trackElem of tracks) {
        if (out.tracks.length >= MAX_TRACKS) break
        const track = parseTrack(trackElem)
        if (track !== undefined) out.tracks.push(track)
    }
}

function parseTrack(elem: jsonx.JsonElement): KeyframeTrack | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const target = optString(elem, "target")
    const property = parseProperty(optString(elem, "property"))
    if (target === undefined || property === undefined) return undefined
    const times = readFloatArray(elem.tryGetElement("times"))
    const values = readFloatArray(elem.tryGetElement("values"))
    if (times === undefined || values === undefined) return undefined
    const width = motionWidth(property)
    if (times.length === 0 || times.length > MAX_KEYFRAMES
        || values.length !== times.length * width) return undefined
    const track = new KeyframeTrack()
    track.target = target
    track.property = property
    track.width = width
    track.times = times
    track.values = values
    const interpolation = parseInterpolation(optString(elem, "interpolation"))
    track.interpolation = interpolation === undefined ? Interpolation.LINEAR : interpolation
    return track
}

function parseProperty(value: string | undefined): MotionProperty | undefined {
    if (value === "position") return MotionProperty.POSITION
    if (value === "rotation") return MotionProperty.ROTATION
    if (value === "scale") return MotionProperty.SCALE
    if (value === "intensity") return MotionProperty.INTENSITY
    if (value === "color") return MotionProperty.COLOR
    if (value === "fovY") return MotionProperty.FOVY
    return undefined
}

function parseInterpolation(value: string | undefined): Interpolation | undefined {
    if (value === "linear") return Interpolation.LINEAR
    if (value === "step") return Interpolation.STEP
    return undefined
}

function parseLightType(value: string | undefined): LightType | undefined {
    if (value === "directional") return LightType.DIRECTIONAL
    if (value === "point") return LightType.POINT
    if (value === "spot") return LightType.SPOT
    return undefined
}

export function parsePrimitiveType(value: string | undefined): PrimitiveType | undefined {
    if (value === "cube") return PrimitiveType.CUBE
    if (value === "cone") return PrimitiveType.CONE
    if (value === "cylinder") return PrimitiveType.CYLINDER
    if (value === "sphere") return PrimitiveType.SPHERE
    return undefined
}

function parseMaterial(elem: jsonx.JsonElement): MaterialSpec {
    const out = new MaterialSpec()
    const color = readColor(elem.tryGetElement("color"))
    if (color !== undefined) out.color = color
    out.metallic = optFloat(elem, "metallic", out.metallic)
    out.roughness = optFloat(elem, "roughness", out.roughness)
    return out
}

// A small named PBR palette so the authoring surface can say "gold" instead
// of emitting metallic/roughness pairs it will get wrong. Unknown names return
// undefined — the caller keeps its default material rather than guessing.
export function materialFromName(name: string): MaterialSpec | undefined {
    switch (name) {
        case "steel": return makeMaterial(0.74f, 0.76f, 0.80f, 0.0f, 0.40f)
        case "copper": return makeMaterial(0.82f, 0.48f, 0.24f, 0.0f, 0.45f)
        case "gold": return makeMaterial(0.95f, 0.75f, 0.18f, 0.0f, 0.40f)
        case "chrome": return makeMaterial(0.90f, 0.92f, 0.95f, 1.0f, 0.10f)
        case "ruby": return makeMaterial(0.70f, 0.10f, 0.15f, 0.0f, 0.30f)
        case "emerald": return makeMaterial(0.10f, 0.60f, 0.30f, 0.0f, 0.30f)
        case "sapphire": return makeMaterial(0.10f, 0.30f, 0.70f, 0.0f, 0.30f)
        case "obsidian": return makeMaterial(0.10f, 0.10f, 0.12f, 0.0f, 0.20f)
    }
    return undefined
}

function makeMaterial(r: float, g: float, b: float, metallic: float, roughness: float): MaterialSpec {
    const out = new MaterialSpec()
    out.color = new ColorRGBA(r, g, b, 1.0f)
    out.metallic = metallic
    out.roughness = roughness
    return out
}

function optObject(root: jsonx.JsonElement, key: string): jsonx.JsonElement | undefined {
    const value = root.tryGetElement(key)
    if (value === undefined || value.jsonType !== jsonx.JsonType.JsonObject) return undefined
    return value
}

function optArray(root: jsonx.JsonElement, key: string): jsonx.JsonElement[] | undefined {
    const value = root.tryGetElement(key)
    if (value === undefined || value.jsonType !== jsonx.JsonType.JsonArray) return undefined
    return value.asArray()
}

function optString(root: jsonx.JsonElement, key: string): string | undefined {
    const value = root.tryGetElement(key)
    if (value === undefined || value.jsonType !== jsonx.JsonType.JsonString) return undefined
    return value.asString()
}

function optFloat(root: jsonx.JsonElement, key: string, fallback: float): float {
    const value = root.tryGetElement(key)
    if (value === undefined) return fallback
    const doubleValue = value.tryAsDouble()
    // Reject NaN (the only double not equal to itself) and non-finite
    // magnitudes so a hostile document can't push NaN/inf into the camera or
    // light state.
    if (doubleValue === undefined || doubleValue !== doubleValue) return fallback
    if (doubleValue > 1.0e30 || doubleValue < -1.0e30) return fallback
    return doubleValue.toFloat()
}

function readFloatArray(elem: jsonx.JsonElement | undefined): float[] | undefined {
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonArray) return undefined
    const array = elem.asArray()
    if (array.length > MAX_FLOAT_ARRAY) return undefined
    const out = new Array<float>()
    for (let i = 0; i < array.length; i++) {
        const value = array[i].tryAsDouble()
        if (value === undefined || value !== value || value > 1.0e30 || value < -1.0e30) return undefined
        out.push(value.toFloat())
    }
    return out
}

function readVec3(elem: jsonx.JsonElement | undefined): Position | undefined {
    const values = readFloatArray(elem)
    if (values === undefined || values.length < 3) return undefined
    return new Position(values[0], values[1], values[2])
}

function readQuat(elem: jsonx.JsonElement | undefined): Rotation | undefined {
    const values = readFloatArray(elem)
    if (values === undefined || values.length < 4) return undefined
    return new Rotation(values[0], values[1], values[2], values[3])
}

function readColor(elem: jsonx.JsonElement | undefined): ColorRGBA | undefined {
    const values = readFloatArray(elem)
    if (values === undefined) return undefined
    if (values.length === 3) return new ColorRGBA(values[0], values[1], values[2], 1.0f)
    if (values.length === 4) return new ColorRGBA(values[0], values[1], values[2], values[3])
    return undefined
}

function toUiColor(color: ColorRGBA): Color {
    return Color.rgb(
        Math.round(color.r.toDouble() * 255.0).toInt(),
        Math.round(color.g.toDouble() * 255.0).toInt(),
        Math.round(color.b.toDouble() * 255.0).toInt()
    )
}
