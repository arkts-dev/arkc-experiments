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

import { MutableState, mutableState } from "arkui.incremental.runtime"
import { pointer, nullptr } from "@koalaui/interop"
import { WebView as WebViewNative } from "./generated"
import { WebScriptMessage } from "./types"

const NUL: string = String.fromCharCode(0)

/** A queued evaluateJavaScript call awaiting its result. */
interface PendingEval {
    script: string
    resolve: (result: string) => void
}

/**
 * Splits a native `"name\0body"` script message into its parts. Returns
 * `undefined` for an empty payload; a payload without a separator is treated
 * as a name-only message.
 */
export function parseScriptMessage(raw: string): WebScriptMessage | undefined {
    if (raw.length === 0) return undefined
    const sep = raw.indexOf(NUL)
    if (sep < 0) return { name: raw, body: "" }
    return { name: raw.substring(0, sep), body: raw.substring(sep + 1) }
}

/**
 * Controller for a single webview, exposing polled state as `MutableState` and
 * forwarding commands to the native handle. The handle is supplied by the host
 * (the `WebView` component) via `attach()`; until then every operation is a
 * safe no-op, so the controller can be driven purely in tests without a browser.
 */
export class WebViewController {
    readonly currentUrl: MutableState<string> = mutableState<string>("")
    readonly title: MutableState<string> = mutableState<string>("")
    readonly progress: MutableState<int> = mutableState<int>(0)
    readonly isLoading: MutableState<boolean> = mutableState<boolean>(false)
    readonly canGoBack: MutableState<boolean> = mutableState<boolean>(false)
    readonly canGoForward: MutableState<boolean> = mutableState<boolean>(false)

    private handle: pointer = nullptr
    private readonly scriptHandlers: Map<string, (message: WebScriptMessage) => void> = new Map<string, (message: WebScriptMessage) => void>()
    // Native `lastEval` holds a single staged result, so only one eval may be in
    // flight at a time; later scripts queue until the current one resolves.
    private evalQueue: Array<PendingEval> = []
    private evalInFlight: boolean = false
    private evalResolve: ((result: string) => void) | undefined = undefined

    attach(handle: pointer): void {
        this.detach()
        this.handle = handle
    }

    detach(): void {
        this.handle = nullptr
        this.evalQueue = []
        this.evalInFlight = false
        this.evalResolve = undefined
        this.currentUrl.value = ""
        this.title.value = ""
        this.progress.value = 0
        this.isLoading.value = false
        this.canGoBack.value = false
        this.canGoForward.value = false
    }

    loadUrl(url: string): void {
        const h = this.handle
        if (h === nullptr) return
        WebViewNative.loadUrl(h, url)
    }

    loadHtml(html: string, baseUrl?: string): void {
        const h = this.handle
        if (h === nullptr) return
        WebViewNative.loadHtml(h, html, baseUrl ?? "")
    }

    goBack(): void {
        const h = this.handle
        if (h !== nullptr) WebViewNative.goBack(h)
    }

    goForward(): void {
        const h = this.handle
        if (h !== nullptr) WebViewNative.goForward(h)
    }

    reload(): void {
        const h = this.handle
        if (h !== nullptr) WebViewNative.reload(h)
    }

    stopLoading(): void {
        const h = this.handle
        if (h !== nullptr) WebViewNative.stopLoading(h)
    }

    // Phase-1 stubs: JavaScript enablement and user agent are fixed at
    // create() time; live toggles land with the mobile backends.
    setJavaScriptEnabled(enabled: boolean): void {}

    setUserAgent(userAgent: string): void {}

    clearCache(): void {}

    addScriptMessageHandler(name: string, callback: (message: WebScriptMessage) => void): void {
        this.scriptHandlers.set(name, callback)
        const h = this.handle
        if (h !== nullptr) WebViewNative.registerScriptHandler(h, name)
    }

    removeScriptMessageHandler(name: string): void {
        this.scriptHandlers.delete(name)
        const h = this.handle
        if (h !== nullptr) WebViewNative.unregisterScriptHandler(h, name)
    }

    evaluateJavaScript(script: string): Promise<string> {
        const h = this.handle
        if (h === nullptr) return Promise.resolve("")
        return new Promise<string>((resolve) => {
            this.evalQueue.push({ script, resolve })
            this.pumpEval(h)
        })
    }

    /** Starts the next queued eval if none is in flight. */
    private pumpEval(h: pointer): void {
        if (this.evalInFlight) return
        const next = this.evalQueue.shift()
        if (next === undefined) return
        this.evalInFlight = true
        this.evalResolve = next.resolve
        WebViewNative.evaluateJavaScript(h, next.script)
    }

    /** Mirrors the polled native state into the MutableState fields and drains eval/script queues. */
    poll(): void {
        const h = this.handle
        if (h === nullptr) return

        const url = WebViewNative.getUrl(h)
        if (url.length > 0) this.currentUrl.value = url
        this.title.value = WebViewNative.getTitle(h)
        this.progress.value = WebViewNative.getProgress(h)
        this.isLoading.value = WebViewNative.isLoading(h) !== 0
        this.canGoBack.value = WebViewNative.canGoBack(h) !== 0
        this.canGoForward.value = WebViewNative.canGoForward(h) !== 0

        if (WebViewNative.hasEvalResult(h) !== 0) {
            const evalResult = WebViewNative.pollEvalResult(h)
            this.evalInFlight = false
            const resolve = this.evalResolve
            this.evalResolve = undefined
            if (resolve !== undefined) resolve(evalResult)
            this.pumpEval(h)
        }

        while (true) {
            const raw = WebViewNative.pollScriptMessage(h)
            if (raw.length === 0) break
            const msg = parseScriptMessage(raw)
            if (msg !== undefined) {
                const cb = this.scriptHandlers.get(msg.name)
                if (cb !== undefined) cb(msg)
            }
        }
    }
}
