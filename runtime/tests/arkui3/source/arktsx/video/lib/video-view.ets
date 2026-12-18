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
 * VideoView — the Video Stage 1 UI surface.
 *
 * Pairs with VideoViewState, which owns a VideoPlayer engine plus the
 * MutableStates the component renders from. The engine delivers frames on its
 * worker thread; the state object stages bytes there (a rotating pool of
 * DirectBuffers — no per-frame native malloc/free) and hops to the main
 * thread via scheduleCallback for the painter swap — memo state is only ever
 * written on the main thread.
 *
 * The component follows CameraView's shape with one refinement: the painter
 * is a MutableState on the state object, read inside this memo scope, so a
 * painter swap re-runs exactly this component and nothing around it.
 */

import { memo, memo_skip } from 'arkui.incremental.runtime.annotations'
import {
    MutableState,
    findCurrentStateManager,
    mutableState,
    scheduleCallback,
} from 'arkui.incremental.runtime'
import {
    Alignment,
    AmbientWindow,
    Color,
    ComponentEvent,
    Container,
    ImageCore,
    ImageFit,
    ImagePainter,
    ImageStyle,
    OnAppear,
    OnClick,
    OnDispose,
    SizePolicy,
    Text,
    TextStyle,
    WindowContext,
    makeSkoalaImagePainter,
} from 'arktsx.ui'
import {
    ColorAlphaType,
    ColorInfo,
    ColorSpace,
    ColorType,
    Data,
    Image as SkiaImage,
    ImageInfo,
    PointerEvent,
} from 'arktsx.graphics'
import { DirectBuffer } from 'arktsx.io'
import { VideoSource } from './source'
import { VideoError } from './types'
import {
    DecodedVideoFrame,
    PlaybackState,
    VideoPlayer,
    VideoPlayerOptions,
    playbackStateToString,
} from './video-player'

// Depth of the sink-side raster buffer pool: with a one-swap-late retire the
// writer is never two frames ahead of what the renderer may still be drawing.
const RASTER_POOL_SLOTS: int = 3

/**
 * Engine + render state for one video surface. Create with rememberDisposable
 * in a memo scope (or plain `new` outside the UI), drive with load/play/pause/
 * seekTo, and render with VideoView.
 */
export class VideoViewState {
    readonly painter: MutableState<ImagePainter | undefined> = mutableState<ImagePainter | undefined>(undefined)
    readonly statusLabel: MutableState<string> = mutableState<string>("idle")
    readonly errorText: MutableState<string> = mutableState<string>("")
    /** Coded size of the current stream (0 until the first decoded frame). */
    readonly frameWidth: MutableState<int> = mutableState<int>(0)
    readonly frameHeight: MutableState<int> = mutableState<int>(0)

    private player: VideoPlayer | undefined = undefined
    private loop: boolean = false
    private closed: boolean = false

    // Worker side: rotating pool the engine ring slot is copied into. One
    // copy stays (the ring slot is overwritten by the next decode); the pool
    // removes the per-frame native malloc/free churn. Pool storage is only
    // ever touched from the engine worker; close() deliberately does not
    // free it (that would race an in-flight copy) — buffers are left for
    // their DirectBuffer finalizers.
    private rasterPool: DirectBuffer[] = []
    private rasterCursor: int = 0

    // Main side: the live painter's image/data plus the previous frame's,
    // retired one swap late — the renderer may still be drawing the previous
    // painter when a new one publishes (makeWithoutCopy does not own pixels).
    private liveImage: SkiaImage | undefined = undefined
    private liveData: Data | undefined = undefined
    private retiredImage: SkiaImage | undefined = undefined
    private retiredData: Data | undefined = undefined

    // Focus observer installed by VideoView (stable identity for removal).
    private focusPauseObserver: (() => void) | undefined = undefined

    /**
     * Optional one-shot completion hook (non-looping streams). Invoked on the
     * main thread from the engine's onCompleted hop; hosts use it for
     * surface notifications (e.g. a2ui's videoCompleted server action).
     */
    onCompleted: (() => void) | undefined = undefined

    /** Fetch + prepare the source. Call once; resolves false on failure. */
    async load(source: VideoSource, loop: boolean): Promise<boolean> {
        if (this.closed || this.player !== undefined) {
            return false
        }
        this.loop = loop
        const options = new VideoPlayerOptions()
        options.loop = loop
        // Captured here (main thread, memo context) so the engine can bind this
        // to its worker and scheduleCallback() works from worker callbacks.
        // findCurrentStateManager (unlike getCurrentStateManager) returns
        // undefined instead of throwing when no manager exists.
        options.stateManager = findCurrentStateManager()

        const player = new VideoPlayer(options)
        this.player = player
        player.onStateChanged = (from: PlaybackState, to: PlaybackState): void => {
            scheduleCallback((): void => {
                if (!this.closed) this.statusLabel.value = playbackStateToString(to)
            })
        }
        player.onFrame = (frame: DecodedVideoFrame): void => {
            this.handleFrameOnWorker(frame)
        }
        player.onResolutionChanged = (width: int, height: int): void => {
            // Fires on the engine worker; hop so memo state is written on
            // the main thread only.
            scheduleCallback((): void => {
                if (!this.closed) {
                    this.frameWidth.value = width
                    this.frameHeight.value = height
                }
            })
        }
        player.onError = (code: VideoError, text: string): void => {
            scheduleCallback((): void => {
                if (!this.closed) this.errorText.value = `${text} (code ${code})`
            })
        }
        player.onCompleted = (): void => {
            scheduleCallback((): void => {
                if (this.closed) return
                if (!this.loop) this.statusLabel.value = "completed"
                const completed = this.onCompleted
                if (completed !== undefined) {
                    completed()
                }
            })
        }
        return player.load(source)
    }

    play(): void {
        this.player?.play()
    }

    pause(): void {
        this.player?.pause()
    }

    toggle(): void {
        const player = this.player
        if (player === undefined) return
        if (player.isPlaying()) {
            player.pause()
        } else {
            player.play()
        }
    }

    seekTo(targetUs: long): void {
        this.player?.seekTo(targetUs)
    }

    isPlaying(): boolean {
        const player = this.player
        return player !== undefined && player.isPlaying()
    }

    positionUs(): long {
        const player = this.player
        if (player === undefined) return 0
        return player.positionUs()
    }

    durationUs(): long {
        const player = this.player
        if (player === undefined) return 0
        return player.durationUs()
    }

    playbackState(): PlaybackState {
        const player = this.player
        if (player === undefined) return PlaybackState.IDLE
        return player.playbackState()
    }

    /** Pause on window focus loss; installed by VideoView, removed on dispose. */
    installFocusPause(win: WindowContext): void {
        if (this.focusPauseObserver !== undefined) return
        const observer = (): void => {
            this.pause()
        }
        this.focusPauseObserver = observer
        win.addFocusLostObserver(observer)
    }

    /** Remove the focus observer installed by installFocusPause. */
    removeFocusPause(win: WindowContext): void {
        const observer = this.focusPauseObserver
        if (observer === undefined) return
        this.focusPauseObserver = undefined
        win.removeFocusLostObserver(observer)
    }

    close(): void {
        if (this.closed) return
        this.closed = true
        this.player?.close()
        this.player = undefined
        this.painter.value = undefined
        if (this.retiredImage !== undefined) {
            this.retiredImage!.close()
            if (this.retiredData !== undefined) this.retiredData!.close()
        }
        this.retiredImage = undefined
        this.retiredData = undefined
        if (this.liveImage !== undefined) {
            this.liveImage!.close()
            if (this.liveData !== undefined) this.liveData!.close()
        }
        this.liveImage = undefined
        this.liveData = undefined
        // rasterPool: only the worker touches it (close() may run while a
        // copy is in flight); dropping the references hands the buffers to
        // their DirectBuffer finalizers.
        this.rasterPool = []
    }

    // --- Worker side (engine callbacks). ---

    /**
     * Copy the decoded frame (a ring slot the next decode overwrites) into
     * the next pooled buffer and hand it to the main thread via
     * scheduleCallback. The pool is (re)sized here on the worker; old-size
     * buffers are dropped for their finalizers because a live painter may
     * still reference them.
     */
    private handleFrameOnWorker(frame: DecodedVideoFrame): void {
        const bytes = frame.sizeBytes()
        if (this.rasterPool.length === 0 || this.rasterPool[0].length() !== bytes) {
            this.rasterPool = []
            for (let i: int = 0; i < RASTER_POOL_SLOTS; i++) {
                this.rasterPool.push(new DirectBuffer(bytes))
            }
            this.rasterCursor = 0
        }
        const buffer = this.rasterPool[this.rasterCursor]
        this.rasterCursor = (this.rasterCursor + 1) % RASTER_POOL_SLOTS
        buffer.copyFrom(frame.buffer(), 0, 0, bytes)
        const width = frame.width
        const height = frame.height
        scheduleCallback((): void => {
            this.publishOnMain(buffer, width, height)
        })
    }

    // --- Main side (scheduleCallback hops). ---

    /** Build a zero-copy raster image over the pooled buffer and swap it in. */
    private publishOnMain(buffer: DirectBuffer, width: int, height: int): void {
        if (this.closed) {
            return // buffer stays pool-owned; freed with the state
        }
        const bytes = width * height * 4
        const data = Data.makeWithoutCopy(buffer.address(), bytes)
        const image = SkiaImage.makeRasterData(
            new ImageInfo(
                new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()),
                width,
                height),
            data,
            width * 4)
        // @SuppressWarnings("constant-condition")
        if (image === undefined) {
            data.close()
            return
        }
        // Retire the previous frame's image one swap LATE: the renderer can
        // still be drawing the outgoing painter at this moment.
        if (this.retiredImage !== undefined) {
            this.retiredImage!.close()
            if (this.retiredData !== undefined) this.retiredData!.close()
        }
        this.retiredImage = this.liveImage
        this.retiredData = this.liveData
        this.liveImage = image
        this.liveData = data
        this.painter.value = makeSkoalaImagePainter(image)
    }
}

/**
 * The video surface: painter frame when loaded, error text when the engine
 * failed (a missing decoder backend names the import to add), status label
 * otherwise. Tap toggles play/pause unless an onTap override is supplied
 * (overriding taps also disables the default toggle). Focus loss pauses
 * playback (composable with other window focus users).
 *
 * Usage in a memo scope:
 *   const state = rememberDisposable(() => new VideoViewState(), (s) => s?.close())
 *   VideoView(state)
 *   state.load(new FileVideoSource(path), false)  // second arg: loop
 */
@memo
export function VideoView(
    state: VideoViewState,
    pauseOnFocusLost: boolean = true,
    imageFit: ImageFit = ImageFit.Cover,
    @memo_skip onTap?: () => void,
): void {
    // AmbientWindow is @memo — resolve the window here in the memo scope.
    // The GPU VideoTexture path (attachGpu) is intentionally left off for now:
    // its updateBackendTexture upload on a non-renderable texture produces
    // sparse/sheared frames, and the camera module's proven default is the CPU
    // raster path (useGpuRendering = false).
    const win = AmbientWindow()

    OnAppear((event: ComponentEvent) => {
        if (pauseOnFocusLost) {
            state.installFocusPause(win)
        }
    })
    OnDispose((event: ComponentEvent) => {
        if (pauseOnFocusLost) {
            state.removeFocusPause(win)
        }
    })

    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        color: Color.rgb(16, 16, 16),
        alignment: Alignment.Center,
    }) {
        OnClick((event: PointerEvent) => {
            if (onTap !== undefined) {
                onTap()
            } else {
                state.toggle()
            }
        })
        const painter = state.painter.value
        if (painter !== undefined) {
            ImageCore(painter, {
                imageFit: imageFit,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            } as ImageStyle)
        } else {
            const error = state.errorText.value
            if (error.length > 0) {
                Text(error, { fontSize: 12, color: Color.rgb(255, 130, 130) } as TextStyle)
            } else {
                Text(`video: ${state.statusLabel.value}`, { fontSize: 12, color: Color.Gray } as TextStyle)
            }
        }
    }
}
