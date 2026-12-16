/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import { memo } from "arkui.incremental.runtime.annotations"
import {
    MutableState,
    mutableState,
    remember,
    rememberDisposable,
    scheduleCallback,
} from "arkui.incremental.runtime"
import { Dispatcher } from "arktsx.io"
import { pointer, nullptr } from "@koalaui/interop"
import { DirectContext, Image, VideoTexture, OS, Platform, getTimestamp } from "arktsx.graphics"
import {
    AmbientContext,
    Component,
    ComponentBoundsChangedEvent,
    CurrentWindow,
    ImageCore,
    ImageFit,
    ImagePainter,
    ImageStyle,
    OnBoundsChange,
    OnPointerDown,
    OnPointerUp,
    OnPointerScroll,
    PointerEvent,
    SizePolicy,
    UseBoxLayout,
    makeSkoalaImagePainter,
} from "arktsx.ui"
import { WebView as WebViewNative } from "./generated"
import { WebViewController } from "./controller"
import { WebViewCallbacks, WebViewStyle } from "./types"
import { getForeignContext } from "arktsx.utils"
import { ChromiumWebView } from "./chromium"

// Snapshot cadence once the page settles: every Nth frame instead of every
// frame, so a static page doesn't re-swizzle + re-upload its full frame buffer.
const IDLE_SNAPSHOT_INTERVAL: int = 6

/**
 * Owns the native handle + the `VideoTexture` that carries the desktop
 * snapshot to an `ImageCore`, and drives the self-rescheduling poll loop:
 * `pollFrame()` refreshes the painter, `controller.poll()` mirrors native
 * state into `MutableState`, and `dispatchCallbacks()` diffs that state into
 * the user's lifecycle callbacks. On mobile `snapshot()` returns 0 and
 * `painterState` stays undefined — the browser is a native overlay instead.
 */
class WebViewHost {
    readonly handle: pointer
    painterState: MutableState<ImagePainter | undefined>
    controller: WebViewController
    callbacks: WebViewCallbacks | undefined
    width: int
    height: int
    directContext: DirectContext | undefined
    peer: pointer
    frame: pointer
    private videoTexture: VideoTexture | undefined = undefined
    private frameBuffer: ArrayBuffer | undefined = undefined
    private active: boolean = false
    private lastImage: Image | undefined = undefined
    private prevUrl: string = ""
    private prevTitle: string = ""
    private prevProgress: int = 0
    private prevLoading: boolean = false
    private idleFrame: int = 0
    private lastCaptureTs: long = 0
    private chromium: ChromiumWebView | undefined = undefined

    constructor(
        controller: WebViewController,
        callbacks: WebViewCallbacks | undefined,
        width: int,
        height: int,
        directContext: DirectContext | undefined,
        peer: pointer,
        frame: pointer,
        initialUrl: string | undefined,
        html: string | undefined,
        baseUrl: string | undefined,
        jsEnabled: boolean | undefined,
        userAgent: string | undefined,
        environment: pointer,
        appContext: pointer,
        dispatcher: Dispatcher,
    ) {
        this.controller = controller
        this.callbacks = callbacks
        this.width = width
        this.height = height
        this.directContext = directContext
        this.peer = peer
        this.frame = frame
        this.painterState = mutableState<ImagePainter | undefined>(undefined)
        if (Platform.isMobile() || Platform.os == OS.MacOS) {
            this.handle = WebViewNative.create(
                initialUrl ?? "", html ?? "", baseUrl ?? "", jsEnabled ?? true, userAgent ?? "", width, height,
                environment, appContext)
            controller.attach(this.handle)
        } else {
            // Linux desktop: headless Chromium driven over CDP. macOS uses the
            // native WKWebView overlay path above, like the mobile platforms.
            this.handle = nullptr
            const chromium = new ChromiumWebView(dispatcher)
            this.chromium = chromium
            chromium.setScreenshotCallback((image: Image | undefined) => {
                if (image !== undefined) {
                    this.painterState.value = makeSkoalaImagePainter(image)
                }
            })
            const reportError = (message: string): void => {
                scheduleCallback(() => {
                    if (this.chromium !== chromium) return
                    console.error(`[WebView] ${message}`)
                    this.callbacks?.onError?.(-1, message)
                })
            }
            chromium.start(initialUrl ?? "about:blank", width, height, reportError)
                .catch((error: Error) => reportError(error.message))
        }
    }

    start(): void {
        if (this.active) return
        this.active = true
        scheduleCallback(() => {
            this.pollStep()
        })
    }

    close(): void {
        this.active = false
        this.controller.detach()
        const chromium = this.chromium
        if (chromium !== undefined) {
            chromium.close()
            this.chromium = undefined
        }
        const h = this.handle
        if (h !== nullptr) {
            WebViewNative.destroy(h)
        }
        const img = this.lastImage
        if (img !== undefined) {
            img.close()
        }
        this.lastImage = undefined
        const vt = this.videoTexture
        if (vt !== undefined) {
            vt.close()
        }
        this.videoTexture = undefined
        // Do NOT clear painterState here: close() runs during ScopeImpl.dispose
        // (the "updating a call tree" phase), and mutating tracked MutableState
        // at that point throws "prohibited to modify a state when updating a
        // call tree". The painter is released when the scope disposes the state.
    }

    private pollStep(): void {
        if (!this.active) return
        const chromium = this.chromium
        if (chromium !== undefined) {
            // Linux CDP path is self-driving: ChromiumWebView runs an event-driven
            // pollLoop plus a 1/s capture timer. No per-frame work here — return
            // without rescheduling so we don't spin the frame loop.
            return
        }
        const h = this.handle
        if (h !== nullptr) {
            this.controller.poll()
            this.dispatchCallbacks()
            // Snapshot at full rate while loading, then throttle once settled
            // (see IDLE_SNAPSHOT_INTERVAL) so a static page doesn't burn GPU.
            if (this.controller.isLoading.value || this.idleFrame === 0) {
                this.pollFrame(h)
            }
            this.idleFrame = this.controller.isLoading.value
                ? 0
                : (this.idleFrame + 1) % IDLE_SNAPSHOT_INTERVAL
        }
        if (this.active) {
            scheduleCallback(() => {
                this.pollStep()
            })
        }
    }

    setBounds(x: int, y: int, w: int, h: int): void {
        if (w <= 0 || h <= 0) return
        if (w !== this.width || h !== this.height) {
            this.width = w
            this.height = h
            // The snapshot buffer and video texture are sized to the old
            // bounds; drop them so the next pollFrame recreates them at the
            // new size.
            this.frameBuffer = undefined
            const vt = this.videoTexture
            if (vt !== undefined) {
                vt.close()
                this.videoTexture = undefined
            }
        }
        // Always propagate: position-only moves matter for the mobile overlay.
        const hnd = this.handle
        if (hnd !== nullptr) WebViewNative.setBounds(hnd, x, y, w, h)
    }

    /** Forwards a synthesized pointer event (0=press 1=release) into the page. */
    forwardPointer(type: int, x: int, y: int, button: int): void {
        const chromium = this.chromium
        if (chromium !== undefined) {
            chromium.pointer(type, x, y, button)
            return
        }
        const h = this.handle
        if (h !== nullptr) WebViewNative.forwardPointerEvent(h, type, x.toFloat(), y.toFloat(), button, 0)
    }

    /** Forwards a scroll-wheel delta into the page. */
    scroll(x: int, y: int, deltaX: int, deltaY: int): void {
        const chromium = this.chromium
        if (chromium !== undefined) chromium.scroll(x, y, deltaX, deltaY)
    }

    private pollFrame(h: pointer): void {
        if (this.directContext === undefined) return
        const buf = this.ensureFrameBuffer()
        if (buf === undefined) return
        const bytes = WebViewNative.snapshot(h, buf)
        // Mobile overlay: snapshot() returns 0 (no pixels flow through), so
        // skip the GPU texture entirely rather than failing to create one.
        if (bytes <= 0) return
        const vt = this.ensureVideoTexture()
        if (vt === undefined) return
        try {
            vt.updateFrame(buf)
            const image = vt.getImage()
            const prev = this.lastImage
            this.lastImage = image
            this.painterState.value = makeSkoalaImagePainter(image)
            if (prev !== undefined) prev.close()
        } catch (e) {
            // A transient GPU upload/ref failure keeps the previous painter.
        }
    }

    private ensureVideoTexture(): VideoTexture | undefined {
        if (this.videoTexture !== undefined) return this.videoTexture
        const ctx = this.directContext
        if (ctx === undefined) return undefined
        try {
            this.videoTexture = VideoTexture.create(ctx, this.width, this.height, this.peer, this.frame)
        } catch (e) {
            this.videoTexture = undefined
        }
        return this.videoTexture
    }

    private ensureFrameBuffer(): ArrayBuffer | undefined {
        if (this.frameBuffer === undefined) {
            this.frameBuffer = new ArrayBuffer(this.width * this.height * 4)
        }
        return this.frameBuffer
    }

    private dispatchCallbacks(): void {
        const cb = this.callbacks
        if (cb === undefined) return

        const url = this.controller.currentUrl.value
        if (url !== this.prevUrl) {
            this.prevUrl = url
            cb.onUrlChanged?.(url)
        }

        const title = this.controller.title.value
        if (title !== this.prevTitle) {
            this.prevTitle = title
            cb.onTitleChanged?.(title)
        }

        const progress = this.controller.progress.value
        if (progress !== this.prevProgress) {
            this.prevProgress = progress
            cb.onProgressChanged?.(progress.toDouble())
        }

        const loading = this.controller.isLoading.value
        if (loading !== this.prevLoading) {
            this.prevLoading = loading
            if (loading) {
                cb.onPageStarted?.(url)
            } else {
                cb.onPageFinished?.(url)
            }
        }
    }
}

/**
 * An embedded browser view. Desktop: `ImageCore` fed by a `VideoTexture`
 * snapshot. Mobile: reserves layout space for a native browser overlay placed
 * by the platform backend (snapshot() returns 0, so no pixels flow through).
 */
@memo
export function WebView(
    controller?: WebViewController,
    style?: WebViewStyle,
    callbacks?: WebViewCallbacks,
    @memo content?: () => void
): void {
    const ctl = remember(() => controller ?? new WebViewController())
    const window = CurrentWindow()
    const app = AmbientContext()

    const host = rememberDisposable((): WebViewHost => {
        const fctx = getForeignContext()
        const w = window.width.value
        const h = window.height.value
        const width: int = w > 0 ? w : 800
        const height: int = h > 0 ? h : 600
        const hst = new WebViewHost(
            ctl, callbacks, width, height,
            window.directContext, window.peerPointer, window.framePointer,
            style?.initialUrl, style?.html, style?.baseUrl,
            style?.javascriptEnabled, style?.userAgent,
            fctx !== undefined ? fctx.environment : nullptr,
            fctx !== undefined ? fctx.appContext : nullptr, app.getDispatcher())
        hst.start()
        return hst
    }, (hst: WebViewHost | undefined): void => {
        if (hst !== undefined) hst.close()
    })

    Component(style) {
        UseBoxLayout()
        OnBoundsChange((event: ComponentBoundsChangedEvent) => {
            host.setBounds(
                event.globalX.toInt(), event.globalY.toInt(),
                event.width.toInt(), event.height.toInt())
        })
        OnPointerDown((event: PointerEvent) => {
            host.forwardPointer(0, event.x, event.y, event.button.valueOf())
        })
        OnPointerUp((event: PointerEvent) => {
            host.forwardPointer(1, event.x, event.y, event.button.valueOf())
        })
        OnPointerScroll((event: PointerEvent) => {
            host.scroll(event.x, event.y, event.deltaX, event.deltaY)
        })
        const painter = host.painterState.value
        if (painter !== undefined) {
            ImageCore(painter, {
                imageFit: ImageFit.Fill,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            } as ImageStyle) {
                content?.()
            }
        } else {
            // Mobile overlay path: no snapshot pixels, so reserve the layout box
            // only. The platform backend (Android WebView / OHOS ArkWeb / iOS
            // WKWebView) renders the browser as a native overlay; rendering an
            // ImageCore with an undefined painter here would throw on OHOS.
            content?.()
        }
    }
}
