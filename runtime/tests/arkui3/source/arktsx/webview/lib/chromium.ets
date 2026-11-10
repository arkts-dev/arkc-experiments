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

import { DirectBuffer, base64DecodeToBuffer, Dispatcher, PipeWaiter } from "arktsx.io"
import { Image, Data, getTimestamp } from "arktsx.graphics"
import { scheduleCallback } from "arkui.incremental.runtime"
import { CdpClient, CdpBrowser } from "arktsx.cdp"

// A headless-Chromium webview driven over the Chrome DevTools Protocol.
//
// The chromium process itself is shared across all webviews via CdpBrowser
// (one browser, many tabs). This class owns a single tab and speaks CDP over
// its per-tab WebSocket using the typed methods on CdpClient.

export class ChromiumWebView {
    private cdp: CdpClient | undefined = undefined
    private pendingScrollX: int = 0
    private pendingScrollY: int = 0
    private lastScrollTs: long = 0
    private scrollX: int = 0
    private scrollY: int = 0
    private screenshotCallback: ((image: Image | undefined) => void) | undefined = undefined
    private captureTimer: int = -1
    private dispatcher: Dispatcher | undefined = undefined

    async start(url: string, width: int, height: int): Promise<void> {
        this.cdp = await CdpBrowser.get().newTab(url, width, height)
        this.cdp?.pageEnable()
        this.resize(width, height)
        this.cdp?.pageNavigate(url)
        // Event-driven drain: pollLoop suspends until a frame arrives, so it
        // doesn't spin. Fire-and-forget; close() stops it via the ws close.
        this.cdp?.pollLoop()
        // Fallback refresh at 1/s so a page that changes without input still
        // updates.
        this.scheduleCapture()
    }

    /** Where decoded screenshot images are delivered (set by the host view). */
    setScreenshotCallback(callback: (image: Image | undefined) => void): void {
        this.screenshotCallback = callback
    }

    /** Capture a screenshot and deliver it via screenshotCallback (no-op if none set). */
    captureNow(): void {
        const cb = this.screenshotCallback
        if (cb === undefined) return
        this.requestScreenshot(cb)
    }

    private getDispatcher(): Dispatcher {
        const existing = this.dispatcher
        if (existing !== undefined) return existing
        const waiter = PipeWaiter.create()
        if (waiter === undefined) {
            throw new Error("failed to create webview dispatcher")
        }
        const dispatcher = new Dispatcher(waiter, undefined, undefined)
        this.dispatcher = dispatcher
        return dispatcher
    }

    private scheduleCapture(): void {
        if (this.captureTimer >= 0) return
        const dispatcher = this.getDispatcher()
        this.captureTimer = dispatcher.setTimeout(() => {
            this.captureTimer = -1
            // Hop to the UI thread before touching painterState (via the host's
            // screenshot callback).
            scheduleCallback(() => {
                if (this.cdp !== undefined) {
                    this.captureNow()
                    this.scheduleCapture()
                }
            })
        }, 1000)
    }

    /** Update the viewport size without reloading (keeps the snapshot 1:1 with the component). */
    resize(width: int, height: int): void {
        this.cdp?.emulationSetDeviceMetricsOverride(width, height, 1)
    }

    navigate(url: string, width: int, height: int): void {
        this.resize(width, height)
        this.cdp?.pageNavigate(url)
    }

    /** Request a screenshot; callback fires on a later poll() with the decoded image. */
    requestScreenshot(callback: (image: Image | undefined) => void): void {
        this.cdp?.pageCaptureScreenshot((result: jsonx.JsonElement | undefined) => {
            if (result === undefined) { callback(undefined); return }
            const data = result.tryGetElement("result")?.tryGetElement("data")
            if (data === undefined) { callback(undefined); return }
            const png = base64DecodeToBuffer(data.asString()) as DirectBuffer
            const skiaData = Data.makeWithoutCopy(png.address(), png.length())
            callback(Image.makeFromEncodedData(skiaData))
        })
    }

    evaluate(expression: string, callback: (value: string) => void): void {
        this.cdp?.runtimeEvaluate(expression, (result: jsonx.JsonElement | undefined) => {
            const value = result?.tryGetElement("result")?.tryGetElement("result")?.tryGetElement("value")
            callback(value !== undefined ? value.asString() : "")
        })
    }

    /** Forward a pointer event (0=press 1=release 2=move) into the page. */
    pointer(type: int, x: int, y: int, button: int): void {
        const btn = button === 2 ? "right" : (button === 3 ? "middle" : "left")
        if (type === 0) {
            // Press: move to the point first, then press.
            this.cdp?.inputDispatchMouseEvent("mouseMoved", x, y)
            this.cdp?.inputDispatchMouseEvent("mousePressed", x, y, btn, 1)
        } else if (type === 1) {
            this.cdp?.inputDispatchMouseEvent("mouseReleased", x, y, btn, 1)
        } else {
            this.cdp?.inputDispatchMouseEvent("mouseMoved", x, y)
        }
    }

    /** Scroll the page by a wheel delta at the given pointer position. */
    scroll(x: int, y: int, deltaX: int, deltaY: int): void {
        // A wheel motion fires many small deltas; accumulate them and send one
        // scroll per debounce window. Scroll the actual scrollable ancestor of
        // the element under the pointer (window.scrollBy is a no-op on pages
        // with a custom scroll container). DOM scrollBy: positive y = scroll
        // down, matching PointerEvent.deltaY.
        this.pendingScrollX += deltaX
        this.pendingScrollY += deltaY
        this.scrollX = x
        this.scrollY = y
        const now = getTimestamp()
        if (now - this.lastScrollTs < 80) return
        this.lastScrollTs = now
        // The GLFW wheel delta is yoffset*100; remote-desktop input reports a
        // much larger yoffset than a local mouse, so a flick otherwise jumps to
        // the end of the page. Scale down ~3x to a reasonable per-notch amount.
        const sx = this.pendingScrollX / 3
        const sy = this.pendingScrollY / 3
        this.pendingScrollX = 0
        this.pendingScrollY = 0
        const js = `(function(){var e=document.elementFromPoint(${this.scrollX},${this.scrollY});while(e){var o=getComputedStyle(e).overflowY;if((o==='auto'||o==='scroll')&&(e.scrollHeight>e.clientHeight||e.scrollWidth>e.clientWidth)){e.scrollBy(${sx},${sy});return;}e=e.parentElement;}var s=document.scrollingElement;if(s)s.scrollBy(${sx},${sy});})()`
        this.cdp?.runtimeEvaluate(js, (_result: jsonx.JsonElement | undefined) => {})
    }

    /** Drain one CDP response and dispatch to the matching callback. */
    async poll(): Promise<void> {
        await this.cdp?.poll()
    }

    async close(): Promise<void> {
        if (this.captureTimer >= 0) {
            this.getDispatcher().clearTimeout(this.captureTimer)
            this.captureTimer = -1
        }
        await this.cdp?.close()
        this.cdp = undefined
    }
}
