/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
import {
    pointer, nullptr, wrapCallback, KSerializerBuffer, DeserializerBase, Finalizable
} from '@koalaui/interop'

import { CanvasBase, Data, Graphics, PictureRecorder, Rect, Paint, Drawable, Picture, IRect } from './generated'
import { DirectContext } from './generated/DirectContext'
import { GraphicsNativeModule } from './generated/framework'
import { FrameData, FrameDataPool } from './FrameData'
import { Canvas } from "./Canvas"
import { Mat33 } from "./Matrix"
import { Cursor } from './cursor'
import { Base64 } from 'arktsx.io'
import { dataToDirectBufferNoTransfer } from './DataUtils'

interface FrameDataResolver {
    resolve: (frame: FrameData | undefined) => void
    reject: (error: Error) => void
}

type FrameDataCallback = (data: FrameData | undefined) => void

// TODO: remove the function when PictureRecorder.idl will be refactored
export function wrapCanvasBase(source: CanvasBase): Canvas {
    return new Canvas(source.release(), source.managed)
}

export interface Clipboard {
    getText(): Promise<string>
    setText(value: string): void
    setImageData(data: Data): void
}

export class LocalClipboard implements Clipboard {
    private static localText = ""

    getText(): Promise<string> {
        return Promise.resolve(LocalClipboard.localText)
    }

    setText(value: string): void {
        LocalClipboard.localText = value
    }

    setImageData(data: Data): void {
        const buffer = dataToDirectBufferNoTransfer(data)
        const base64 = Base64.encodeBuffer(buffer)
        buffer.close()
        LocalClipboard.localText = "data:image/png;base64," + base64
    }
}

export class SystemClipboard implements Clipboard {
    private redrawer: CoreRedrawer

    constructor(redrawer: CoreRedrawer) {
        this.redrawer = redrawer
    }

    getText(): Promise<string> {
        const data = this.redrawer.getDataPointer()
        if (data === nullptr) {
            return Promise.resolve("")
        }
        return Promise.resolve(Graphics.getClipboardText(data))
    }

    setText(value: string): void {
        const data = this.redrawer.getDataPointer()
        if (data === nullptr) {
            return
        }
        Graphics.setClipboardText(data, value)
    }

    setImageData(data: Data): void {
        const ptr = this.redrawer.getDataPointer()
        if (ptr === nullptr) {
            return
        }
        const bytes = data.writableData()
        Graphics.setClipboardData(ptr, bytes, data.size, "image/png")
    }
}

export const FrameFlag_NoResize: int = 1 << 0;
export const FrameFlag_NoDecorations: int = 1 << 1;
export const FrameFlag_AlwaysOnTop: int = 1 << 2;
export const FrameFlag_NoVisible: int = 1 << 3;
export const FrameFlag_NoFocused: int = 1 << 4;
export const FrameFlag_Transparent: int = 1 << 5;
export const FrameFlag_Headless: int = 1 << 6;

export interface Redrawer {
    dispose(): void
    needRedraw(): void
    resize(width: int, height: int, scale: float): void
    checkEvents(timeoutUs: int): boolean
    nextFrame(ms: long): Promise<boolean>
    nextFrameData(ms: number): Promise<FrameData | undefined>
    /** True while a frame-capture request is waiting for the next drawn frame. */
    hasPendingCapture(): boolean
    nextFrameDataThen(then: (data: FrameData | undefined) => void): void
    draw(): Promise<void>
    drawSync(): void
    exitApp(code: int): void
    closeFrame(): void
    width: int
    height: int
    scale: float
    needDraw: boolean
    /** True for headless/MCP captures, which rasterize the recorded picture directly. */
    readonly headless: boolean
    clipboard: Clipboard
    softKeyboard(show: boolean): void
    commitInput(): void
    setCursor(cursor: Cursor): void
    setWindowIcon(pixels: pointer, width: int, height: int): void
    setAppId(appId: string): void
    requestResize(width: int, height: int): void
    requestMove(x: int, y: int): void
    /**
     * Request a window mode change. Mode values follow the native FrameMode
     * bits, which intentionally match the framework's WindowMode enum:
     * 0 floating, 64 maximized, 128 minimized, 256 fullscreen.
     *
     * `monitor` picks the screen a fullscreen request targets — a 0-based
     * monitor index (the primary monitor is always 0), or a negative value for
     * "the monitor the window is already on". It is ignored by the other modes.
     */
    requestMode(mode: int, monitor: int): void
    requestFocus(): void
    requestInteractiveMove(): void
    directContext(): DirectContext | undefined
    peerPointer(): pointer
    framePointer(): pointer
    requestOrientationLock(locked: boolean): void
}

export interface Drawer {
    onDraw(canvas: Canvas): boolean

    /**
     * Damage for the frame just recorded by {@link onDraw}: whether the whole
     * frame must be redrawn, and the physical (already scale-multiplied) rects
     * to redraw. Return `undefined` to fall back to a full-frame redraw.
     */
    frameDamage(): DamageInfo | undefined

    onResize(width: int, height: int): void
    onText(text: string): void
    onKey(key: int, modifiers: int, isPressed: int): void
    onClick(count: int, xValues: int[], yValues: int[], tap: int, target: int, button: int, modifiers: int): void
    onScroll(x: int, y: int, deltaX: int, deltaY: int): void
    onMove(count: int, xValues: int[], yValues: int[]): void
    onFrameMove(x: int, y: int): void
    onFrameEvent(event: int): void
    onDrop(paths: string[], x: int, y: int): void
}

/**
 * Result of a frame's damage analysis, consumed by {@link CoreRedrawer} to drive
 * the retained-surface partial redraw in the native redrawer.
 */
export class DamageInfo {
    /** True when the entire frame changed (first frame, geometry/layer changes). */
    fullRedraw: boolean
    /** Physical (scale-multiplied) integer rects to redraw when `fullRedraw` is false. */
    rects: Array<IRect>
    constructor(fullRedraw: boolean, rects: Array<IRect>) {
        this.fullRedraw = fullRedraw
        this.rects = rects
    }
}

export class CoreRedrawer implements Redrawer {
    private peer: pointer = nullptr
    private window: pointer = nullptr
    private data: pointer = nullptr
    width: int = 0
    height: int = 0
    scale: float = 1.0f
    private recorder: PictureRecorder
    private done: boolean = false
    private closed: boolean = false
    private drawer: Drawer | undefined = undefined
    needDraw: boolean = false
    private frameDataResolvers: Array<FrameDataResolver> = []
    private frameDataCallbacks: Array<FrameDataCallback> = []
    private framePool: FrameDataPool = new FrameDataPool()
    private lastFrame: FrameData | undefined = undefined
    /**
     * True when this frame's picture was handed to a FrameData capture, which
     * rasterizes from the live picture later and holds its own reference until
     * it is released. Only then must the redrawer leave the wrapper alone.
     */
    private pictureHeldByCapture: boolean = false
    readonly headless: boolean
    clipboard: Clipboard

    static {
        Graphics.setPlatformAPI()
    }

    constructor(headless: boolean = false) {
        this.headless = headless
        const onInit = wrapCallback((args: KSerializerBuffer, length: int): int => {
            this.onInit()
            return 0
        }, false)
        this.setPeer(Graphics.createRedrawerPeer(headless))
        const onClick = wrapCallback((args: KSerializerBuffer, length: int): int => {
            const deserializer = new DeserializerBase(args, length);
            const count = deserializer.readInt32();
            const xValues: int[] = [];
            const yValues: int[] = [];
            for (let i = 0; i < count; i++) {
                xValues.push(deserializer.readInt32());
            }
            for (let i = 0; i < count; i++) {
                yValues.push(deserializer.readInt32());
            }
            const tap = deserializer.readInt32();
            const target = deserializer.readInt32();
            const button = deserializer.readInt32();
            const modifiers = deserializer.readInt32();
            this.onClick(count, xValues, yValues, tap, target, button, modifiers);
            return 0
        }, false)
        const onScroll = wrapCallback((args: KSerializerBuffer, length: int): int => {
            const deserializer = new DeserializerBase(args, length);
            this.onScroll(deserializer.readInt32(), deserializer.readInt32(), deserializer.readInt32(), deserializer.readInt32())
            return 0
        }, false)
        const onResize = wrapCallback((args: KSerializerBuffer, length: int): int => {
            const deserializer = new DeserializerBase(args, length);
            this.onResize(deserializer.readInt32(), deserializer.readInt32(), deserializer.readFloat32())
            return 0
        }, false)
        const onFrameEvent = wrapCallback((args: KSerializerBuffer, length: int): int => {
            const deserializer = new DeserializerBase(args, length);
            this.onFrameEvent(deserializer.readInt32())
            return 0
        }, false)
        const onKey = wrapCallback((args: KSerializerBuffer, length: int): int => {
            const deserializer = new DeserializerBase(args, length);
            this.onKey(deserializer.readInt32(), deserializer.readInt32(), deserializer.readInt32())
            return 0
        }, false)
        const onTextInput = wrapCallback((args: KSerializerBuffer, length: int): int => {
            const deserializer = new DeserializerBase(args, length);
            this.onTextInput(deserializer.readString())
            return 0
        }, false)
        const onMove = wrapCallback((args: KSerializerBuffer, length: int): int => {
            const deserializer = new DeserializerBase(args, length);
            const count = deserializer.readInt32();
            const xValues: int[] = [];
            const yValues: int[] = [];
            for (let i = 0; i < count; i++) {
                xValues.push(deserializer.readInt32());
            }
            for (let i = 0; i < count; i++) {
                yValues.push(deserializer.readInt32());
            }
            this.onMove(count, xValues, yValues);
            return 0
        }, false)
        const onFrameMove = wrapCallback((args: KSerializerBuffer, length: int): int => {
            const deserializer = new DeserializerBase(args, length);
            this.onFrameMove(deserializer.readInt32(), deserializer.readInt32())
            return 0
        }, false)
        const onDrop = wrapCallback((args: KSerializerBuffer, length: int): int => {
            const deserializer = new DeserializerBase(args, length);
            const count = deserializer.readInt32();
            const paths: string[] = [];
            for (let i = 0; i < count; i++) {
                paths.push(deserializer.readString())
            }
            const x = deserializer.readInt32();
            const y = deserializer.readInt32();
            this.onDrop(paths, x, y)
            return 0
        }, false)

        const callbacks: ValueArray<int> = [onInit, onClick, onScroll, onResize, onFrameEvent, onKey, onTextInput, onMove, onFrameMove, onDrop];
        Graphics.setCallbacks(this.peer, callbacks)
        this.recorder = PictureRecorder.make()
        this.clipboard = new SystemClipboard(this)
    }

    setDrawer(drawer: Drawer): void {
        this.drawer = drawer
    }

    setPeer(peer: pointer): void {
        this.peer = peer
    }

    makeWindow(title: string, width: int, height: int, flags: int = 0, placement: int = 0, x: int = 0, y: int = 0): void {
        const newWindow = Graphics.getFrame(this.peer, title, width, height, flags, placement, x, y);
        if (newWindow === nullptr) {
            throw new Error("Failed to create window")
        } else {
            console.log("[Graphics] Created window ptr", newWindow)
        }
        this.window = newWindow
        this.scale = Graphics.getContentScale(this.peer, this.window);
        // Identity native replay scale: the root recording already stores
        // device-resolution geometry (prepareDraw applies the real canvas
        // scale), so the native drawPicture replay must not scale again.
        const newRedrawerData = Graphics.initRedrawer(1.0f, this.peer, this.window);
        if (newRedrawerData === nullptr) {
            throw new Error("Failed to initialize redrawer")
        } else {
            console.log("[Graphics] Created redrawer data ptr", newRedrawerData)
        }
        this.data = newRedrawerData
        this.width = width
        this.height = height
        this.drawer?.onResize(this.width, this.height)
    }

    dispose(): void {
        if (this.closed) {
            console.warn("[Graphics] Already closed, skipping dispose")
            return
        }
        if (this.data !== nullptr) {
            console.log("[Graphics] Dispose data", this.data)
            Graphics.abandonRedrawer(this.data)
            this.data = nullptr
        }
        const last = this.lastFrame
        if (last !== undefined) {
            this.framePool.release(last)
            this.lastFrame = undefined
        }
        this.framePool.dispose()
    }
    needRedraw(): void {
        this.needDraw = true
    }
    getDataPointer(): pointer {
        return this.data
    }
    resize(width: int, height: int, scale: float): void {
        console.log(`[CoreRedrawer] resize(${width}, ${height}, scale=${scale}) current=${this.width}x${this.height} scale=${this.scale}`)
        if (this.closed) {
            console.warn("[Graphics] Cannot resize closed redrawer")
            return
        }
        if (this.width == width && this.height == height && this.scale == scale) {
            console.log(`[CoreRedrawer] resize skipped, same size and scale`)
            return
        }
        this.dispose()
        this.scale = scale;
        // Identity native replay scale — see makeWindow() for the rationale.
        this.data = Graphics.initRedrawer(1.0f, this.peer, this.window);
        this.width = width;
        this.height = height;
    }
    checkEvents(timeoutUs: int): boolean {
        if (this.closed || this.data === nullptr) {
            console.warn("[Graphics] checkEvents called on closed/disposed redrawer")
            return false
        }
        return Graphics.checkEvents(this.peer, timeoutUs);
    }
    nextFrame(ms: long): Promise<boolean> {
        throw new Error('Method not implemented.')
    }
    nextFrameData(ms: number): Promise<FrameData | undefined> {
        if (this.closed) {
            return Promise.resolve(undefined)
        }
        return new Promise<FrameData | undefined>((resolve, reject) => {
            this.frameDataResolvers.push({resolve, reject})
            this.needRedraw()
        })
    }

    hasPendingCapture(): boolean {
        return this.frameDataResolvers.length > 0 || this.frameDataCallbacks.length > 0
    }

    /** Resolve every pending capture with the same FrameData (or undefined). */
    private resolveCaptures(frameData: FrameData | undefined): void {
        if (frameData !== undefined) {
            this.lastFrame = frameData
        }
        for (let i = 0; i < this.frameDataResolvers.length; i++) {
            this.frameDataResolvers[i].resolve(frameData)
        }
        this.frameDataResolvers = []
        for (let i = 0; i < this.frameDataCallbacks.length; i++) {
            this.frameDataCallbacks[i](frameData)
        }
        this.frameDataCallbacks = []
    }

    nextFrameDataThen(then: (data: FrameData | undefined) => void): void {
        if (this.closed) {
            then(undefined)
            return
        }
        this.frameDataCallbacks.push(then)
        this.needRedraw()
    }

    exitApp(code: int): void {
        Graphics.exit(code);
    }
    softKeyboard(show: boolean): void {
        Graphics.softKeyboard(this.peer, show);
    }
    commitInput(): void {
        Graphics.commitInput(this.peer);
    }
    closeFrame(): void {
        if (this.closed) {
            console.warn("[Graphics] Frame already closed, skipping")
            return
        }
        if (this.peer == nullptr || this.window == nullptr) {
            console.error("[Graphics] Invalid pointers in closeFrame")
            return
        }
        // Mark closed BEFORE native closeFrame so any re-entrant drawSync
        // (triggered by native window teardown) sees closed and skips drawing.
        // Mark closed BEFORE native closeFrame so any re-entrant drawSync
        // (triggered by native window teardown) sees closed and skips drawing.
        this.closed = true
        Graphics.closeFrame(this.peer, this.window);
        // Resolve all pending frame data requests with undefined (EOF)
        for (let i = 0; i < this.frameDataResolvers.length; i++) {
            this.frameDataResolvers[i].resolve(undefined)
        }
        this.frameDataResolvers = []
        this.peer = nullptr
        this.window = nullptr
        if (this.data !== nullptr) {
            console.warn("[Graphics] Data not null after closeFrame, disposing")
            Graphics.abandonRedrawer(this.data)
            this.data = nullptr
        }
    }

    // Callbacks from native
    onInit(): void {
        console.log(`onInit() called!`)
    }
    onClick(count: int, xValues: int[], yValues: int[], tap: int, target: int, button: int, modifiers: int): void {
        if (this.closed) return
        this.drawer?.onClick(count, xValues, yValues, tap, target, button, modifiers)
    }
    onScroll(x: int, y: int, deltaX: int, deltaY: int): void {
        if (this.closed) return
        this.drawer?.onScroll(x, y, deltaX, -deltaY)
    }
    onMove(count: int, xValues: int[], yValues: int[]): void {
        if (this.closed) return
        this.drawer?.onMove(count, xValues, yValues)
    }
    onFrameMove(x: int, y: int): void {
        if (this.closed) return
        this.drawer?.onFrameMove(x, y)
    }
    onResize(width: int, height: int, scale: float): void {
        if (this.closed) return
        console.log(`[CoreRedrawer] onResize callback from native: ${width}x${height}, scale=${scale}, current scale=${this.scale}`)
        this.resize(width, height, scale)
        this.drawer?.onResize(width, height)
    }
    onFrameEvent(type: int): void {
        if (this.closed) return
        console.log(`onFrameEvent(${type}) called!`)
        this.drawer?.onFrameEvent(type)
    }
    onKey(key: int, modifiers: int, isPressed: int): void {
        if (this.closed) return
        this.drawer?.onKey(key, modifiers, isPressed)
    }
    onTextInput(text: string): void {
        if (this.closed) return
        this.drawer?.onText(text)
    }
    onDrop(paths: string[], x: int, y: int): void {
        if (this.closed) return
        this.drawer?.onDrop(paths, x, y)
    }
    // End of callbacks from native.

    directContext(): DirectContext | undefined {
        if (this.data === nullptr) return undefined
        const ptr = GraphicsNativeModule._Graphics_GetDirectContext(this.data)
        if (ptr === 0 as pointer) return undefined
        return new DirectContext(ptr, false)
    }

    peerPointer(): pointer {
        if (this.data === nullptr) return 0 as pointer
        return GraphicsNativeModule._Graphics_GetRedrawerPeer(this.data)
    }

    framePointer(): pointer {
        if (this.data === nullptr) return 0 as pointer
        return GraphicsNativeModule._Graphics_GetRedrawerFrame(this.data)
    }

     start(): void {
        while (this.checkEvents(10000) && !this.done) {
            if (this.needDraw) {
                this.needDraw = false
                this.draw()
            }
        }
    }


    private prepareDraw(): Picture|undefined {
        if (this.closed || this.data === nullptr) {
            console.warn("[Graphics] draw called on closed/disposed redrawer, skipping")
            for (let i = 0; i < this.frameDataResolvers.length; i++) {
                this.frameDataResolvers[i].resolve(undefined)
            }
            this.frameDataResolvers = []
            for (let i = 0; i < this.frameDataCallbacks.length; i++) {
                this.frameDataCallbacks[i](undefined)
            }
            this.frameDataCallbacks = []
            return undefined
        }
        const canvas = wrapCanvasBase(this.recorder.beginRecording(0, 0, this.width.toFloat(), this.height.toFloat()))
        // Real CTM scale (Canvas.scale also updates the xscale/yscale
        // properties): the root picture stores device-resolution geometry and
        // the native replay uses an identity scale matrix (see initRedrawer
        // calls below). Keeping the density out of the replay CTM is what
        // keeps runtime-shader image filters sharp — SkRuntimeImageFilter is
        // translate-only (skbug.com/40044507) and degrades filtered layers
        // rasterized under a scaled CTM, which read as a "soapy" blur.
        // See docs/second-brain/20_UI_Framework/Rendering_Engine.md#Density Handling
        canvas.scale(this.scale, this.scale)
        const drawn = this.drawer?.onDraw(canvas)
        this.needDraw = false
        // finishRecordingAsPictureWithCull must always be called to pair with beginRecording above,
        // even when nothing was drawn — otherwise the recorder stays in an invalid state.
        const picture = this.recorder.finishRecordingAsPictureWithCull(0, 0, this.width.toFloat(), this.height.toFloat())
        // Always resolve pending callbacks — even when nothing was drawn.
        // Headless streaming needs this so it doesn't hang waiting for a frame.
        // The callback gets a FrameData (acquired from the pool) even when the
        // picture is empty; the GUI path is the one that acts on the `drawn`
        // return value below (skip drawPictureAsync if nothing drawn).
        if (this.frameDataResolvers.length > 0 || this.frameDataCallbacks.length > 0) {
            // Recycle the previous capture's frame back to the pool
            const prev = this.lastFrame
            if (prev !== undefined) {
                this.framePool.release(prev)
            }
            this.pictureHeldByCapture = drawn === true
            if (drawn === true) {
                // Acquire ONE FrameData and share it with all pending callbacks.
                // Callbacks MUST NOT dispose the FrameData — the redrawer owns it
                // and returns it to the pool on the next prepareDraw.
                this.resolveCaptures(this.framePool.acquire(picture, this.width, this.height, this.scale.toFloat()))
            } else if (this.data !== nullptr) {
                // Idle window: this pass recorded an empty picture (damage
                // gate); the visible frame lives in the native retained
                // surface. Read it back as a job on the drawing worker — the
                // same lock/context discipline as draws — and resolve the
                // captures when the encoded bytes land.
                //
                // One readback at a time: an idle window re-enters this method
                // every frame, so an un-gated queue would allocate a
                // picture-sized readback per frame for as long as the request is
                // outstanding (the caller may take seconds), and none of those
                // buffers is reclaimed.
                // @SuppressWarnings("unchecked-cast")
                (Graphics.captureRetainedAsync(this.data) as Promise<void>).then((): void => {
                    if (this.closed || this.data === nullptr) {
                        this.resolveCaptures(undefined)
                        return
                    }
                    const jpeg = Graphics.takeCapturedData(this.data, true)
                    const png = Graphics.takeCapturedData(this.data, false)
                    if (jpeg.size <= 0 && png.size <= 0) {
                        this.resolveCaptures(undefined)
                        return
                    }
                    this.resolveCaptures(this.framePool.acquireFromEncoded(png, jpeg, this.width, this.height, this.scale.toFloat()))
                })
            } else {
                this.resolveCaptures(undefined)
            }
        } else {
            this.pictureHeldByCapture = false
        }
        if (drawn === true) {
            return picture
        }
        // Nothing drawn: this recorded (empty) picture is dropped here rather than
        // presented, so give its ops back now — the caller never sees it.
        this.releasePicture(picture)
        return undefined
    }

    /**
     * Release this frame's ownership of a recorded picture, once the native side
     * no longer needs the caller's reference.
     *
     * The picture wrapper is UNMANAGED: `finishRecordingAsPictureWithCull` hands
     * over the only reference through `graphics_register_ptr` and the wrapper
     * registers no finalizer, so whoever receives it must release it exactly
     * once. A capture's FrameData consumes that reference in its own release(),
     * and the draw interop takes an extra one for its job (released after
     * replay) — but the plain GUI path had nothing releasing it, so every drawn
     * frame's picture (op buffer, blobs: Skia-side memory) was retained for the
     * life of the process: a steady ~6 KB/frame on an animating window, and the
     * reason GC pressure never made a difference.
     */
    private releasePicture(picture: Picture): void {
        Graphics.unrefPicture(picture)
    }

    draw(): Promise<void> {
        const picture = this.prepareDraw()
        // prepareDraw runs frame callbacks, which may call exitApp -> closeFrame,
        // nullifying this.data mid-iteration. Re-check before handing it to native.
        if (picture !== undefined && this.data !== nullptr && !this.closed) {
            const damage = this.drawer?.frameDamage()
            if (damage !== undefined) {
                // @SuppressWarnings("unchecked-cast")
                const pending = Graphics.drawPictureWithDamageAsync(picture, this.data, damage.fullRedraw, damage.rects) as Promise<void>
                // The interop refs the picture for its job synchronously, so the
                // caller's reference can go as soon as the call returns.
                if (!this.pictureHeldByCapture) this.releasePicture(picture)
                return pending
            }
            // @SuppressWarnings("unchecked-cast")
            const pending = Graphics.drawPictureAsync(picture, this.data) as Promise<void>
            if (!this.pictureHeldByCapture) this.releasePicture(picture)
            return pending
        }
        // Recorded but not presented (closed window / data pulled under us): the
        // picture still owns its recorded ops, so give them back.
        if (picture !== undefined && !this.pictureHeldByCapture) this.releasePicture(picture)
        return Promise.resolve()
    }

    drawSync(): void {
        const picture = this.prepareDraw()
        // See draw(): closeFrame (from an exitApp inside a frame callback) can null
        // this.data after prepareDraw returned a picture. Guard to avoid a null-deref
        // (SIGSEGV) in drawPictureSync.
        if (picture !== undefined && this.data !== nullptr && !this.closed) {
            const damage = this.drawer?.frameDamage()
            if (damage !== undefined) {
                Graphics.drawPictureWithDamageSync(picture, this.data, damage.fullRedraw, damage.rects)
            } else {
                Graphics.drawPictureSync(picture, this.data)
            }
        }
        if (picture !== undefined && !this.pictureHeldByCapture) this.releasePicture(picture)
    }

    setCursor(cursor: Cursor): void {
        Graphics.setCursor(this.peer, this.window, cursor)
    }

    setWindowIcon(pixels: pointer, width: int, height: int): void {
        if (this.peer === nullptr || this.window === nullptr) return
        GraphicsNativeModule._Graphics_SetWindowIcon(this.peer, this.window, pixels, width, height)
    }

    setAppId(appId: string): void {
        if (this.peer === nullptr) return
        GraphicsNativeModule._Graphics_SetAppId(this.peer, appId)
    }

    requestResize(width: int, height: int): void {
        GraphicsNativeModule._Graphics_SendRequest(this.peer, this.window, 4, width, height)
        if (this.headless) {
            // Headless native layer doesn't fire the onResize callback
            // (vmContext is never set), but _Graphics_SendRequest above
            // DID update the native window dimensions. Now update the
            // ArkTS side directly — resize() tears down and rebuilds
            // the Skia context at the new native size.
            this.onResize(width, height, this.scale)
        }
    }

    requestMove(x: int, y: int): void {
        GraphicsNativeModule._Graphics_SendRequest(this.peer, this.window, 2, x, y)
    }

    requestMode(mode: int, monitor: int): void {
        GraphicsNativeModule._Graphics_SendRequest(this.peer, this.window, 5, mode, monitor)
        if (this.headless) {
            // Headless native backend ignores window requests; keep the
            // observable mode truthful instead. FrameEventType values share
            // the mode bit layout, so the mode doubles as the event kind.
            this.onFrameEvent(mode)
        }
    }

    requestFocus(): void {
        GraphicsNativeModule._Graphics_SendRequest(this.peer, this.window, 1, 0, 0)
    }

    requestInteractiveMove(): void {
        GraphicsNativeModule._Graphics_SendRequest(this.peer, this.window, 7, 0, 0)
    }

    requestOrientationLock(locked: boolean): void {
        GraphicsNativeModule._Graphics_SendRequest(this.peer, this.window, 8, locked ? 1 : 0, 0)
    }
}

export enum RecorderType {
    InnerRaster,
    SeparateRaster,
    Vector
}

export class Recorder {
    private static _vector?: Recorder

    static get defaultRecorder(): Recorder {
        return Recorder.vector
    }

    static get vector(): Recorder {
        if (Recorder._vector == undefined) {
            Recorder._vector = new Recorder(RecorderType.Vector)
        }
        return Recorder._vector!
    }

    private static _separateRaster?: Recorder

    static get separateRaster(): Recorder {
        if (Recorder._separateRaster == undefined) {
            Recorder._separateRaster = new Recorder(RecorderType.SeparateRaster)
        }
        return Recorder._separateRaster!
    }

    private static _innerRaster?: Recorder

    static get innerRaster(): Recorder {
        if (Recorder._innerRaster == undefined) {
            Recorder._innerRaster = new Recorder(RecorderType.InnerRaster)
        }
        return Recorder._innerRaster!
    }

    private pictureRecorder: PictureRecorder | undefined = undefined

    private densityValue: float = 1.0f

    /** Density captured from the parent canvas; pictures store device-resolution geometry. */
    get density(): float { return this.densityValue }

    public begin(bounds: Rect, canvas?: Canvas): Canvas {
        // A fresh PictureRecorder PER RECORDING. The previous implementation
        // reused one recorder for every recording a Recorder instance served:
        // beginRecording() returns the recorder's INTERNAL canvas, so every
        // recording re-registered the SAME canvas address in the interop
        // registry (colliding thunk entries — "No thunk assigned" errors and
        // marshals resolving to whatever object later occupies an address),
        // and SkPictureRecorder is not designed for heavy reuse — recordings
        // finished earlier on it could read back corrupted (garbage image
        // dims at playback, exponentially growing serialized size). A fresh
        // recorder gives every recording an independent canvas address and
        // an independently owned result. Finished pictures/drawables steal
        // the recorded ops, so the discarded recorder can be collected.
        this.pictureRecorder = PictureRecorder.make()
        if (canvas) {
            this.densityValue = canvas.xscale
        }
        // Bake the canvas density into the recorded picture: geometry is stored
        // at device resolution. Replay positions it with a pure device-space
        // translate (see deviceTranslateMatrix), and the native root replay is
        // identity (see prepareDraw/initRedrawer) — so the CTM at any filtered
        // draw is translate-only, which is required because
        // SkRuntimeImageFilter is translate-only (skbug.com/40044507): under a
        // scaled CTM Skia rasterizes the filter layer at logical resolution and
        // upscales it, which reads as a "soapy" blur of fx content on
        // high-density screens.
        // See docs/second-brain/20_UI_Framework/Rendering_Engine.md#Density Handling
        const d = this.densityValue
        let resultCanvas = wrapCanvasBase(this.pictureRecorder!.beginRecording(
            d * bounds.left, d * bounds.top, d * bounds.right, d * bounds.bottom
        ))
        if (canvas) {
            this.inheritDensity(canvas, resultCanvas)
        }
        if (d != 1.0f) {
            resultCanvas.scale(d, d)
        }
        return resultCanvas
    }

    public inheritDensity(from: Canvas, to: Canvas): void {
        to.xscale = from.xscale
        to.yscale = from.yscale
    }

    // @SuppressWarnings("late-initialization")
    public end!: (bounds: Rect) => Finalizable
    // @SuppressWarnings("late-initialization")
    public draw!: (canvas: Canvas, paint: Paint | undefined, resource: Finalizable | undefined, x: float, y: float) => void

    constructor(type: RecorderType) {
        switch (type) {
        case RecorderType.SeparateRaster:
            this.end = (bounds) => {
                return this.endAsPicture(bounds)
            }
            this.draw = (canvas, paint, resource, x, y) => {
                this.drawSeparateRaster(canvas, paint, resource, x, y)
            }
            break
        case RecorderType.InnerRaster:
            this.end = (bounds) => {
                return this.endAsPicture(bounds)
            }
            this.draw = (canvas, paint, resource, x, y) => {
                this.drawInnerRaster(canvas, paint, resource, x, y)
            }
            break
        case RecorderType.Vector:
            this.end = () => {
                return this.endAsDrawable()
            }
            this.draw = (canvas, paint, resource, x, y) => {
                this.drawVector(canvas, resource, x, y)
            }
            break
        }
    }

    // Replay matrix for device-resolution pictures (see begin()). SkRecorder
    // pre-concats the parent canvas CTM into the stored matrix: recording
    // under CTM S(D) and replaying at the identity native root, the stored
    // matrix must be [1, 0, D·x; 0, 1, D·y] — so the argument we pass is
    // [1/D, 0, x; 0, 1/D, y]. Content D·g then lands at D·g + D·(x, y)
    // (device), and the CTM at any filtered draw is translate-only, so
    // image-filter layers rasterize at the picture's device resolution
    // instead of being upsampled from logical resolution (the fx "soap"
    // defect).
    private deviceTranslateMatrix(x: float, y: float): Mat33 {
        const d = this.density
        if (d == 1.0f) {
            return Mat33.makeTranslate(x, y)
        }
        const inv = 1.0f / d
        return new Mat33([inv, 0.0f, x, 0.0f, inv, y, 0.0f, 0.0f, 1.0f])
    }

    private drawSeparateRaster(canvas: Canvas, paint: Paint | undefined, resource: Finalizable | undefined, x: float, y: float) {
        if (!(resource instanceof Picture))
            throw new Error("Resource must be an instance of [Picture]!")
        // Device-space translate + density as the scale argument: the native
        // drawPicture replays under a scale-neutral CTM (see
        // impl_CanvasBase_DrawPicture) while the picture's own recorded
        // Concat restores content scale — so image-filter layers rasterize at
        // device resolution and offsets must already be device-scaled.
        canvas.drawPicture(
            resource,
            Mat33.makeTranslate(this.density * x, this.density * y),
            this.density,
            paint ?? Paint.make()
        )
    }

    private drawInnerRaster(canvas: Canvas, paint: Paint | undefined, resource: Finalizable | undefined, x: float, y: float) {
        if (!(resource instanceof Picture)) throw new Error("Resource must be an instance of [Picture]!")
        canvas.drawPicture(
            resource,
            Mat33.makeTranslate(this.density * x, this.density * y),
            this.density,
            paint ?? Paint.make()
        )
    }

    private drawVector(canvas: Canvas, resource: Finalizable | undefined, x: float, y: float) {
        if (!(resource instanceof Drawable)) throw new Error("Resource must be an instance of [Drawable]!")
        canvas.drawDrawable(
            resource,
            this.deviceTranslateMatrix(x, y),
            1.0f
        )
    }

    private endAsPicture(bounds: Rect): Picture {
        if (this.pictureRecorder == undefined) {
            this.pictureRecorder = PictureRecorder.make()
        }
        // Cull bounds live in the same device-resolution space as the recorded
        // geometry (density baked in begin()).
        const d = this.densityValue
        const picture = this.pictureRecorder!.finishRecordingAsPictureWithCull(
            d * bounds.left, d * bounds.top, d * bounds.right, d * bounds.bottom
        )
        // The finished picture owns the recorded ops (recorder's internal op
        // buffer included), and begin() gives every recording a fresh recorder —
        // so this one is dead weight. Release it now instead of leaving Skia's
        // op-buffer memory to sit until the next GC finalizes the wrapper: on a
        // continuously drawing window that is a few KB of Skia memory per frame.
        this.releaseRecorder()
        return picture
    }

    /** Drop the spent recorder wrapper, releasing its Skia-side buffers. Idempotent. */
    private releaseRecorder(): void {
        const recorder = this.pictureRecorder
        if (recorder !== undefined) {
            this.pictureRecorder = undefined
            recorder.close()
        }
    }

    private endAsDrawable(): Drawable {
        if (this.pictureRecorder == undefined) {
            this.pictureRecorder = PictureRecorder.make()
        }
        const drawable = this.pictureRecorder!.finishRecordingAsDrawable()
        this.releaseRecorder()
        return drawable
    }
}

export enum Rotation { UNKNOWN = -1, ROTATION_0 = 0, ROTATION_90 = 1, ROTATION_180 = 2, ROTATION_270 = 3 }
