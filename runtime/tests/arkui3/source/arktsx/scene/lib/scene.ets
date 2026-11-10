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

import { DirectBuffer } from "arktsx.io"
import {
    ColorAlphaType,
    ColorInfo,
    ColorSpace,
    ColorType,
    Data,
    Image as SkiaImage,
    ImageInfo,
} from "arktsx.graphics"
import { Color, ImagePainter, makeSkoalaImagePainter } from "arktsx.ui"
import { nullptr } from "@koalaui/interop"
import { SceneGraph } from "./generated"
import { LightType, Position, PrimitiveType, Rotation, Scale } from "./types"

// RGBA8888, 4 bytes per pixel.
const BYTES_PER_PIXEL: int = 4

// Render targets held in flight. The view retires two frames (the live one
// plus one swap late), so a third target guarantees the buffer a published
// frame still references is never overwritten by the next render().
const RENDER_TARGET_POOL: int = 3

/**
 * The pixel storage a Scene renders into: a native buffer the backend writes
 * directly plus the Skia description that views it. Frames borrow it (retain
 * on render, release on close), so resizing can retire a target while frames
 * still reference it — the memory is only freed once the last borrower is
 * gone. This matters because Skia uploads a raster image lazily, so a frame's
 * pixels may be read well after the frame was published.
 */
export class SceneRenderTarget {
    readonly buffer: DirectBuffer
    readonly imageInfo: ImageInfo
    readonly width: int
    readonly height: int
    private refs: int = 0
    private retired: boolean = false

    constructor(width: int, height: int) {
        this.width = width
        this.height = height
        this.buffer = new DirectBuffer(width * height * BYTES_PER_PIXEL)
        this.imageInfo = ImageInfo.create(
            ColorInfo.create(ColorType.RGBA_8888, ColorAlphaType.UNPREMUL, ColorSpace.makeSRGB()),
            width,
            height
        )
    }

    retain(): void {
        this.refs++
    }

    /** Called when a frame over this target is closed. */
    release(): void {
        this.refs--
        if (this.refs <= 0 && this.retired) this.disposeNow()
    }

    /** Marks the target replaced; frees now if no frame is using it. */
    retire(): void {
        this.retired = true
        if (this.refs <= 0) this.disposeNow()
    }

    private disposeNow(): void {
        this.buffer.close()
    }
}

/**
 * A rendered frame: the painter to draw plus the Skia image/data it wraps.
 * The data is a zero-copy view over one buffer from the render target pool;
 * the pool keeps enough buffers in flight that render() never rewrites the
 * pixels a live frame still references. close() releases the Skia objects
 * (which do not own the pixels) and returns the buffer to the pool.
 */
export class SceneFrame {
    painter: ImagePainter
    private image: SkiaImage
    private data: Data
    private target: SceneRenderTarget

    constructor(painter: ImagePainter, image: SkiaImage, data: Data, target: SceneRenderTarget) {
        this.painter = painter
        this.image = image
        this.data = data
        this.target = target
    }

    close(): void {
        this.image.close()
        this.data.close()
        this.target.release()
    }
}

/**
 * Low-level, backend-neutral scene surface. Owns a native SceneGraph (a
 * Filament engine + scene + offscreen render target today) and a pool of
 * reusable DirectBuffers for the read-back pixels, and wraps each rendered
 * frame as a framework-drawable ImagePainter with zero pixel copies.
 *
 * Create one Scene per SceneViewState; call dispose() when done (the native
 * engine is a heavy resource that must be released explicitly).
 */
export class Scene {
    private graph: SceneGraph
    private width: int
    private height: int
    private targets: SceneRenderTarget[] = []
    private next: int = 0

    private constructor(graph: SceneGraph, width: int, height: int) {
        this.graph = graph
        this.width = width
        this.height = height
        for (let i = 0; i < RENDER_TARGET_POOL; i++) {
            this.targets.push(new SceneRenderTarget(width, height))
        }
    }

    /**
     * Creates a scene with an offscreen render target of the given size.
     * Returns undefined when the native engine could not be created (no GL
     * context, unsupported backend, …).
     */
    static create(width: int, height: int): Scene | undefined {
        if (width <= 0 || height <= 0) return undefined
        try {
            const graph = SceneGraph.create(width, height)
            if (graph.ptr === nullptr) return undefined
            return new Scene(graph, width, height)
        } catch (e) {
            console.error(`[Scene] engine creation failed: ${e}`)
            return undefined
        }
    }

    get renderWidth(): int {
        return this.width
    }

    get renderHeight(): int {
        return this.height
    }

    // --- Nodes -------------------------------------------------------------

    createNode(): int {
        return this.graph.createNode()
    }

    destroyNode(node: int): void {
        this.graph.destroyNode(node)
    }

    setNodePosition(node: int, position: Position): void {
        this.graph.setNodePosition(node, position.x, position.y, position.z)
    }

    setNodeRotation(node: int, rotation: Rotation): void {
        this.graph.setNodeRotation(node, rotation.x, rotation.y, rotation.z, rotation.w)
    }

    setNodeScale(node: int, scale: Scale): void {
        this.graph.setNodeScale(node, scale.x, scale.y, scale.z)
    }

    /** Reparents `node` under `parent`; parent = 0 attaches to the scene root. */
    setNodeParent(node: int, parent: int): void {
        this.graph.setNodeParent(node, parent)
    }

    // --- Lights ------------------------------------------------------------

    addLight(node: int, type: LightType, intensity: float, color: Color): void {
        this.graph.addLight(
            node,
            type.valueOf(),
            intensity,
            color.red.toFloat() / 255.0f,
            color.green.toFloat() / 255.0f,
            color.blue.toFloat() / 255.0f
        )
    }

    /** Updates an existing light's intensity (luminous power for directionals, candela otherwise). */
    setLightIntensity(node: int, intensity: float): void {
        this.graph.setLightIntensity(node, intensity)
    }

    /** Updates an existing light's color (linear RGB in [0, 1]). */
    setLightColor(node: int, color: Color): void {
        this.graph.setLightColor(
            node,
            color.red.toFloat() / 255.0f,
            color.green.toFloat() / 255.0f,
            color.blue.toFloat() / 255.0f
        )
    }

    // --- Camera ------------------------------------------------------------

    setCameraProjection(fovY: float, near: float, far: float): void {
        this.graph.setCameraProjection(fovY, near, far)
    }

    setCameraLookAt(eye: Position, center: Position, up: Position): void {
        this.graph.setCameraLookAt(eye.x, eye.y, eye.z, center.x, center.y, center.z, up.x, up.y, up.z)
    }

    // --- Models ------------------------------------------------------------

    /** Loads a self-contained glTF (GLB) from a filesystem path onto a node. */
    loadModel(node: int, source: string): int {
        return this.graph.loadModel(node, source)
    }

    destroyModel(model: int): void {
        this.graph.destroyModel(model)
    }

    /** Creates a procedural primitive on a node (see [PrimitiveType]). */
    createPrimitive(node: int, type: PrimitiveType): void {
        this.graph.createPrimitive(node, type.valueOf())
    }

    /** Sets a primitive's PBR material (color sRGB, metallic/roughness linear). */
    setPrimitiveMaterial(node: int, color: Color, metallic: float, roughness: float): void {
        this.graph.setPrimitiveMaterial(
            node,
            color.red.toFloat() / 255.0f,
            color.green.toFloat() / 255.0f,
            color.blue.toFloat() / 255.0f,
            metallic,
            roughness
        )
    }

    // --- Environment / clear ----------------------------------------------

    setEnvironmentIntensity(intensity: float): void {
        this.graph.setEnvironmentIntensity(intensity)
    }

    setClearColor(r: float, g: float, b: float, a: float): void {
        this.graph.setClearColor(r, g, b, a)
    }

    // --- Rendering ---------------------------------------------------------

    /**
     * Renders one frame and returns a SceneFrame over the freshly written
     * pixels. The frame borrows the next buffer in the pool; draw it
     * synchronously and close() it (one swap late) once it is no longer
     * needed. Returns undefined when the render came back short.
     */
    render(): SceneFrame | undefined {
        const target = this.targets[this.next]
        this.next = (this.next + 1) % RENDER_TARGET_POOL
        const bytes = target.width * target.height * BYTES_PER_PIXEL
        const written = this.graph.render(target.buffer.address(), bytes)
        if (written < bytes) {
            return undefined
        }
        const data = Data.makeWithoutCopy(target.buffer.address(), bytes)
        const image = SkiaImage.makeRasterData(target.imageInfo, data, target.width * BYTES_PER_PIXEL)
        target.retain()
        return new SceneFrame(makeSkoalaImagePainter(image), image, data, target)
    }

    resize(width: int, height: int): void {
        if (width <= 0 || height <= 0) return
        if (width === this.width && height === this.height) return
        this.graph.resize(width, height)
        this.width = width
        this.height = height
        // Retire the whole pool rather than freeing: frames already published
        // still point at the old pixels (Skia uploads a raster image lazily),
        // so each target's storage is released when its last frame closes.
        for (let i = 0; i < RENDER_TARGET_POOL; i++) {
            this.targets[i].retire()
        }
        this.targets = []
        for (let i = 0; i < RENDER_TARGET_POOL; i++) {
            this.targets.push(new SceneRenderTarget(width, height))
        }
        this.next = 0
    }

    dispose(): void {
        this.graph.peer.close()
        for (let i = 0; i < RENDER_TARGET_POOL; i++) {
            this.targets[i].retire()
        }
    }
}
