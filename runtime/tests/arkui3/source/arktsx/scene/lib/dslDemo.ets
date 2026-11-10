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

// Scene DSL demo: a scene authored entirely as a JSON document, parsed by
// sceneDsl.ets and rendered through SceneRuntime. Shows the same three-point
// rig + model as the imperative demo tab, but expressed as data, with a
// keyframed rotation track driven by a 60 Hz frame clock.

import { memo } from "arkui.incremental.runtime.annotations"
import {
    findCurrentStateManager,
    memoize,
    memoizeDisposable,
    mutableState,
    once,
    periodicAnimation,
    remember,
    rememberAnimatedState,
    rememberControlledScope,
    rememberDisposable,
    rememberMutableState,
    scheduleCallback,
    MutableState,
} from "arkui.incremental.runtime"
import {
    Alignment,
    Button,
    ButtonCornersType,
    ButtonViewType,
    Color,
    Column,
    Container,
    HorizontalAlignment,
    ImageCore,
    ImageFit,
    ImagePainter,
    ImageStyle,
    indents,
    Row,
    SizePolicy,
    Slider,
    Text,
    TextStyle,
    VerticalAlignment,
    rememberSliderState,
} from "arktsx.ui"
import { FontStyle, PointerEvent } from "arktsx.graphics"
import { Process } from "arktsx.io"
import { SceneFrame } from "./scene"
import { ColorRGBA, MaterialSpec, NodeSpec, SceneRuntime, SceneSpec, parseSceneSpec } from "./sceneDsl"
import { Position, PrimitiveType, Scale } from "./types"

function modelPath(name: string): string {
    const assetsDir = Process.current().getEnv("ARKUI3_ASSETS_DIR")
    return assetsDir.length > 0 ? `${assetsDir}/models/${name}` : `assets/models/${name}`
}

/** Converts a UI [Color] (0-255 channels) to the DSL's [ColorRGBA] (0-1). */
function colorToRGBA(color: Color): ColorRGBA {
    return new ColorRGBA(
        color.red.toFloat() / 255.0f,
        color.green.toFloat() / 255.0f,
        color.blue.toFloat() / 255.0f,
        1.0f
    )
}

/** What kind of object can be added at runtime. */
enum AddedKind {
    CUBE,
    CONE,
    CYLINDER,
    SPHERE,
    FOX,
    HELMET,
}

/** Mutable construction state, held in a `remember`-ed object so it survives
 * re-renders while staying non-reactive (only `commandVersion` is reactive). */
class SceneBuilder {
    addedCount: int = 0
    lastProcessed: int = 0
    pendingAdd: NodeSpec | undefined = undefined
    pendingRemove: string | undefined = undefined
}

/** Where a newly-added object lands: on a ring around the pivot. */
function addedObjectPosition(index: int): Position {
    const angle = index.toDouble() * 2.0 * Math.PI / 6.0
    return new Position(
        (Math.cos(angle) * 1.4).toFloat(),
        (Math.sin(angle) * 1.4).toFloat(),
        0.0f
    )
}

/** Steel: neutral gray, low metallic so it stays visible under the SH irradiance. */
function steelMaterial(): MaterialSpec {
    const m = new MaterialSpec()
    m.color = new ColorRGBA(0.74f, 0.76f, 0.80f, 1.0f)
    m.metallic = 0.0f
    m.roughness = 0.4f
    return m
}

/** Copper: warm orange-brown. */
function copperMaterial(): MaterialSpec {
    const m = new MaterialSpec()
    m.color = new ColorRGBA(0.82f, 0.48f, 0.24f, 1.0f)
    m.metallic = 0.0f
    m.roughness = 0.45f
    return m
}

/** Gold: yellow with a slight sheen. */
function goldMaterial(): MaterialSpec {
    const m = new MaterialSpec()
    m.color = new ColorRGBA(0.95f, 0.75f, 0.18f, 1.0f)
    m.metallic = 0.0f
    m.roughness = 0.4f
    return m
}

/** Builds a NodeSpec for `kind` at `position` (per-model scale applied). */
function addedSpec(kind: AddedKind, id: string, position: Position): NodeSpec {
    const spec = new NodeSpec()
    spec.id = id
    spec.parent = "pivot"
    spec.position = position
    switch (kind) {
        case AddedKind.CUBE:
            spec.primitive = PrimitiveType.CUBE
            spec.material = steelMaterial()
            break
        case AddedKind.CONE:
            spec.primitive = PrimitiveType.CONE
            spec.material = copperMaterial()
            break
        case AddedKind.CYLINDER:
            spec.primitive = PrimitiveType.CYLINDER
            spec.material = steelMaterial()
            break
        case AddedKind.SPHERE:
            spec.primitive = PrimitiveType.SPHERE
            spec.material = goldMaterial()
            break
        case AddedKind.FOX:
            spec.model = modelPath("Fox.glb")
            spec.scale = Scale.uniform(0.02f)
            break
        case AddedKind.HELMET:
            spec.model = modelPath("FlightHelmet.glb")
            spec.scale = Scale.uniform(4.0f)
            break
    }
    return spec
}

// The scene, authored as data: environment + camera + a three-point light rig
// + a transform hierarchy (a model-less "pivot" node with three cube children)
// + a rotation track that spins the whole hierarchy. `parseSceneSpec` turns it
// into a typed SceneSpec; SceneRuntime builds and renders it.
function dslSceneJson(): string {
    return `{
    "environment": { "clearColor": [0.25, 0.28, 0.35, 1.0], "ambientIntensity": 30000 },
    "camera": { "position": [0, 0.4, 5], "lookAt": [0, 0, 0], "up": [0, 1, 0], "fovY": 45, "near": 0.1, "far": 100 },
    "lights": [
        { "id": "key", "type": "directional", "intensity": 110000, "color": [1.0, 0.98, 0.94], "direction": [-0.4, -0.85, -0.35] },
        { "id": "fill", "type": "directional", "intensity": 20000, "color": [0.73, 0.82, 1.0], "direction": [0.6, -0.5, 0.55] },
        { "id": "accent", "type": "point", "intensity": 600000, "color": [1.0, 0.71, 0.39], "position": [1.8, 2.0, 1.4] }
    ],
    "nodes": [
        { "id": "pivot", "position": [0, 0, 0] },
        { "id": "cubeA", "parent": "pivot", "model": "${modelPath("AnimatedMorphCube.glb")}", "position": [-1.2, 0, 0] },
        { "id": "cubeB", "parent": "pivot", "model": "${modelPath("AnimatedMorphCube.glb")}", "position": [1.2, 0, 0] },
        { "id": "cubeC", "parent": "pivot", "model": "${modelPath("AnimatedMorphCube.glb")}", "position": [0, 1.2, 0] }
    ],
    "motion": {
        "duration": 8.0,
        "tracks": [
            { "target": "pivot", "property": "rotation", "times": [0, 4, 8], "values": [0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 1], "interpolation": "linear" }
        ]
    }
}`
}

/** Frame + render plumbing for one DSL-built scene (mirrors SceneViewState). */
class DslSceneState {
    readonly painter: MutableState<ImagePainter | undefined> = mutableState<ImagePainter | undefined>(undefined)
    private runtime: SceneRuntime | undefined
    private liveFrame: SceneFrame | undefined
    private retiredFrame: SceneFrame | undefined
    private frameIndex: long = 0
    private closed: boolean = false

    constructor(spec: SceneSpec, width: int, height: int) {
        this.runtime = SceneRuntime.build(spec, width, height)
    }

    /** The built scene, exposed so UI controls can mutate it live. */
    get scene(): SceneRuntime | undefined {
        return this.runtime
    }

    /** Advances the motion clock, renders one frame, and publishes its painter. */
    renderFrame(): void {
        if (this.closed) return
        const runtime = this.runtime
        if (runtime === undefined) return
        // Assume a 60 Hz clock; elapsed seconds drive the keyframed motion.
        runtime.applyMotion((this.frameIndex.toDouble() / 60.0).toFloat())
        this.frameIndex++
        const frame = runtime.render()
        if (frame === undefined) return
        if (this.retiredFrame !== undefined) this.retiredFrame!.close()
        this.retiredFrame = this.liveFrame
        this.liveFrame = frame
        this.painter.value = frame.painter
    }

    close(): void {
        if (this.closed) return
        this.closed = true
        // Clearing the painter writes memo state, which is illegal during the
        // dispose phase (rememberDisposable cleanup runs there) — hop to a
        // settled tree first, the same reason SceneViewState.close() defers.
        if (findCurrentStateManager() !== undefined) {
            scheduleCallback((): void => {
                this.release()
            })
        } else {
            this.release()
        }
    }

    private release(): void {
        this.painter.value = undefined
        this.retiredFrame?.close()
        this.liveFrame?.close()
        this.runtime?.dispose()
        this.runtime = undefined
    }
}

/** Renders a [DslSceneState] at 60 Hz, the same frame-clock shape as SceneView. */
@memo
function DslSceneView(state: DslSceneState): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
    }) {
        const animState = rememberAnimatedState<long>(() =>
            periodicAnimation<long>(16, (count: long): long => count), true)
        const scope = rememberControlledScope(() => {
            state.renderFrame()
        })
        once() {
            scope.enter()
            animState.value
            scope.leave()
        }

        const painter = state.painter.value
        if (painter !== undefined) {
            ImageCore(painter, {
                imageFit: ImageFit.Cover,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            } as ImageStyle)
        } else {
            Text("building scene…", { fontSize: 12, color: Color.Gray } as TextStyle)
        }
    }
}

/** Renders a scene from a [SceneSpec] at the given size with a 60 Hz clock and
 * keyframed motion. The reusable piece a preso slide uses to drop a
 * dynamically-constructed DSL scene into its content. The state is rebuilt
 * (old one disposed) whenever `spec`, `width` or `height` change. */
@memo
export function SceneDslSurface(spec: SceneSpec, width: int, height: int): void {
    const state = memoizeDisposable(
        (): DslSceneState => new DslSceneState(spec, width, height),
        (s?: DslSceneState): void => {
            s?.close()
        },
    )
    DslSceneView(state)
}

// Accent color swatches (module consts so identity comparison works).
const SWATCH_WARM = Color.rgb(255, 180, 100)
const SWATCH_SKY = Color.rgb(120, 180, 255)
const SWATCH_MAGENTA = Color.rgb(240, 120, 200)

/** The DSL tab: a scene authored as JSON, mutated live by buttons + sliders. */
@memo
export function SceneDslDemoContent(): void {
    const spec = remember((): SceneSpec => parseSceneSpec(dslSceneJson()))
    const state = rememberDisposable(
        (): DslSceneState => new DslSceneState(spec, 1280, 480),
        (s?: DslSceneState): void => {
            s?.close()
        },
    )

    const accentIntensity = rememberSliderState(600000.0)
    const accentColor = rememberMutableState<Color>(SWATCH_WARM)
    const pivotScale = rememberSliderState(1.0)
    const builder = remember((): SceneBuilder => new SceneBuilder())
    const commandVersion = rememberMutableState<int>(0)

    const addObject = (kind: AddedKind): void => {
        builder.addedCount++
        builder.pendingAdd = addedSpec(kind, `obj${3 + builder.addedCount}`, addedObjectPosition(builder.addedCount - 1))
        commandVersion.value++
    }

    const removeObject = (): void => {
        if (builder.addedCount > 0) {
            builder.pendingRemove = `obj${3 + builder.addedCount}`
            builder.addedCount--
            commandVersion.value++
        }
    }

    // Apply UI-driven mutations to the live scene whenever a control changes.
    memoize((): void => {
        state.scene?.setLightIntensity("accent", accentIntensity.value.toFloat())
    })
    memoize((): void => {
        state.scene?.setLightColor("accent", colorToRGBA(accentColor.value))
    })
    memoize((): void => {
        state.scene?.setNodeScale("pivot", Scale.uniform(pivotScale.value.toFloat()))
    })
    // One-shot construction commands. The onClick handler (a different thread)
    // only bumps `commandVersion`; this memoize re-runs on that reactive change
    // and drains the pending command on the engine's thread. It writes only the
    // plain `builder` fields — never reactive state.
    memoize((): void => {
        const version = commandVersion.value
        if (version <= builder.lastProcessed) return
        builder.lastProcessed = version
        const addSpec = builder.pendingAdd
        if (addSpec !== undefined) {
            builder.pendingAdd = undefined
            state.scene?.addNode(addSpec)
        }
        const removeId = builder.pendingRemove
        if (removeId !== undefined) {
            builder.pendingRemove = undefined
            state.scene?.removeNode(removeId)
        }
    })

    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            flowWeight: 1,
        }) {
            DslSceneView(state)
        }
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(0, 10, 0, 10),
            contentGap: 8,
            contentVerticalAlignment: VerticalAlignment.Center,
        }) {
            Text("accent", { fontSize: 11, color: Color.Gray } as TextStyle)
            Button({
                text: "Warm",
                backgroundColor: SWATCH_WARM,
                textStyle: { color: Color.Black } as TextStyle,
                onClick: (_e: PointerEvent) => {
                    accentColor.value = SWATCH_WARM
                },
            })
            Button({
                text: "Sky",
                backgroundColor: SWATCH_SKY,
                textStyle: { color: Color.Black } as TextStyle,
                onClick: (_e: PointerEvent) => {
                    accentColor.value = SWATCH_SKY
                },
            })
            Button({
                text: "Magenta",
                backgroundColor: SWATCH_MAGENTA,
                textStyle: { color: Color.Black } as TextStyle,
                onClick: (_e: PointerEvent) => {
                    accentColor.value = SWATCH_MAGENTA
                },
            })
            Slider(accentIntensity, { start: 0, end: 1000000, step: 1000, width: 120 })
            Text("scale", { fontSize: 11, color: Color.Gray } as TextStyle)
            Slider(pivotScale, { start: 0.5, end: 2.0, step: 0.05, width: 120 })
        }
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(0, 0, 0, 10),
            contentGap: 8,
            contentVerticalAlignment: VerticalAlignment.Center,
        }) {
            Text("add", { fontSize: 11, color: Color.Gray } as TextStyle)
            Button({ text: "cube", onClick: (_e: PointerEvent) => addObject(AddedKind.CUBE) })
            Button({ text: "cone", onClick: (_e: PointerEvent) => addObject(AddedKind.CONE) })
            Button({ text: "cylinder", onClick: (_e: PointerEvent) => addObject(AddedKind.CYLINDER) })
            Button({ text: "sphere", onClick: (_e: PointerEvent) => addObject(AddedKind.SPHERE) })
            Button({ text: "fox", onClick: (_e: PointerEvent) => addObject(AddedKind.FOX) })
            Button({ text: "helmet", onClick: (_e: PointerEvent) => addObject(AddedKind.HELMET) })
            Button({ text: "remove", onClick: (_e: PointerEvent) => removeObject() })
        }
        Text("live scene authored as JSON — add/remove any model (cube · fox · helmet), then tweak lights + scale", {
            fontSize: 11,
            color: Color.rgb(96, 100, 112),
            fontStyle: FontStyle.ITALIC,
        } as TextStyle)
    }
}
