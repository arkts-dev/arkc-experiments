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

/**
 * SceneView and the declarative node DSL.
 *
 * SceneView is the UI surface: it owns nothing itself — the app creates a
 * SceneViewState (which owns the native scene engine plus the orbit camera),
 * renders it with SceneView, and declares content inside it with @memo node
 * builders (ModelNode, LightNode, Node). The component follows VideoView's
 * shape: the painter is a MutableState on the state object, so a frame swap
 * re-runs exactly the image leaf. Frames are driven by an animated-state
 * clock (the shader-surface pattern): each tick advances the camera, renders
 * one frame into the state's shared buffer and publishes the painter — a
 * zero-copy swap, with the outgoing frame retired one swap late.
 *
 * Node builders reconcile the native scene graph through the memo system:
 * native entities are remembered (created on attach, destroyed on detach)
 * and transforms re-applied when their arguments change.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    contextLocal,
    contextLocalScope,
    contextLocalValue,
    findCurrentStateManager,
    scheduleCallback,
    memoize,
    once,
    periodicAnimation,
    rememberAnimatedState,
    remember,
    rememberControlledScope,
    rememberDisposable,
    MutableState,
    mutableState,
} from 'arkui.incremental.runtime'
import {
    Alignment,
    Color,
    Container,
    ImageCore,
    ImageFit,
    ImagePainter,
    ImageStyle,
    OnPointerDown,
    OnPointerDrag,
    OnPointerScroll,
    OnPointerUp,
    OnResize,
    SizePolicy,
    Style,
    Text,
    TextStyle,
    ComponentBoundsChangedEvent,
} from 'arktsx.ui'
import { PointerEvent } from 'arktsx.graphics'
import { OrbitCamera } from './camera'
import { Scene, SceneFrame } from './scene'
import { LightType, Position, Rotation, Scale, rotationFromDirection } from './types'

// Straight down — the reference emission direction of directional lights.
const DOWN_DIRECTION = new Position(0.0f, -1.0f, 0.0f)

// Tracks whether a LightNode already built its native light component.
class LightCreated {
    value: boolean = false
}

// Context-local name under which SceneView publishes its SceneViewState to
// the node builders declared in its content.
const SCENE_SCOPE = "arktsx.scene.state"

// Context-local name under which a Node publishes its native node id to the
// builders declared in its content, so children parent themselves under it.
const PARENT_SCOPE = "arktsx.scene.parent"

// Default offscreen render target until the first layout reports real bounds.
const DEFAULT_WIDTH: int = 1024
const DEFAULT_HEIGHT: int = 768

/**
 * Engine + render state for one 3D surface: the native-backed Scene (created
 * eagerly; undefined when the engine failed to start), the orbit camera, and
 * the painter the component renders from. Create with rememberDisposable in a
 * memo scope and render with [SceneView].
 */
export class SceneViewState {
    readonly painter: MutableState<ImagePainter | undefined> = mutableState<ImagePainter | undefined>(undefined)
    readonly camera: OrbitCamera = new OrbitCamera()

    /**
     * Optional per-frame hook, called at the end of every [renderFrame] on the
     * main thread (animation tick). Keep it cheap; use it for status readouts.
     */
    onFrame: (() => void) | undefined = undefined

    private scene: Scene | undefined
    private liveFrame: SceneFrame | undefined
    private retiredFrame: SceneFrame | undefined
    private closed: boolean = false
    private rendering: boolean = false

    constructor(width: int = DEFAULT_WIDTH, height: int = DEFAULT_HEIGHT) {
        const scene = Scene.create(width, height)
        if (scene !== undefined) {
            scene.setCameraProjection(this.camera.fovY, 0.05f, 1000.0f)
        }
        this.scene = scene
    }

    /** The native-backed scene, or undefined when the engine failed to start. */
    get graph(): Scene | undefined {
        return this.scene
    }

    /**
     * Renders one frame and publishes its painter. Called from the animation
     * clock each tick; also safe to call directly after mutating the camera.
     */
    renderFrame(): void {
        // Re-entrancy guard: onFrame() writes memo state, which must not
        // trigger a nested renderFrame from within this tick.
        if (this.closed || this.rendering) return
        this.rendering = true
        try {
            const scene = this.scene
            if (scene === undefined) return
            this.camera.stepAutoRotate()
            scene.setCameraLookAt(this.camera.eye(), this.camera.target, this.camera.up())
            const frame = scene.render()
            if (frame === undefined) return
            // Retire the previous frame one swap LATE: the renderer can still
            // be drawing the outgoing painter at this moment.
            if (this.retiredFrame !== undefined) this.retiredFrame!.close()
            this.retiredFrame = this.liveFrame
            this.liveFrame = frame
            this.painter.value = frame.painter
            this.onFrame?.()
        } finally {
            this.rendering = false
        }
    }

    /** Re-applies the camera projection after a [OrbitCamera.fovY] change. */
    setFov(fovY: float): void {
        this.camera.fovY = fovY
        this.scene?.setCameraProjection(fovY, 0.05f, 1000.0f)
    }

    /** Matches the offscreen render target to the surface's new size. */
    resize(width: int, height: int): void {
        if (this.closed) return
        this.scene?.resize(width, height)
    }

    close(): void {
        if (this.closed) return
        // Stop rendering immediately; release afterwards.
        this.closed = true
        // Clearing the painter writes memo state, which is illegal while the
        // call tree is being disposed (rememberDisposable cleanup runs in that
        // phase), so hop to a settled tree first — same reason VideoViewState
        // is closed through scheduleCallback.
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
        if (this.retiredFrame !== undefined) this.retiredFrame!.close()
        this.retiredFrame = undefined
        if (this.liveFrame !== undefined) this.liveFrame!.close()
        this.liveFrame = undefined
        this.scene?.dispose()
        this.scene = undefined
    }
}

/**
 * The 3D surface: renders the state's frames as a stretched image with the
 * given surface effects (corners, shadow, stroke), wires pointer gestures to
 * the orbit camera, and provides the scene scope for the node builders
 * declared in content — which also draws over the scene, so regular UI
 * controls layered there composite on top of the 3D view.
 *
 * Usage in a memo scope:
 *   const state = rememberDisposable(() => new SceneViewState(), (s) => s?.close())
 *   SceneView(state, { shadow: ... }) {
 *       LightNode(LightType.DIRECTIONAL, 110000.0)
 *       ModelNode("model.glb", new Position(0, 0, 0))
 *   }
 */
@memo
export function SceneView(
    state: SceneViewState,
    style?: Style,
    @memo content?: () => void,
): void {
    contextLocalScope(SCENE_SCOPE, state, () => {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
        }) {
            // Frame clock: render at ~60fps while mounted (the animation
            // drives the controlled scope's side effect, which publishes a
            // fresh painter and re-runs exactly this content).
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

            // Orbit gestures: drag orbits, wheel zooms. Consumed so parents
            // (scrollables, tabs) don't also react.
            OnPointerDown((event: PointerEvent) => {
                state.camera.onPointerDown(event.x.toFloat(), event.y.toFloat())
                event.consume()
            })
            OnPointerDrag((event: PointerEvent) => {
                state.camera.onPointerMove(event.x.toFloat(), event.y.toFloat())
                event.consume()
            })
            OnPointerUp((event: PointerEvent) => {
                state.camera.onPointerUp()
            })
            OnPointerScroll((event: PointerEvent) => {
                state.camera.onScroll(event.deltaY.toFloat())
                event.consume()
            })
            OnResize((event: ComponentBoundsChangedEvent) => {
                state.resize(event.width.toInt(), event.height.toInt())
            })

            const painter = state.painter.value
            if (painter !== undefined) {
                ImageCore(painter, {
                    imageFit: ImageFit.Cover,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    color: style?.color,
                    corners: style?.corners,
                    shadow: style?.shadow,
                    stroke: style?.stroke,
                } as ImageStyle)
            } else {
                const error = state.graph === undefined
                Text(
                    error ? "3D engine unavailable" : "scene…",
                    { fontSize: 12, color: error ? Color.rgb(255, 130, 130) : Color.Gray } as TextStyle,
                )
            }
            // Overlay: declared after the image, so it draws on top of the
            // rendered scene and composites with the rest of the UI tree.
            content?.()
        }
    })
}

/** Reads the enclosing SceneView's state; throws when called outside one. */
@memo
export function currentSceneState(): SceneViewState {
    // contextLocalValue is a memo intrinsic: it throws from the runtime when
    // no SceneView scope provides the state — node builders always run in one.
    return contextLocalValue<SceneViewState>(SCENE_SCOPE)
}

/** Re-applies a node's transform whenever any of its components change. */
@memo
function ApplyNodeTransform(
    scene: Scene,
    node: int,
    position: Position,
    rotation: Rotation,
    scale: Scale,
): void {
    memoize((): void => {
        scene.setNodePosition(node, position)
        scene.setNodeRotation(node, rotation)
        scene.setNodeScale(node, scale)
    })
}

/**
 * A plain transform node: groups child nodes under one position/rotation/
 * scale. Children inherit the transform (the native graph parents them).
 */
@memo
export function Node(
    position: Position = Position.zero(),
    rotation: Rotation = Rotation.identity(),
    scale: Scale = Scale.uniform(1.0f),
    @memo content?: () => void,
): void {
    const state = currentSceneState()
    const scene = state.graph
    if (scene === undefined) {
        content?.()
        return
    }
    const graph: Scene = scene
    const parent = contextLocal<int>(PARENT_SCOPE)?.value
    const node = rememberDisposable(
        (): int => graph.createNode(),
        (n?: int): void => {
            if (n !== undefined) graph.destroyNode(n)
        }
    )
    ApplyNodeTransform(graph, node, position, rotation, scale)
    if (parent !== undefined) {
        memoize((): void => {
            // @SuppressWarnings("redundant-non-null-assertion")
            graph.setNodeParent(node, parent!)
        })
    }
    // Children declared in `content` parent themselves under this node.
    contextLocalScope(PARENT_SCOPE, node, () => {
        content?.()
    })
}

/**
 * A glTF (.glb) model instance: loads `source` from the filesystem onto a
 * fresh node and applies the transform. The asset loads once per instance
 * (recreating for a different source means a new ModelNode call site); the
 * node and model are destroyed with the memo instance on unmount.
 */
@memo
export function ModelNode(
    source: string,
    position: Position = Position.zero(),
    rotation: Rotation = Rotation.identity(),
    scale: Scale = Scale.uniform(1.0f),
): void {
    const state = currentSceneState()
    const scene = state.graph
    if (scene === undefined) return
    const graph: Scene = scene
    const parent = contextLocal<int>(PARENT_SCOPE)?.value
    const node = rememberDisposable(
        (): int => graph.createNode(),
        (n?: int): void => {
            if (n !== undefined) graph.destroyNode(n)
        }
    )
    rememberDisposable(
        (): int => graph.loadModel(node, source),
        (m?: int): void => {
            if (m !== undefined && m >= 0) graph.destroyModel(m)
        }
    )
    ApplyNodeTransform(graph, node, position, rotation, scale)
    if (parent !== undefined) {
        memoize((): void => {
            // @SuppressWarnings("redundant-non-null-assertion")
            graph.setNodeParent(node, parent!)
        })
    }
}

/**
 * A light: directional (sun, intensity in lux) or point/spot (intensity in
 * candela), colored, positioned via the node. The light component lives on
 * the node entity and is destroyed with it; re-declaring with new arguments
 * rebuilds the light in place.
 */
@memo
export function LightNode(
    type: LightType = LightType.DIRECTIONAL,
    intensity: float = 100000.0f,
    color: Color = Color.White,
    position: Position = Position.zero(),
    // Where a directional light shines (pointing away from the light). The
    // default is straight down — the backend's reference direction.
    direction: Position = DOWN_DIRECTION,
): void {
    const state = currentSceneState()
    const scene = state.graph
    if (scene === undefined) return
    const graph: Scene = scene
    const parent = contextLocal<int>(PARENT_SCOPE)?.value
    const node = rememberDisposable(
        (): int => graph.createNode(),
        (n?: int): void => {
            if (n !== undefined) graph.destroyNode(n)
        }
    )
    const created = remember((): LightCreated => new LightCreated())
    memoize((): void => {
        if (created.value) {
            // The native light already exists — Builder::build() does not
            // replace it, so updates go through the setters.
            graph.setLightIntensity(node, intensity)
            graph.setLightColor(node, color)
        } else {
            graph.addLight(node, type, intensity, color)
            created.value = true
        }
        graph.setNodePosition(node, position)
        // Directional lights shine along their node's rotated reference
        // direction; point/spot lights ignore it.
        if (type === LightType.DIRECTIONAL) {
            graph.setNodeRotation(node, rotationFromDirection(direction))
        }
    })
    if (parent !== undefined) {
        memoize((): void => {
            // @SuppressWarnings("redundant-non-null-assertion")
            graph.setNodeParent(node, parent!)
        })
    }
}
