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

import { MutableState, mutableState, scheduleCallback, getCurrentStateManager, setCurrentStateManager } from 'arkui.incremental.runtime'
import { DirectBuffer, Dispatcher, PipeWaiter } from 'arktsx.io'
import { ScrfdFaceDetector, Point2D, Rect2D } from 'arktsx.cv'
import { Camera, openCamera, FrameData, isValidDevicePath, getCameraDevices, CameraPosition } from 'arktsx.camera'
import { ComponentNode, ComponentType, WindowContext } from 'arktsx.ui'
import { GazeTracker } from './gaze-tracker'
import { GazeOptions, GazeEvent, WinkGazeEvent, WinkEvent, WinkSide, HeadEvent, HeadGesture, SmileEvent, SmileGazeEvent, GazeMode, GazeFrame } from './types'

const SCRFD_PARAM_FILE = "scrfd_500m_kps-opt2.param"
const SCRFD_BIN_FILE = "scrfd_500m_kps-opt2.bin"

// Camera-open retry backoff: delays double from FIRST to MAX. Each attempt
// runs the full native open sequence (device enumeration + CameraInput Open
// IPC), so a fixed-rate retry loop would keep the hardware service busy for
// the whole foreground lifetime when permission is denied.
const CAMERA_RETRY_FIRST_MS: long = 500
const CAMERA_RETRY_MAX_MS: long = 30000

// ComponentType.ComponentNode == 2 (ComponentType is not re-exported from arktsx.ui).
// Shared with gaze-events.ets and consumers so the magic constant is not duplicated.
export const COMPONENT_NODE_KIND: int = 2

// Wall-clock time without a single delivered frame that means the camera
// session died mid-run — the app was backgrounded and OHOS tore down the
// capture — rather than a normal gap between frames or sensor warm-up
// (typically 200-500ms after open). Timed, not counted, so neither frame
// rate nor poll cadence can false-trigger it.
const CAMERA_DEAD_MS: long = 2000

// Upper bound for waiting on the inference worker to go idle during stop().
// Only reached if the worker died mid-task; see stop().
const STOP_QUIESCE_TIMEOUT_MS: long = 3000

class GazeHandlers {
    onGaze: ((event: GazeEvent) => void) | undefined = undefined
    onWink: ((event: WinkGazeEvent) => void) | undefined = undefined
    onBlink: ((event: WinkGazeEvent) => void) | undefined = undefined
    onNod: ((event: GazeEvent) => void) | undefined = undefined
    onNodUp: ((event: GazeEvent) => void) | undefined = undefined
    onShakeRight: ((event: GazeEvent) => void) | undefined = undefined
    onShakeLeft: ((event: GazeEvent) => void) | undefined = undefined
    onSmile: ((event: SmileGazeEvent) => void) | undefined = undefined
}

// Global head-gesture handlers that fire regardless of which component node is
// under gaze. Used for navigation gestures (shake-to-switch-tab, nod-to-dismiss)
// that must work even when the current tab's content unmounts on switch.
class GlobalHeadHandlers {
    onNod: ((event: GazeEvent) => void) | undefined = undefined
    onNodUp: ((event: GazeEvent) => void) | undefined = undefined
    onShakeRight: ((event: GazeEvent) => void) | undefined = undefined
    onShakeLeft: ((event: GazeEvent) => void) | undefined = undefined
}

class GazeRegistration {
    node: ComponentNode
    handlers: GazeHandlers
    constructor(node: ComponentNode, handlers: GazeHandlers) {
        this.node = node
        this.handlers = handlers
    }
}

// A running gaze session: owns the camera + inference loop, does face detection
// + gaze/wink analysis, and delivers events to OnGaze/OnWink handlers registered
// against this controller.
export class GazeController {
    readonly gazePoint: MutableState<Point2D | undefined> = mutableState<Point2D | undefined>(undefined)
    readonly faceBox: MutableState<Rect2D | undefined> = mutableState<Rect2D | undefined>(undefined)
    readonly eyeLandmarks: MutableState<Point2D[]> = mutableState<Point2D[]>([])
    readonly imageWidth: MutableState<int> = mutableState<int>(0)
    readonly imageHeight: MutableState<int> = mutableState<int>(0)
    // True once the camera actually streams — set on the first successful
    // open, including the permission-race retries (see start()), so the UI can
    // clear its "camera unavailable" hint reactively.
    readonly cameraStarted: MutableState<boolean> = mutableState<boolean>(false)

    private camera: Camera | undefined = undefined
    // Created lazily on first processFrame() so a controller that is never fed
    // frames costs no worker thread; dropped to undefined again in teardown().
    private dispatcher: Dispatcher | undefined = undefined
    // Terminal: set by stop() so a fully torn-down controller rejects further
    // frames instead of quietly resurrecting its worker. pause() does not set it.
    private disposed: boolean = false
    private tracker: GazeTracker = new GazeTracker()
    private faceDetector: ScrfdFaceDetector = new ScrfdFaceDetector()
    private faceLoaded: boolean = false
    private registrations: GazeRegistration[] = []
    private globalHead: GlobalHeadHandlers = new GlobalHeadHandlers()
    // Per-frame consumers (OnGazeFrame): invoked from dispatch() on the UI
    // thread after every processed camera frame, with all continuous signals.
    private frameHandlers: ((frame: GazeFrame) => void)[] = []
    // Global smile handler — fires on any completed smile regardless of which
    // component node is under gaze (see globalHead for the same idea applied
    // to head gestures).
    private globalSmile: ((event: SmileGazeEvent) => void) | undefined = undefined
    private window: WindowContext
    private options: GazeOptions
    private modelDir: string
    // Cross-thread flags. `active` is written on the UI thread (start/stop) and
    // read on the inference worker; `processing` is set on the UI thread and reset
    // in the worker's finally block. AtomicInt gives the store/load the
    // synchronization a plain boolean lacks.
    private active: AtomicInt = new AtomicInt(1)
    private processing: AtomicInt = new AtomicInt(0)
    private frameCounter: int = 0
    // Inference timing accumulators for the [gaze] performance log.
    private inferenceCount: int = 0
    private inferenceTotal: double = 0.0
    // Retry bookkeeping for the camera-permission/handoff race (see start()).
    private cameraRetryAttempts: int = 0
    private cameraRetryDelayMs: long = CAMERA_RETRY_FIRST_MS
    private cameraRetryTimer: int = -1
    // Dead-session detection: time of the last delivered frame (see
    // CAMERA_DEAD_MS), plus the device path of the last successful open,
    // reused when a session dies mid-run and must be reopened.
    private lastFrameAt: long = 0
    private cameraPath: string = ""
    private frameBuf: DirectBuffer | undefined = undefined
    private frameBufSize: int = 0

    // Delegate detector controls + state to the analysis core.
    get mode(): MutableState<GazeMode> { return this.tracker.mode }
    get confidence(): MutableState<float> { return this.tracker.confidence }
    get calibrating(): MutableState<boolean> { return this.tracker.calibrating }
    get calibrationDot(): MutableState<Point2D | undefined> { return this.tracker.calibrationDot }
    // Radius of the current "spot of gaze" disc, normalized [0,1].
    get gazeRadius(): MutableState<float> { return this.tracker.gazeRadius }
    // Raw geometric head pose in frame space (see GazeTracker.headYaw).
    get headYaw(): MutableState<float> { return this.tracker.headYaw }
    get headPitch(): MutableState<float> { return this.tracker.headPitch }
    // Combined eye openness [0,1] from the adaptive EAR baselines (IRIS mode).
    get eyeOpenness(): MutableState<float> { return this.tracker.eyeOpenness }
    // Per-eye openness for wink mirroring (IRIS mode).
    get eyeOpennessLeft(): MutableState<float> { return this.tracker.eyeOpennessLeft }
    get eyeOpennessRight(): MutableState<float> { return this.tracker.eyeOpennessRight }
    // Continuous smile [0,1] against the resting mouth ratio (all modes).
    get mouthSmile(): MutableState<float> { return this.tracker.mouthSmile }

    switchMode(): void { this.tracker.switchMode() }
    beginCalibration(): void { this.tracker.beginCalibration() }

    // The window's root node, for consumers that resolve gaze positions to
    // pixel coordinates themselves (normalized × root size), as the demo's
    // focus resolver does.
    rootNode(): ComponentNode {
        return this.window.root()
    }

    // Convenience: true when the gaze disc (center + radius, both normalized)
    // touches the node's bounds. Delegates to nodeOverlaps() after converting
    // the normalized point to pixel coordinates. The typical consumer is a
    // per-card highlight in a feed that needs to test overlap without
    // reimplementing the math.
    gazeDiscHits(node: ComponentNode, point: Point2D | undefined, radius: float): boolean {
        if (point === undefined) return false
        const root = this.window.root()
        if (root.boxWidth <= 0.0f || root.boxHeight <= 0.0f) return false
        return this.nodeOverlaps(node, point.x * root.boxWidth, point.y * root.boxHeight, radius * root.boxWidth)
    }

    // Tells the tracker whether the frames it receives are mirrored, so that a
    // reported wink side always refers to the user's own eye. Call this whenever
    // the app flips its preview.
    setMirrored(mirrored: boolean): void { this.tracker.setMirrored(mirrored) }

    // `window` comes from AmbientWindow(): it must be resolved by the caller in a
    // @memo scope, since AmbientWindow() is itself @memo and cannot be called
    // from a constructor. Held as a reference (not a snapshot of its size) so
    // hit-testing keeps working after the window is resized.
    constructor(options: GazeOptions, window: WindowContext) {
        this.window = window
        this.options = options
        this.modelDir = options.modelDir
        this.tracker.setMode(options.mode)
        this.tracker.setModelDir(options.modelDir)
        this.tracker.setDebug(options.debug)
    }

    // The inference worker is created on first use (see processFrame; the
    // camera-retry timer also lives on it). Seeding
    // the app's StateManager on it must happen on the main thread, where
    // getCurrentStateManager() is valid, and ahead of any inference task:
    // timers with equal expiration fire in insertion order, so the 0 ms seed
    // queued here runs before a task enqueued afterwards.
    private ensureDispatcher(): Dispatcher | undefined {
        if (this.dispatcher !== undefined) return this.dispatcher
        const pipeWaiter = PipeWaiter.create()
        if (pipeWaiter === undefined) {
            console.error("[gaze] failed to create inference dispatcher; gaze disabled")
            return undefined
        }
        const dispatcher = new Dispatcher(pipeWaiter, undefined, undefined)
        // Seed the app's StateManager on the inference worker so scheduleCallback()
        // (and mutableState reads) work there — same pattern the framework uses.
        const manager = getCurrentStateManager()
        dispatcher.setTimeout(() => { setCurrentStateManager(manager) }, 0)
        this.dispatcher = dispatcher
        return dispatcher
    }

    // Opens the camera configured in GazeOptions and drives processFrame() from
    // its preview callback. Apps that own their own camera call processFrame()
    // directly and leave this unused.
    start(): boolean {
        if (this.disposed) return false
        // Idempotent: a repeated start() (e.g. a re-run effect scope) must not
        // open a second capture while one streams — the camera service hands
        // out only one input per device per client.
        if (this.camera !== undefined) return true
        const cameraPath = this.options.cameraPath
        let path = cameraPath.length > 0 && isValidDevicePath(cameraPath) ? cameraPath : ""
        if (path.length === 0) {
            // Eyes are on the user: with no explicit device, prefer the front
            // camera. The openCamera("") default is the first device — the rear
            // camera — whose feed never sees the user's face.
            const devices = getCameraDevices()
            for (let i: int = 0; i < devices.length; i++) {
                if (devices[i].position === CameraPosition.FRONT) {
                    path = devices[i].id
                    break
                }
            }
        }
        const opened = this.tryStartCamera(path)
        if (!opened) {
            // The open races the OS permission grant (first launch shows the
            // dialog while the app is already running) and the camera handoff
            // after a fresh restart — a single failed attempt would report
            // "camera unavailable" for the whole session. Retry with doubling
            // backoff instead of needing a full permission-event system.
            if (this.cameraRetryAttempts == 0) {
                this.cameraRetryAttempts = 1
                this.scheduleCameraRetry(path, CAMERA_RETRY_FIRST_MS)
            }
        }
        return opened
    }

    private tryStartCamera(path: string): boolean {
        const camera = openCamera(path, this.options.width, this.options.height)
        if (camera === undefined) return false
        this.camera = camera
        this.active.store(1)
        // Drive the preview poll on the main thread via scheduleCallback, the same
        // way the chat app does. Using camera.startPreview() here looks right but
        // silently delivers no frames: its poll loop only runs once a dispatcher
        // has been seeded (camera.setDispatcher), so the stream starts — camera
        // LED on — but the callback is never invoked. Polling tryReadFrame()
        // directly keeps the read on the main thread and inference on
        // this.dispatcher.
        if (camera.startStream() !== 0) {
            camera.close()
            this.camera = undefined
            this.active.store(0)
            return false
        }
        this.cameraStarted.value = true
        this.cameraPath = path
        this.lastFrameAt = Date.now()
        this.pollCamera()
        return true
    }

    // Camera-open retry with doubling backoff (see CAMERA_RETRY_*_MS): the
    // permission dialog can stay up arbitrarily long, so retries never stop —
    // at the cap, one bounded attempt per CAMERA_RETRY_MAX_MS. Timed by a
    // Dispatcher timer (never the stdlib setTimeout); it fires on the worker,
    // so the callback hops back to the UI thread before touching camera
    // state. Exits on pause()/stop(); after resume() reopening is the
    // caller's start() again.
    private scheduleCameraRetry(path: string, delayMs: long): void {
        const dispatcher = this.ensureDispatcher()
        if (dispatcher === undefined) {
            console.error("[gaze] no dispatcher for camera retry; giving up")
            this.cancelCameraRetry()
            return
        }
        this.cancelCameraRetryTimer()
        this.cameraRetryTimer = dispatcher.setTimeout(() => {
            scheduleCallback(() => { this.retryCamera(path) })
        }, delayMs.toInt())
    }

    private retryCamera(path: string): void {
        this.cameraRetryTimer = -1
        if (this.disposed || this.camera !== undefined || this.active.load() === 0) {
            this.cancelCameraRetry()
            return
        }
        const attempt = this.cameraRetryAttempts
        if (attempt == 1 || attempt % 10 == 0) {
            console.log("[GAZE] camera unavailable, retry attempt " + attempt.toString())
        }
        if (this.tryStartCamera(path)) {
            this.cancelCameraRetry()
            return
        }
        this.cameraRetryAttempts++
        const doubled = this.cameraRetryDelayMs * 2
        this.cameraRetryDelayMs = doubled > CAMERA_RETRY_MAX_MS ? CAMERA_RETRY_MAX_MS : doubled
        this.scheduleCameraRetry(path, this.cameraRetryDelayMs)
    }

    // Drop only the armed timer, leaving the backoff bookkeeping alone, so
    // scheduleCameraRetry() can clear defensively without resetting state.
    private cancelCameraRetryTimer(): void {
        if (this.cameraRetryTimer == -1) return
        if (this.dispatcher !== undefined) {
            this.dispatcher!.clearTimeout(this.cameraRetryTimer)
        }
        this.cameraRetryTimer = -1
    }

    private cancelCameraRetry(): void {
        this.cancelCameraRetryTimer()
        this.cameraRetryAttempts = 0
        this.cameraRetryDelayMs = CAMERA_RETRY_FIRST_MS
    }

    // Reads one camera frame on the main thread, hands it to processFrame() (the
    // heavy inference runs on this.dispatcher), then reschedules itself. Mirrors
    // the chat app's pollOnMainThread() loop.
    private pollCamera(): void {
        if (this.disposed || this.active.load() === 0) return
        const camera = this.camera
        if (camera === undefined) return
        const frame = camera.tryReadFrame()
        if (frame !== undefined) {
            this.lastFrameAt = Date.now()
            this.processFrame(frame)
        } else if (Date.now() - this.lastFrameAt >= CAMERA_DEAD_MS) {
            // A session revoked mid-run (app backgrounded: OHOS tears down the
            // capture, tryReadFrame returns undefined forever) never delivers
            // again — hand control to the open-retry path instead of spinning
            // on a dead camera for the app's lifetime.
            this.cameraDied()
            return
        }
        if (this.active.load() !== 0) {
            scheduleCallback(() => { this.pollCamera() })
        }
    }

    // The open camera stopped delivering frames. Close it and re-enter the
    // standard open-retry path (backoff and all) as if start() had just
    // failed — a dead session must not wedge gaze until the app is killed.
    // `active` stays 1: this is recovery, not pause(), so the retry timer is
    // allowed to fire and a successful reopen resumes the poll loop directly.
    private cameraDied(): void {
        console.log("[GAZE] camera stopped delivering frames, reopening")
        const camera = this.camera
        this.camera = undefined
        this.cameraStarted.value = false
        if (camera !== undefined) {
            camera.stopPreview()
            camera.close()
        }
        this.cancelCameraRetry()
        this.cameraRetryAttempts = 1
        this.scheduleCameraRetry(this.cameraPath, CAMERA_RETRY_FIRST_MS)
    }

    // Pauses frame processing and closes the controller-owned camera (if any),
    // but keeps the worker, models, and registrations alive so resume() — or
    // feeding processFrame() again — works without reloading models. This is
    // what a camera close/reopen cycle wants: the controller outlives the
    // camera session.
    pause(): void {
        this.active.store(0)
        this.cancelCameraRetry()
        if (this.camera !== undefined) {
            this.camera!.stopPreview()
            this.camera!.close()
            this.camera = undefined
            this.cameraStarted.value = false
        }
        // Drop the last displayed estimate so a still-mounted overlay does not
        // keep rendering a stale gaze point from before the pause.
        this.gazePoint.value = undefined
        this.faceBox.value = undefined
        this.eyeLandmarks.value = []
    }

    // Resumes frame processing after pause(). Frames must be fed again — by the
    // app (processFrame) or by the controller's own camera loop (start()).
    resume(): void {
        if (this.disposed) return
        this.active.store(1)
    }

    // Full teardown; the counterpart of pause(). Frees the ncnn models and the
    // frame buffer only after the inference worker is provably idle:
    // Dispatcher.shutdown() does not await an in-flight task (join(false)), so
    // freeing while a detect/estimate call is still running on the worker is a
    // use-after-free. The wait yields to the event loop between checks — never
    // a spin — and the deadline only trips if the worker died mid-task. A
    // stopped controller cannot be restarted; create a new one with StartGaze().
    stop(): void {
        if (this.disposed) return
        this.active.store(0)
        this.cancelCameraRetry()
        this.disposed = true
        if (this.camera !== undefined) {
            this.camera!.stopPreview()
            this.camera!.close()
            this.camera = undefined
        }
        if (this.processing.load() === 1) {
            this.teardownWhenIdle(Date.now() + STOP_QUIESCE_TIMEOUT_MS)
        } else {
            this.teardown()
        }
    }

    // Polls the worker-busy flag between event-loop turns. A task queued but
    // not yet started still runs (the dispatcher stays alive until teardown())
    // and clears the flag in its finally, so the only way to the deadline is a
    // dead worker.
    private teardownWhenIdle(deadline: long): void {
        if (this.processing.load() === 0 || Date.now() >= deadline) {
            if (this.processing.load() === 1) {
                console.error("[gaze] inference worker did not go idle; tearing down anyway")
            }
            this.teardown()
            return
        }
        scheduleCallback(() => { this.teardownWhenIdle(deadline) })
    }

    private teardown(): void {
        if (this.dispatcher !== undefined) {
            this.dispatcher!.shutdown()
            this.dispatcher = undefined
        }
        this.tracker.close()
        this.faceDetector.close()
        if (this.frameBuf !== undefined) {
            this.frameBuf!.close()
            this.frameBuf = undefined
            this.frameBufSize = 0
        }
        this.faceLoaded = false
    }

    registerGaze(node: ComponentNode, handler: (event: GazeEvent) => void): void {
        this.handlersFor(node).onGaze = handler
    }

    registerWink(node: ComponentNode, handler: (event: WinkGazeEvent) => void): void {
        this.handlersFor(node).onWink = handler
    }

    registerBlink(node: ComponentNode, handler: (event: WinkGazeEvent) => void): void {
        this.handlersFor(node).onBlink = handler
    }

    registerNod(node: ComponentNode, handler: (event: GazeEvent) => void): void {
        this.handlersFor(node).onNod = handler
    }

    registerNodUp(node: ComponentNode, handler: (event: GazeEvent) => void): void {
        this.handlersFor(node).onNodUp = handler
    }

    registerShakeRight(node: ComponentNode, handler: (event: GazeEvent) => void): void {
        this.handlersFor(node).onShakeRight = handler
    }

    registerShakeLeft(node: ComponentNode, handler: (event: GazeEvent) => void): void {
        this.handlersFor(node).onShakeLeft = handler
    }

    registerSmile(node: ComponentNode, handler: (event: SmileGazeEvent) => void): void {
        this.handlersFor(node).onSmile = handler
    }

    // Global head-gesture handlers — fire on any head gesture regardless of which
    // node is targeted. Per-node handlers fire first; globals fire after, only if
    // no per-node handler consumed the gesture (i.e. only one of per-node or
    // global fires, not both). For navigation gestures (shake-to-switch-tab,
    // nod-to-dismiss) that must work even when the current tab's content has no
    // registered node.
    registerGlobalNod(handler: (event: GazeEvent) => void): void {
        this.globalHead.onNod = handler
    }

    registerGlobalNodUp(handler: (event: GazeEvent) => void): void {
        this.globalHead.onNodUp = handler
    }

    registerGlobalShakeRight(handler: (event: GazeEvent) => void): void {
        this.globalHead.onShakeRight = handler
    }

    registerGlobalShakeLeft(handler: (event: GazeEvent) => void): void {
        this.globalHead.onShakeLeft = handler
    }

    unregisterGlobalNod(): void {
        this.globalHead.onNod = undefined
    }

    unregisterGlobalNodUp(): void {
        this.globalHead.onNodUp = undefined
    }

    unregisterGlobalShakeRight(): void {
        this.globalHead.onShakeRight = undefined
    }

    unregisterGlobalShakeLeft(): void {
        this.globalHead.onShakeLeft = undefined
    }

    // Global smile handler — same semantics as the global head-gesture
    // handlers above: fires when no per-node OnSmile consumed the gesture.
    registerGlobalSmile(handler: (event: SmileGazeEvent) => void): void {
        this.globalSmile = handler
    }

    unregisterGlobalSmile(): void {
        this.globalSmile = undefined
    }

    // Per-frame handler registration (OnGazeFrame). The handler is invoked on
    // the UI thread after every processed camera frame with a snapshot of the
    // continuous tracking signals — the wiring point for mirrors and other
    // always-on consumers. Unlike a state subscription, it fires straight from
    // the same dispatch path the gesture events use.
    registerFrameHandler(handler: (frame: GazeFrame) => void): void {
        this.frameHandlers.push(handler)
    }

    unregisterFrameHandler(handler: (frame: GazeFrame) => void): void {
        const idx = this.frameHandlers.indexOf(handler)
        if (idx >= 0) this.frameHandlers.splice(idx, 1)
    }

    // Drops every handler bound to a node. Called from the OnGaze/OnWink/OnBlink
    // dispose hooks: without it the list grows on every remount and gaze events
    // keep reaching handlers whose component is long gone.
    unregister(node: ComponentNode): void {
        for (let i: int = 0; i < this.registrations.length; i++) {
            if (this.registrations[i].node === node) {
                this.registrations.splice(i, 1)
                return
            }
        }
    }

    private handlersFor(node: ComponentNode): GazeHandlers {
        for (let i: int = 0; i < this.registrations.length; i++) {
            if (this.registrations[i].node === node) return this.registrations[i].handlers
        }
        const handlers = new GazeHandlers()
        this.registrations.push(new GazeRegistration(node, handlers))
        return handlers
    }

    // Feeds a camera frame. Called either by this controller's own camera loop
    // (start()) or by an app that owns the camera. Honors options.frameStride:
    // one frame in every frameStride is processed, bounding sustained GPU load.
    // The busy-flag below drops frames while inference is in flight, so the
    // stride is an upper bound on cadence, not a backlog.
    processFrame(frame: FrameData): void {
        this.frameCounter++
        if (this.frameCounter % this.options.frameStride !== 0) return
        if (this.disposed || this.active.load() === 0 || this.processing.load() === 1) return
        const dispatcher = this.ensureDispatcher()
        if (dispatcher === undefined) return
        this.processing.store(1)
        const rgbaSize = frame.width * frame.height * 4
        if (this.frameBuf === undefined || this.frameBufSize < rgbaSize) {
            if (this.frameBuf !== undefined) this.frameBuf!.close()
            this.frameBuf = new DirectBuffer(rgbaSize)
            this.frameBufSize = rgbaSize
        }
        // Copy the frame: the camera reuses its buffer on the next poll.
        this.frameBuf!.copyFrom(frame.data, 0, 0, rgbaSize)
        const buf = this.frameBuf!
        const width = frame.width
        const height = frame.height

        dispatcher.setTimeoutAsync(async (): Promise<void> => {
            try {
                if (this.active.load() === 0) return
                if (!this.faceLoaded) {
                    if (this.options.debug) console.log("[gaze] loading SCRFD from " + this.modelDir)
                    this.faceLoaded = this.faceDetector.load(this.modelDir + "/" + SCRFD_PARAM_FILE, this.modelDir + "/" + SCRFD_BIN_FILE)
                    if (!this.faceLoaded) {
                        console.error("[gaze] SCRFD load FAILED, modelDir=" + this.modelDir)
                        return
                    }
                    if (this.options.debug) console.log("[gaze] SCRFD loaded")
                }
                const t0: long = Date.now()
                const faces = this.faceDetector.detect(buf, width, height, 4)
                const detectMs: long = Date.now() - t0
                let point: Point2D | undefined = undefined
                let box: Rect2D | undefined = undefined
                let eyes: Point2D[] = []
                if (faces.length > 0 && faces[0].landmarks.length >= 2) {
                    box = faces[0].rect
                    eyes = [faces[0].landmarks[0], faces[0].landmarks[1]]
                    point = this.tracker.estimate(buf, width, height, faces[0])
                }
                const estimateMs: long = Date.now() - t0 - detectMs
                this.perfSample(detectMs, estimateMs)
                scheduleCallback(() => { this.dispatch(point, box, eyes, width, height) })
            } catch (e) {
                // The coroutine machinery logs only the exception class; surface
                // the message (it names the unresolved symbol) so native/abc
                // mismatches are diagnosable on device.
                console.error("[gaze] worker failed: " + e.message)
                throw e
            } finally {
                this.processing.store(0)
            }
        }, 0)
    }

    // Per-frame inference cost (SCRFD detect + tracker estimate) and the
    // effective processed-frame cadence, EMA-smoothed and logged once per ~60
    // processed frames when options.debug is set. Shows at a glance what one
    // inference costs on this machine and whether the stride loop keeps up.
    private perfDetectMs: float = 0.0f
    private perfEstimateMs: float = 0.0f
    private perfIntervalMs: float = 0.0f
    private perfLastDispatchMs: long = 0
    private perfCount: int = 0

    private perfSample(detectMs: long, estimateMs: long): void {
        if (!this.options.debug) return
        this.perfCount++
        this.perfDetectMs += (detectMs.toFloat() - this.perfDetectMs) * 0.1f
        this.perfEstimateMs += (estimateMs.toFloat() - this.perfEstimateMs) * 0.1f
        if (this.perfCount % 60 === 0) {
            const fps = 1000.0 / Math.max(this.perfIntervalMs.toDouble(), 1.0)
            console.log("[gaze] perf: detect=" + this.perfDetectMs.toDouble().toFixed(1) +
                "ms tracker=" + this.perfEstimateMs.toDouble().toFixed(1) +
                "ms loop=" + this.perfIntervalMs.toDouble().toFixed(0) +
                "ms (" + fps.toFixed(1) + "fps)")
        }
    }

    // Runs on the UI thread, after the tracker has updated its state.
    private dispatch(point: Point2D | undefined, box: Rect2D | undefined, eyes: Point2D[], width: int, height: int): void {
        const now: long = Date.now()
        if (this.perfLastDispatchMs !== 0) {
            this.perfIntervalMs += ((now - this.perfLastDispatchMs).toFloat() - this.perfIntervalMs) * 0.1f
        }
        this.perfLastDispatchMs = now
        this.gazePoint.value = point
        this.faceBox.value = box
        this.eyeLandmarks.value = eyes
        if (this.imageWidth.value !== width) this.imageWidth.value = width
        if (this.imageHeight.value !== height) this.imageHeight.value = height
        if (point !== undefined) {
            this.dispatchGazeToHandlers(point)
        }
        const wink = this.tracker.winkEvent.value
        if (wink !== undefined) {
            this.dispatchWinkToHandlers(wink, point)
            this.tracker.clearWink()
        }
        const headEvent = this.tracker.headEvent.value
        if (headEvent !== undefined) {
            this.dispatchHeadToHandlers(headEvent, point)
            this.tracker.clearHeadEvent()
        }
        const smileEvent = this.tracker.smileEvent.value
        if (smileEvent !== undefined) {
            this.dispatchSmileToHandlers(smileEvent, point)
            this.tracker.clearSmile()
        }
        // Continuous consumers last: they read the freshly written states, and
        // the tracker's own state publishes were queued before this dispatch,
        // so pose/openness/smile are current for this frame.
        if (this.frameHandlers.length > 0) {
            const frame = new GazeFrame(
                point,
                box,
                this.tracker.headYaw.value,
                this.tracker.headPitch.value,
                this.tracker.eyeOpenness.value,
                this.tracker.eyeOpennessLeft.value,
                this.tracker.eyeOpennessRight.value,
                this.tracker.mouthSmile.value,
                width.toFloat(),
                height.toFloat())
            for (let i: int = 0; i < this.frameHandlers.length; i++) {
                this.frameHandlers[i](frame)
            }
        }
    }

    // Disc-over-rectangle test: true when the gaze disc (center + radius) touches
    // the node's bounds. This is the overlap-based targeting that makes a noisy
    // point usable — a bigger, lower-confidence spot claims more area. Public so
    // consumers (e.g. per-card highlight in a feed) can test overlap without
    // reimplementing the math.
    //
    // Deliberately uses LAYOUT bounds, not the composed visual transform:
    // expanding the rect by the focus scale makes the grown card overlap its
    // neighbours, so one gaze position hits several cards at once and they
    // fight (observed: focus count spiking to 3-4 and oscillating). The focus
    // scale stays a visual affordance; the gaze disc radius already provides
    // the tolerance slack.
    nodeOverlaps(node: ComponentNode, px: float, py: float, radius: float): boolean {
        const left = node.globalX
        const top = node.globalY
        const right = left + node.boxWidth
        const bottom = top + node.boxHeight
        // Clamp the point to the rect per axis (the historic code clamped the
        // Y axis against px — fixed here) and test disc-vs-corner distance.
        const cx = px < left ? left : (px > right ? right : px)
        const cy = py < top ? top : (py > bottom ? bottom : py)
        const dx = px - cx
        const dy = py - cy
        return (dx * dx + dy * dy) <= radius * radius
    }

    private findTopNode(px: float, py: float, radius: float): ComponentNode | undefined {
        let best: ComponentNode | undefined = undefined
        let bestArea: float = 0.0f
        for (let i: int = 0; i < this.registrations.length; i++) {
            const node = this.registrations[i].node
            if (node.discarded) continue
            if (!this.nodeOverlaps(node, px, py, radius)) continue
            const area = node.boxWidth * node.boxHeight
            if (best === undefined || area < bestArea) {
                best = node
                bestArea = area
            }
        }
        return best
    }

    // Finds the node the gaze disc overlaps the MOST, for one-shot gestures that
    // should act on the element the user is looking at rather than the exact
    // topmost one. Among overlapping, similarly sized siblings the one whose
    // center is closest to the gaze point has the largest intersection, so center
    // distance is used as a monotonic proxy for overlap area. Ties break to the
    // smaller node — the same rule the demo's selection resolver uses, so a
    // wink acts on exactly the card the visible selection shows.
    private findMaxOverlapNode(px: float, py: float, radius: float): ComponentNode | undefined {
        let best: ComponentNode | undefined = undefined
        let bestDist: float = 0.0f
        let bestArea: float = 0.0f
        for (let i: int = 0; i < this.registrations.length; i++) {
            const node = this.registrations[i].node
            if (node.discarded) continue
            if (!this.nodeOverlaps(node, px, py, radius)) continue
            const cx = node.globalX + node.boxWidth / 2.0f
            const cy = node.globalY + node.boxHeight / 2.0f
            const dx = px - cx
            const dy = py - cy
            const dist = dx * dx + dy * dy
            const area = node.boxWidth * node.boxHeight
            if (best === undefined || dist < bestDist || (dist == bestDist && area < bestArea)) {
                best = node
                bestDist = dist
                bestArea = area
            }
        }
        return best
    }

    private dispatchGazeToHandlers(point: Point2D): void {
        // Read the root box every dispatch rather than caching it: the window can
        // be resized at any time and a stale size silently skews every hit test.
        const root = this.window.root()
        if (root.boxWidth <= 0.0f || root.boxHeight <= 0.0f) return
        const px = point.x * root.boxWidth
        const py = point.y * root.boxHeight
        const radius = this.tracker.gazeRadius.value * root.boxWidth
        for (let i: int = 0; i < this.registrations.length; i++) {
            const node = this.registrations[i].node
            if (node.discarded) continue
            if (!this.nodeOverlaps(node, px, py, radius)) continue
            const handlers = this.registrations[i].handlers
            if (handlers.onGaze !== undefined) handlers.onGaze!(new GazeEvent(point.x, point.y, this.tracker.gazeRadius.value))
        }
    }

    private dispatchWinkToHandlers(wink: WinkEvent, point: Point2D | undefined): void {
        if (point === undefined) return
        const root = this.window.root()
        if (root.boxWidth <= 0.0f || root.boxHeight <= 0.0f) return
        const gazeX = point.x
        const gazeY = point.y
        const px = gazeX * root.boxWidth
        const py = gazeY * root.boxHeight
        const radius = this.tracker.gazeRadius.value * root.boxWidth
        // A wink/blink acts on the element the user is most looking at: pick the
        // node with the biggest gaze-disc intersection rather than the exact
        // topmost one, so "select" targets the card under the whole spot of gaze.
        const top = this.findMaxOverlapNode(px, py, radius)
        if (top === undefined) return
        for (let i: int = 0; i < this.registrations.length; i++) {
            if (this.registrations[i].node !== top) continue
            const handlers = this.registrations[i].handlers
            const event = new WinkGazeEvent(gazeX, gazeY, wink.side, this.tracker.gazeRadius.value)
            if (wink.side === WinkSide.BLINK) {
                if (handlers.onBlink !== undefined) handlers.onBlink!(event)
            } else if (handlers.onWink !== undefined) {
                handlers.onWink!(event)
            }
        }
    }

    private dispatchHeadToHandlers(headEvent: HeadEvent, point: Point2D | undefined): void {
        if (point === undefined) return
        const root = this.window.root()
        if (root.boxWidth <= 0.0f || root.boxHeight <= 0.0f) return
        const px = point.x * root.boxWidth
        const py = point.y * root.boxHeight
        // Like a wink, a head gesture is a one-shot: target the center, not the disc.
        let top = this.findTopNode(px, py, 0.0f)
        if (top === undefined) {
            // During a nod/shake the gaze point can drift off the exact center of
            // the card the user is looking at; fall back to the gaze disc so the
            // gesture still lands on the intended card rather than being dropped.
            top = this.findTopNode(px, py, this.tracker.gazeRadius.value * root.boxWidth)
        }
        const event = new GazeEvent(point.x, point.y, this.tracker.gazeRadius.value)
        let handled: boolean = false
        if (top !== undefined) {
            for (let i: int = 0; i < this.registrations.length; i++) {
                if (this.registrations[i].node !== top) continue
                const handlers = this.registrations[i].handlers
                if (headEvent.gesture === HeadGesture.NOD) {
                    if (handlers.onNod !== undefined) { handlers.onNod!(event); handled = true }
                } else if (headEvent.gesture === HeadGesture.NOD_UP) {
                    if (handlers.onNodUp !== undefined) { handlers.onNodUp!(event); handled = true }
                } else if (headEvent.gesture === HeadGesture.SHAKE_RIGHT) {
                    if (handlers.onShakeRight !== undefined) { handlers.onShakeRight!(event); handled = true }
                } else if (handlers.onShakeLeft !== undefined) {
                    handlers.onShakeLeft!(event); handled = true
                }
            }
        }
        // Fall through to global handlers if no per-node handler fired. This lets
        // navigation gestures (shake-to-switch-tab, nod-to-dismiss) work even when
        // the current tab's content has no registered node (e.g. a static page).
        if (!handled) {
            if (headEvent.gesture === HeadGesture.NOD) {
                if (this.globalHead.onNod !== undefined) this.globalHead.onNod!(event)
            } else if (headEvent.gesture === HeadGesture.NOD_UP) {
                if (this.globalHead.onNodUp !== undefined) this.globalHead.onNodUp!(event)
            } else if (headEvent.gesture === HeadGesture.SHAKE_RIGHT) {
                if (this.globalHead.onShakeRight !== undefined) this.globalHead.onShakeRight!(event)
            } else if (headEvent.gesture === HeadGesture.SHAKE_LEFT) {
                if (this.globalHead.onShakeLeft !== undefined) this.globalHead.onShakeLeft!(event)
            }
        }
    }

    // A smile is a one-shot like a head gesture: target the node under the
    // gaze center (falling back to the gaze disc), and let the global handler
    // take it when no per-node OnSmile fired.
    private dispatchSmileToHandlers(smile: SmileEvent, point: Point2D | undefined): void {
        if (point === undefined) return
        const root = this.window.root()
        if (root.boxWidth <= 0.0f || root.boxHeight <= 0.0f) return
        const px = point.x * root.boxWidth
        const py = point.y * root.boxHeight
        let top = this.findTopNode(px, py, 0.0f)
        if (top === undefined) {
            top = this.findTopNode(px, py, this.tracker.gazeRadius.value * root.boxWidth)
        }
        const event = new SmileGazeEvent(point.x, point.y, smile.intensity, this.tracker.gazeRadius.value)
        let handled: boolean = false
        if (top !== undefined) {
            for (let i: int = 0; i < this.registrations.length; i++) {
                if (this.registrations[i].node !== top) continue
                const handlers = this.registrations[i].handlers
                if (handlers.onSmile !== undefined) { handlers.onSmile!(event); handled = true }
            }
        }
        if (!handled && this.globalSmile !== undefined) this.globalSmile!(event)
    }
}

export function StartGaze(options: GazeOptions, window: WindowContext): GazeController {
    return new GazeController(options, window)
}

export function StopGaze(controller: GazeController): void {
    controller.stop()
}
