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

import { WebSocketStream, encodeStringToDataBuffer } from "arktsx.http-client"
import { DirectBuffer, Dispatcher, PipeWaiter } from "arktsx.io"
import { OutI32 } from "arktsx.utils"
import { CdpMessageFramer } from "./framing"

// A Chrome DevTools Protocol client over a WebSocket.
//
// Commands are correlated to responses by an incrementing `id`. Two flavors
// coexist: the original callback-based `request()` (callbacks receive the
// WHOLE response message — kept as-is for the webview consumer) and the
// Promise-based `call()` (resolves with the `result` object, rejects on CDP
// error responses and on timeout) used by the domain helpers.
//
// Events (frames without an `id`) fan out to per-method handlers registered
// via `on()`/`once()`, then reach the legacy single `setEventHandler` handler.
//
// The underlying WebSocketStream is a byte stream (no message boundaries), so
// `poll()` reassembles complete JSON messages with a CdpMessageFramer before
// dispatching. `pollLoop()` must be running for `call()`/`waitForEvent()` to
// make progress; it terminates cleanly when the stream closes, notifying
// `setDisconnectHandler` consumers.
//
// The typed `page*` / `input*` / `runtime*` / `emulation*` methods wrap the
// generic `send`/`request` so callers use explicit protocol commands instead of
// raw method strings.
export class CdpClient {
    private ws: WebSocketStream
    private nextId: int = 1
    private pending: Map<int, (result: jsonx.JsonElement | undefined) => void> = new Map<int, (result: jsonx.JsonElement | undefined) => void>()
    private pendingCalls: Map<int, CdpPendingCall> = new Map<int, CdpPendingCall>()
    private subscriptions: Map<string, Array<(event: jsonx.JsonElement) => void>> = new Map<string, Array<(event: jsonx.JsonElement) => void>>()
    private framer: CdpMessageFramer = new CdpMessageFramer()
    // 64 KiB matches what a single WebSocketStream.read() can deliver.
    private readBuffer: DirectBuffer = new DirectBuffer(64 * 1024)
    private eventHandler: ((event: jsonx.JsonElement) => void) | undefined = undefined
    private disconnectHandler: ((reason: string) => void) | undefined = undefined
    private closed: boolean = false
    private dispatcher: Dispatcher | undefined = undefined

    constructor(ws: WebSocketStream) {
        this.ws = ws
    }

    /** Register a handler for CDP events (frames without an `id`). */
    setEventHandler(handler: ((event: jsonx.JsonElement) => void) | undefined): void {
        this.eventHandler = handler
    }

    /** Register a one-time notification for when the stream/pump terminates. */
    setDisconnectHandler(handler: ((reason: string) => void) | undefined): void {
        this.disconnectHandler = handler
    }

    /**
     * Continuously drain responses/events. `poll()` suspends (via the underlying
     * WebSocket read) when no data is available, so this loop is event-driven —
     * it only does work when a frame actually arrives, rather than spinning.
     * On stream close (or any pump failure) it stops, rejects outstanding
     * `call()`s and fires the disconnect handler instead of throwing.
     */
    async pollLoop(): Promise<void> {
        while (!this.closed) {
            try {
                await this.poll()
            } catch (streamFailure) {
                // WebSocketStream.read() throws named errors on close
                // ("Close frame received", "Connection closed", "Not connected").
                this.closed = true
                this.rejectPendingCalls(`connection lost: ${streamFailure}`)
                const handler = this.disconnectHandler
                if (handler !== undefined) {
                    handler(`${streamFailure}`)
                }
                return
            }
        }
    }

    /** Fire-and-forget command: no response callback is registered. */
    send(method: string, params?: jsonx.JsonElement): void {
        this.request(method, params, undefined)
    }

    /** Send a command and invoke `callback` with the response object when it arrives. */
    request(method: string, params: jsonx.JsonElement | undefined, callback: ((result: jsonx.JsonElement | undefined) => void) | undefined): void {
        const id = this.allocateId()
        if (callback !== undefined) this.pending.set(id, callback)
        this.writeFrame(id, method, params)
    }

    /**
     * Send a command and resolve with its `result` object (an empty element
     * when the response carries none). Rejects with an Error carrying the CDP
     * error code/message on an error response, and on timeout when
     * `timeoutMs` > 0. Requires a running `pollLoop()`.
     */
    async call(method: string, params?: jsonx.JsonElement, timeoutMs?: int): Promise<jsonx.JsonElement> {
        return new Promise<jsonx.JsonElement>((resolve, reject) => {
            const id = this.allocateId()
            this.pendingCalls.set(id, new CdpPendingCall(method, resolve, reject))
            this.writeFrame(id, method, params)
            if (timeoutMs !== undefined && timeoutMs > 0) {
                this.delay(timeoutMs).then(() => {
                    const timedOut = this.pendingCalls.get(id)
                    if (timedOut !== undefined) {
                        this.pendingCalls.delete(id)
                        timedOut.reject(new Error(`CDP ${method} timed out after ${timeoutMs} ms`))
                    }
                })
            }
        })
    }

    /** Subscribe to an event by method name; the handler gets the whole event element. */
    on(method: string, handler: (event: jsonx.JsonElement) => void): void {
        const handlers = this.subscriptions.get(method)
        if (handlers === undefined) {
            this.subscriptions.set(method, [handler])
        } else {
            handlers.push(handler)
        }
    }

    /** Like `on()`, but the handler removes itself after its first invocation. */
    once(method: string, handler: (event: jsonx.JsonElement) => void): void {
        let fired = false
        // The handler lives in a box so the closure can reference (and
        // deregister) itself — a self-referencing initializer trips ESE0365.
        const box = new CdpHandlerBox()
        box.handler = (event: jsonx.JsonElement): void => {
            if (fired) return
            fired = true
            const registered = box.handler
            if (registered !== undefined) {
                this.off(method, registered)
            }
            handler(event)
        }
        const registered = box.handler
        if (registered !== undefined) {
            this.on(method, registered)
        }
    }

    /** Remove one handler (by reference) from a method, or all handlers for the method. */
    off(method: string, handler?: (event: jsonx.JsonElement) => void): void {
        if (handler === undefined) {
            this.subscriptions.delete(method)
            return
        }
        const handlers = this.subscriptions.get(method)
        if (handlers === undefined) return
        const index = handlers.indexOf(handler)
        if (index >= 0) {
            handlers.splice(index, 1)
        }
    }

    /** Resolve with the next `method` event, or reject after `timeoutMs`. */
    async waitForEvent(method: string, timeoutMs: int): Promise<jsonx.JsonElement> {
        return new Promise<jsonx.JsonElement>((resolve, reject) => {
            let settled = false
            const box = new CdpHandlerBox()
            box.handler = (event: jsonx.JsonElement): void => {
                if (settled) return
                settled = true
                const registered = box.handler
                if (registered !== undefined) {
                    this.off(method, registered)
                }
                resolve(event)
            }
            const registered = box.handler
            if (registered !== undefined) {
                this.on(method, registered)
            }
            this.delay(timeoutMs).then(() => {
                if (settled) return
                settled = true
                const currentHandler = box.handler
                if (currentHandler !== undefined) {
                    this.off(method, currentHandler)
                }
                reject(new Error(`timed out after ${timeoutMs} ms waiting for ${method}`))
            })
        })
    }

    /** Async wait on the client's dispatcher (no busy-waiting, no stdlib setTimeout). */
    async delay(ms: int): Promise<void> {
        await this.getDispatcher().delay(ms)
    }

    /** Drain one complete CDP message (response or event) and dispatch it. */
    async poll(): Promise<void> {
        while (!this.closed) {
            const buffered = this.framer.nextMessage()
            if (buffered !== undefined) {
                this.dispatch(JSON.parseJsonElement(buffered))
                return
            }
            const readCount = await this.ws.read(this.readBuffer, 0)
            if (readCount <= 0) return
            this.framer.append(this.readBuffer, 0, readCount)
        }
    }

    /** Drop outstanding callbacks, reject pending calls and close the underlying WebSocket. */
    async close(): Promise<void> {
        this.closed = true
        this.pending.clear()
        this.rejectPendingCalls("connection closed")
        this.framer.reset()
        const dispatcher = this.dispatcher
        this.dispatcher = undefined
        dispatcher?.shutdown()
        await this.ws.close()
    }

    private allocateId(): int {
        const id = this.nextId
        this.nextId++
        return id
    }

    private writeFrame(id: int, method: string, params: jsonx.JsonElement | undefined): void {
        const cmd = new jsonx.JsonElement()
        cmd.setElement("id", jsonx.JsonElement.createInteger(id))
        cmd.setElement("method", jsonx.JsonElement.createString(method))
        if (params !== undefined) cmd.setElement("params", params)
        const json = JSON.stringifyJsonElement(cmd)
        const buf = encodeStringToDataBuffer(json)
        this.ws.writeText(buf, 0, buf.length())
    }

    // Route one decoded message: responses by id (legacy callback first, then
    // pending call), events to per-method subscribers then the legacy handler.
    private dispatch(message: jsonx.JsonElement): void {
        const idElement = message.tryGetElement("id")
        if (idElement !== undefined) {
            const id = Double.toInt(idElement.asDouble())
            const callback = this.pending.get(id)
            if (callback !== undefined) {
                this.pending.delete(id)
                // Legacy contract: the callback receives the WHOLE response
                // message (consumers unwrap `.result` themselves).
                callback(message)
                return
            }
            const pendingCall = this.pendingCalls.get(id)
            if (pendingCall !== undefined) {
                this.pendingCalls.delete(id)
                const failure = message.tryGetElement("error")
                if (failure !== undefined) {
                    pendingCall.reject(new Error(`CDP ${pendingCall.method} failed: ${failure.tryGetInteger("code", -1)} ${failure.tryGetString("message", "unknown error")}`))
                } else {
                    const result = message.tryGetElement("result")
                    pendingCall.resolve(result !== undefined ? result : new jsonx.JsonElement())
                }
            }
            return
        }
        const methodElement = message.tryGetElement("method")
        if (methodElement !== undefined) {
            const method = methodElement.asString()
            const handlers = this.subscriptions.get(method)
            if (handlers !== undefined) {
                // Iterate a copy: a handler may call once()/off() mid-dispatch.
                const snapshot = new Array<(event: jsonx.JsonElement) => void>()
                for (const handler of handlers) {
                    snapshot.push(handler)
                }
                for (const handler of snapshot) {
                    try {
                        handler(message)
                    } catch (handlerFailure) {
                        // One bad subscriber must not kill the pump.
                        console.error(`CdpClient: ${method} handler threw: ${handlerFailure}`)
                    }
                }
            }
        }
        const handler = this.eventHandler
        if (handler !== undefined) handler(message)
    }

    private rejectPendingCalls(reason: string): void {
        const ids = new Array<int>()
        for (const entry of this.pendingCalls) {
            ids.push(entry[0])
        }
        for (const id of ids) {
            const pendingCall = this.pendingCalls.get(id)
            if (pendingCall !== undefined) {
                this.pendingCalls.delete(id)
                pendingCall.reject(new Error(`CDP ${pendingCall.method}: ${reason}`))
            }
        }
    }

    private getDispatcher(): Dispatcher {
        const existing = this.dispatcher
        if (existing !== undefined) return existing
        const waiter = PipeWaiter.create()
        if (waiter === undefined) {
            throw new Error("failed to create CdpClient delay dispatcher")
        }
        const dispatcher = new Dispatcher(waiter, undefined, undefined)
        this.dispatcher = dispatcher
        return dispatcher
    }

    // --- Page domain ---

    /** Enable the Page domain so events (e.g. Page.loadEventFired) are emitted. */
    pageEnable(): void {
        this.send("Page.enable", undefined)
    }

    pageNavigate(url: string): void {
        const params = new jsonx.JsonElement()
        params.setElement("url", jsonx.JsonElement.createString(url))
        this.send("Page.navigate", params)
    }

    /** Capture a screenshot; callback receives the raw response (result.data = base64 PNG). */
    pageCaptureScreenshot(callback: (result: jsonx.JsonElement | undefined) => void): void {
        const params = new jsonx.JsonElement()
        params.setElement("format", jsonx.JsonElement.createString("png"))
        this.request("Page.captureScreenshot", params, callback)
    }

    // --- Input domain ---

    inputDispatchMouseEvent(type: string, x: int, y: int, button?: string, clickCount?: int, deltaX?: int, deltaY?: int): void {
        const params = new jsonx.JsonElement()
        params.setElement("type", jsonx.JsonElement.createString(type))
        params.setElement("x", jsonx.JsonElement.createInteger(x))
        params.setElement("y", jsonx.JsonElement.createInteger(y))
        if (button !== undefined) params.setElement("button", jsonx.JsonElement.createString(button))
        if (clickCount !== undefined) params.setElement("clickCount", jsonx.JsonElement.createInteger(clickCount))
        if (deltaX !== undefined) params.setElement("deltaX", jsonx.JsonElement.createInteger(deltaX))
        if (deltaY !== undefined) params.setElement("deltaY", jsonx.JsonElement.createInteger(deltaY))
        params.setElement("pointerType", jsonx.JsonElement.createString("mouse"))
        this.send("Input.dispatchMouseEvent", params)
    }

    /** Synthesize a scroll gesture. Positive yDistance scrolls up (CDP convention). */
    inputSynthesizeScrollGesture(x: int, y: int, xDistance: int, yDistance: int, callback?: (result: jsonx.JsonElement | undefined) => void): void {
        const params = new jsonx.JsonElement()
        params.setElement("x", jsonx.JsonElement.createInteger(x))
        params.setElement("y", jsonx.JsonElement.createInteger(y))
        params.setElement("xDistance", jsonx.JsonElement.createInteger(xDistance))
        params.setElement("yDistance", jsonx.JsonElement.createInteger(yDistance))
        this.request("Input.synthesizeScrollGesture", params, callback)
    }

    // --- Runtime domain ---

    runtimeEvaluate(expression: string, callback: (result: jsonx.JsonElement | undefined) => void): void {
        const params = new jsonx.JsonElement()
        params.setElement("expression", jsonx.JsonElement.createString(expression))
        params.setElement("returnByValue", jsonx.JsonElement.createBoolean(true))
        this.request("Runtime.evaluate", params, callback)
    }

    // --- Emulation domain ---

    emulationSetDeviceMetricsOverride(width: int, height: int, deviceScaleFactor: int): void {
        const params = new jsonx.JsonElement()
        params.setElement("width", jsonx.JsonElement.createInteger(width))
        params.setElement("height", jsonx.JsonElement.createInteger(height))
        params.setElement("deviceScaleFactor", jsonx.JsonElement.createInteger(deviceScaleFactor))
        params.setElement("mobile", jsonx.JsonElement.createBoolean(false))
        this.send("Emulation.setDeviceMetricsOverride", params)
    }
}

/** Bookkeeping for one outstanding Promise-based `call()`. */
class CdpPendingCall {
    readonly method: string
    readonly resolve: (result: jsonx.JsonElement) => void
    readonly reject: (failure: Error) => void

    constructor(method: string, resolve: (result: jsonx.JsonElement) => void, reject: (failure: Error) => void) {
        this.method = method
        this.resolve = resolve
        this.reject = reject
    }
}

/** Holds a handler so a closure can reference and deregister itself. */
class CdpHandlerBox {
    handler: ((event: jsonx.JsonElement) => void) | undefined = undefined
}
