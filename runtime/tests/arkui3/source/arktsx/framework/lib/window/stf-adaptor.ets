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

import { HttpClientInterface, WebSocketStreamInterface } from "arktsx.http-client"
import { DirectBuffer, StringWriter, StringReader, JsonAccumulatingReader, Dispatcher, Process } from "arktsx.io"
import { getTimestamp, FrameData, Key, KeyboardModifiers, keyToPlatformCode } from "arktsx.graphics"

import type { ApplicationControl } from "./application"

/**
 * STF connection state machine.
 */
export enum STFState {
    NotInitialized,
    Connecting,
    Connected,
    Running,
    Closed,
    Error,
}

/**
 * STF connection configuration.
 */
export interface STFConfig {
    name: string
    host: string
    port: number
    // @SuppressWarnings("optional-interface-property")
    authKey?: string
}

/**
 * Handler interface for STF adaptor to access application control and dispatcher.
 */
export interface STFCommandHandler {
    getApplicationControl(): ApplicationControl
    getDispatcher(): Dispatcher
}

/**
 * Parse STF_PROXY environment variable format: name@host:port[?key=secret]
 */
export function parseStfProxyString(proxyEnv: string): STFConfig | undefined {
    const atIndex = proxyEnv.indexOf('@')
    if (atIndex < 0) {
        return undefined
    }
    const name = proxyEnv.substring(0, atIndex)
    let rest = proxyEnv.substring(atIndex + 1)

    let authKey: string | undefined = undefined
    const queryIndex = rest.indexOf('?')
    if (queryIndex >= 0) {
        const queryString = rest.substring(queryIndex + 1)
        rest = rest.substring(0, queryIndex)
        const params = queryString.split('&')
        for (const param of params) {
            const eqIndex = param.indexOf('=')
            if (eqIndex >= 0) {
                const key = param.substring(0, eqIndex)
                const value = param.substring(eqIndex + 1)
                if (key === 'key' || key === 'auth' || key === 'token') {
                    authKey = value
                }
            }
        }
    }

    const colonIndex = rest.lastIndexOf(':')
    if (colonIndex < 0) {
        return undefined
    }
    const host = rest.substring(0, colonIndex)
    const port = parseInt(rest.substring(colonIndex + 1))

    if (name.length === 0 || host.length === 0 || isNaN(port)) {
        return undefined
    }

    const config: STFConfig = { name, host, port }
    if (authKey !== undefined) {
        config.authKey = authKey
    }
    return config
}

/**
 * Get STF_PROXY environment variable value.
 * Returns the raw string value of STF_PROXY, or undefined if not set or empty.
 */
export function getStfProxyEnv(): string | undefined {
    const proxyEnv = Process.current().getEnv("STF_PROXY")
    if (proxyEnv.length === 0) {
        return undefined
    }
    return proxyEnv
}

// --- jsonx helpers ---

function jsonStr(value: string): jsonx.JsonElement {
    return jsonx.JsonElement.createString(value)
}

function jsonBool(value: boolean): jsonx.JsonElement {
    return jsonx.JsonElement.createBoolean(value)
}

function jsonInt(value: int): jsonx.JsonElement {
    return jsonx.JsonElement.createInteger(value)
}

// Cached constants to avoid per-call allocation
const TYPE_RESPONSE = jsonStr("stf.response")
const TYPE_BINARY_HEADER = jsonStr("stf.binary.header")
const TRUE_ELEM = jsonBool(true)
const FALSE_ELEM = jsonBool(false)

/**
 * STFAdaptor - client-side adaptor for STF-like protocol.
 *
 * Connects to the grasp server's /stf WebSocket endpoint, registers as an STF device,
 * and executes received commands via ApplicationControl.
 *
 * Protocol (text frames):
 *   Register:    {"type":"stf.register","name":"device-name"}
 *   Registered:  {"type":"stf.registered","deviceId":"...","name":"...","status":"ready"}
 *   Command:     {"type":"stf.command","id":"cmd_123","action":"click","params":{"x":100,"y":200}}
 *   Response:    {"type":"stf.response","id":"cmd_123","success":true,"data":{...}}
 *
 * Screenshot uses binary frames:
 *   Text:        {"type":"stf.binary.header","id":"cmd_123","format":"jpeg","length":12345}
 *   Binary:      <raw image bytes>
 */
export class STFAdaptor {
    private state: STFState = STFState.NotInitialized

    private config?: STFConfig
    private readonly httpClient: HttpClientInterface

    private wsStream: WebSocketStreamInterface | undefined = undefined
    private stringWriter: StringWriter | undefined = undefined
    private jsonReader: JsonAccumulatingReader | undefined = undefined
    private readonly commandHandler: STFCommandHandler
    private deviceId?: string
    private reconnectAttempts: int = 0
    private static readonly MAX_RECONNECT_ATTEMPTS: int = 20
    private static readonly BASE_RECONNECT_DELAY_MS: int = 1000
    private static readonly MAX_RECONNECT_DELAY_MS: int = 30000
    private reconnectTimer: int | undefined = undefined
    private keepaliveTimer: int | undefined = undefined
    private static readonly KEEPALIVE_INTERVAL_MS: int = 30000

    // Cached objects to minimize per-frame allocation
    private cachedHeader: jsonx.JsonElement = new jsonx.JsonElement()
    private screenshotBuffer: DirectBuffer | undefined = undefined
    private screenshotBufferSize: int = 0
    private static readonly INITIAL_SCREENSHOT_BUFFER_SIZE: int = 512 * 1024
    private lastScreenshotFormat: string = ""
    private lastScreenshotQuality: int = 0
    private frameVersion: int = 0
    // Buffer pool to avoid races between encode and async send
    private bufferPool: DirectBuffer[] = []
    private static readonly BUFFER_POOL_SIZE: int = 4

    constructor(commandHandler: STFCommandHandler, stfUrlString: string, httpClient: HttpClientInterface) {
        this.commandHandler = commandHandler
        this.httpClient = httpClient
        this.config = parseStfProxyString(stfUrlString)
    }

    private async sendString(data: string): Promise<void> {
        if (this.stringWriter === undefined) {
            return
        }
        await this.stringWriter!.write(data)
    }

    private async sendJson(element: jsonx.JsonElement): Promise<void> {
        await this.sendString(JSON.stringifyJsonElement(element))
    }

    private canReconnect(): boolean {
        return this.state === STFState.NotInitialized ||
               this.state === STFState.Closed ||
               this.state === STFState.Error
    }

    private cleanupResources(): void {
        this.cancelReconnectionTimer()
        this.stopKeepalive()

        if (this.jsonReader !== undefined) {
            this.jsonReader!.close()
            this.jsonReader = undefined
        }
        if (this.stringWriter !== undefined) {
            this.stringWriter!.close()
            this.stringWriter = undefined
        }
        const stream = this.wsStream
        if (stream !== undefined) {
            stream.close()
            this.wsStream = undefined
        }
        if (this.screenshotBuffer !== undefined) {
            this.screenshotBuffer!.close()
            this.screenshotBuffer = undefined
            this.screenshotBufferSize = 0
        }
    }

    private scheduleReconnection(): void {
        this.cancelReconnectionTimer()

        if (this.reconnectAttempts >= STFAdaptor.MAX_RECONNECT_ATTEMPTS) {
            console.log("[STF] Max reconnection attempts reached (" + this.reconnectAttempts + ")")
            return
        }

        this.reconnectAttempts++
        const delay = Double.toInt(Math.min(
            STFAdaptor.BASE_RECONNECT_DELAY_MS * Math.pow(2, this.reconnectAttempts - 1),
            STFAdaptor.MAX_RECONNECT_DELAY_MS
        ))
        console.log("[STF] Scheduling reconnection attempt " + this.reconnectAttempts + " in " + delay + "ms")

        const dispatcher = this.getDispatcher()
        this.reconnectTimer = dispatcher.setTimeout(() => {
            this.reconnectTimer = undefined
            if (this.canReconnect()) {
                console.log("[STF] Attempting reconnection #" + this.reconnectAttempts + "...")
                this.connect().catch((e: Error) => {
                    console.log("[STF] Reconnection failed: " + e.message)
                })
            }
        }, delay)
    }

    private cancelReconnectionTimer(): void {
        if (this.reconnectTimer !== undefined) {
            const dispatcher = this.getDispatcher()
            dispatcher.clearTimeout(this.reconnectTimer!)
            this.reconnectTimer = undefined
        }
    }

    private startKeepalive(): void {
        this.stopKeepalive()
        const dispatcher = this.getDispatcher()
        this.keepaliveTimer = dispatcher.setInterval(() => {
            if (this.state === STFState.Running && this.stringWriter !== undefined) {
                this.sendString('{"type":"keepalive"}')
            }
        }, STFAdaptor.KEEPALIVE_INTERVAL_MS)
    }

    private stopKeepalive(): void {
        if (this.keepaliveTimer !== undefined) {
            const dispatcher = this.getDispatcher()
            dispatcher.clearInterval(this.keepaliveTimer!)
            this.keepaliveTimer = undefined
        }
    }

    private getDispatcher(): Dispatcher {
        return this.commandHandler.getDispatcher()
    }

    private transitionTo(newState: STFState, reason: string): void {
        const oldState = this.state
        this.state = newState
        console.log("[STF] State: " + this.stateName(oldState) + " -> " + this.stateName(newState) + " (" + reason + ")")
    }

    private stateName(s: STFState): string {
        switch (s) {
            case STFState.NotInitialized: return "NotInitialized"
            case STFState.Connecting: return "Connecting"
            case STFState.Connected: return "Connected"
            case STFState.Running: return "Running"
            case STFState.Closed: return "Closed"
            case STFState.Error: return "Error"
            default: return "Unknown"
        }
    }

    isRunning(): boolean {
        return this.state === STFState.Running
    }

    connect(): Promise<void> {
        if (this.config === undefined) {
            return Promise.resolve()
        }

        if (!this.canReconnect()) {
            return Promise.resolve()
        }

        this.transitionTo(STFState.Connecting, "initiated by connect()")

        return new Promise<void>((resolve, reject) => {
            const dispatcher = this.getDispatcher()
            dispatcher.setTimeoutAsync(async () => {
                try {
                    resolve(undefined)
                    await this.connectWebSocket()
                } catch (e) {
                    this.transitionTo(STFState.Error, "connection failed: " + e)
                    reject(e)
                }
                return Promise.resolve()
            }, 5)
        })
    }

    private async connectWebSocket(): Promise<void> {
        const url = "ws://" + this.config!.host + ":" + this.config!.port + "/stf"

        let headers: string[] | undefined = undefined
        const authKey = this.config!.authKey
        if (authKey !== undefined && authKey.length > 0) {
            headers = ["Authorization: Bearer " + authKey]
        }

        try {
            this.wsStream = await this.httpClient.WebSocket(url, undefined, headers)
            if (this.stringWriter !== undefined) {
                this.stringWriter!.close()
            }
            this.stringWriter = new StringWriter(this.wsStream!)

            const stringReader = new StringReader(this.wsStream!)
            this.jsonReader = new JsonAccumulatingReader(stringReader)

            this.transitionTo(STFState.Connected, "STF WebSocket connected")

            this.reconnectAttempts = 0
            await this.register()

            this.transitionTo(STFState.Running, "STF registration complete")
            this.startKeepalive()
            this.messageLoop().then(() => {
                this.transitionTo(STFState.Closed, "message loop ended")
                this.cleanupResources()
                this.scheduleReconnection()
            }).catch((e: Error) => {
                this.transitionTo(STFState.Error, "message loop error: " + e.message)
                this.cleanupResources()
                this.scheduleReconnection()
            })
        } catch (e) {
            console.log("[STF] WebSocket connection failed: " + e)
            this.transitionTo(STFState.Error, "connection failed: " + e)
            this.scheduleReconnection()
            throw e
        }
    }

    private async register(): Promise<void> {
        const msg = new jsonx.JsonElement()
        msg.setElement("type", jsonStr("stf.register"))
        msg.setElement("name", jsonStr(this.config!.name))
        await this.sendJson(msg)
    }

    private async messageLoop(): Promise<void> {
        while (this.state === STFState.Running) {
            const reader = this.jsonReader
            if (reader === undefined) {
                break
            }

            try {
                const element = await reader.read()
                if (element === undefined) {
                    break
                }
                this.handleMessage(element)
            } catch (e) {
                if (this.state === STFState.Running) {
                    console.log("[STF] WebSocket error in message loop: " + e)
                    this.transitionTo(STFState.Error, "WebSocket error: " + e)
                    this.cleanupResources()
                    this.scheduleReconnection()
                    throw e
                }
                break
            }
        }
    }

    private handleMessage(rootElement: jsonx.JsonElement): void {
        if (this.handleRegistrationAck(rootElement)) {
            return
        }

        // Ignore keepalive acknowledgments
        const typeElem = rootElement.tryGetElement("type")
        if (typeElem !== undefined && typeElem.jsonType === jsonx.JsonType.JsonString && typeElem.asString() === "keepalive_ack") {
            return
        }

        if (this.state === STFState.Running) {
            this.handleStfCommand(rootElement)
        }
    }

    private handleRegistrationAck(rootElement: jsonx.JsonElement): boolean {
        const typeElem = rootElement.tryGetElement("type")
        if (typeElem === undefined || typeElem.jsonType !== jsonx.JsonType.JsonString) {
            return false
        }
        if (typeElem.asString() !== "stf.registered") {
            return false
        }

        const deviceIdElem = rootElement.tryGetElement("deviceId")
        if (deviceIdElem !== undefined && deviceIdElem.jsonType === jsonx.JsonType.JsonString) {
            this.deviceId = deviceIdElem.asString()
            console.log("[STF] Assigned deviceId: " + this.deviceId)
        }

        const nameElem = rootElement.tryGetElement("name")
        if (nameElem !== undefined && nameElem.jsonType === jsonx.JsonType.JsonString) {
            console.log("[STF] Registered as: " + nameElem.asString())
        }

        return true
    }

    private handleStfCommand(rootElement: jsonx.JsonElement): void {
        const typeElem = rootElement.tryGetElement("type")
        if (typeElem === undefined || typeElem.jsonType !== jsonx.JsonType.JsonString) {
            return
        }
        if (typeElem.asString() !== "stf.command") {
            return
        }

        const idElem = rootElement.tryGetElement("id")
        const actionElem = rootElement.tryGetElement("action")
        const actionName = actionElem !== undefined ? actionElem.asString() : "unknown"
        if (actionName !== "screenshot") {
            console.log("[STF] Received command: " + actionName)
        }
        const paramsElem = rootElement.tryGetElement("params")

        if (idElem === undefined || actionElem === undefined) {
            return
        }

        const id = idElem.asString()
        const action = actionElem.asString()

        this.executeStfCommandAsync(action, paramsElem, id)
    }

    // --- Response helpers ---

    private buildResponse(id: string, data: jsonx.JsonElement): jsonx.JsonElement {
        const response = new jsonx.JsonElement()
        response.setElement("type", TYPE_RESPONSE)
        response.setElement("id", jsonStr(id))
        response.setElement("success", TRUE_ELEM)
        response.setElement("data", data)
        return response
    }

    private async sendError(id: string, errorMsg: string): Promise<void> {
        const response = new jsonx.JsonElement()
        response.setElement("type", TYPE_RESPONSE)
        response.setElement("id", jsonStr(id))
        response.setElement("success", FALSE_ELEM)
        response.setElement("error", jsonStr(errorMsg))
        await this.sendJson(response)
    }

    // --- Command dispatch ---

    private async executeStfCommandAsync(action: string, params: jsonx.JsonElement | undefined, id: string): Promise<void> {
        try {
            if (action === "screenshot") {
                this.executeAndSendScreenshot(params, id)
            } else {
                const data = await this.executeStfCommand(action, params)
                await this.sendJson(this.buildResponse(id, data))
            }
        } catch (error) {
            await this.sendError(id, String(error))
        }
    }

    /**
     * Ensure screenshot buffer is allocated and large enough.
     * Grows the buffer if needed, never shrinks.
     */
    private ensureScreenshotBuffer(needed: int): void {
        if (this.screenshotBuffer === undefined || this.screenshotBufferSize < needed) {
            this.screenshotBuffer?.close()
            this.screenshotBufferSize = Double.toInt(Math.max(needed, STFAdaptor.INITIAL_SCREENSHOT_BUFFER_SIZE))
            this.screenshotBuffer = new DirectBuffer(this.screenshotBufferSize)
        }
    }

    private acquireBuffer(needed: int): DirectBuffer {
        // Try to reuse from pool
        for (let i = 0; i < this.bufferPool.length; i++) {
            const buf = this.bufferPool[i]
            if (buf.length() >= needed) {
                this.bufferPool.splice(i, 1)
                return buf
            }
        }
        return new DirectBuffer(needed > STFAdaptor.INITIAL_SCREENSHOT_BUFFER_SIZE ? needed : STFAdaptor.INITIAL_SCREENSHOT_BUFFER_SIZE)
    }

    private releaseBuffer(buf: DirectBuffer): void {
        if (this.bufferPool.length < STFAdaptor.BUFFER_POOL_SIZE) {
            this.bufferPool.push(buf)
        } else {
            buf.close()
        }
    }

    /**
     * Screenshot: callback-based — no Promise bridging.
     * getFrameDataThen fires on the main thread during prepareDraw().
     * Encoding and sending are scheduled on the Dispatcher via setTimeoutAsync.
     */
    private executeAndSendScreenshot(params: jsonx.JsonElement | undefined, id: string): void {
        const window = this.getParamInt(params, "window", 0)
        const format = this.getParamString(params, "format") ?? "png"
        const quality = this.getParamInt(params, "quality", 80)
        // Pixel multiplier for the encode. A viewer that scales the frame up —
        // a web preview filling a fullscreen surface — would otherwise upscale a
        // 1x capture and everything softens. Rasterizing at 2 costs ~2x the
        // bytes and keeps the frame sharp. Clamped: below 1 is meaningless and
        // above 4 the encode cost outgrows any display.
        const requestedScale = this.getParamInt(params, "scale", 1)
        const scale = requestedScale < 1 ? 1 : (requestedScale > 4 ? 4 : requestedScale)

        const appControl = this.commandHandler.getApplicationControl()
        const t0 = getTimestamp()

        appControl.getFrameDataThen((frameData: FrameData | undefined, _semantics: string | undefined) => {
            const t1 = getTimestamp()
            if (frameData === undefined) {
                this.getDispatcher().setTimeoutAsync(async () => {
                    await this.sendError(id, "No frame data available")
                }, 0)
                return
            }

            this.frameVersion++

            // Encode into the shared buffer. The buffer must hold the *encoded*
            // bytes, which grow with the pixel count, so scale the headroom too
            // (it only ever grows, so this settles after the first scaled frame).
            this.ensureScreenshotBuffer(STFAdaptor.INITIAL_SCREENSHOT_BUFFER_SIZE * scale * scale)
            let encodedSize: int
            try {
                if (format === "png") {
                    encodedSize = frameData.toPNGTo(this.screenshotBuffer!, scale.toFloat())
                } else {
                    encodedSize = frameData.toJPEGTo(this.screenshotBuffer!, quality, scale.toFloat())
                }
            } finally {
                // Dispose on the failure path too. A too-small buffer is the
                // realistic way the encode throws (the headroom is sized for
                // the scale, but the encoded size is content-dependent), and
                // this callback runs on the main thread *outside*
                // executeStfCommandAsync's try/catch — so a frame leaked here
                // is never reclaimed.
                frameData.dispose()
            }

            const t2 = getTimestamp()

            if (encodedSize === 0) {
                this.getDispatcher().setTimeoutAsync(async () => {
                    await this.sendError(id, "Empty frame data")
                }, 0)
                return
            }

            // Copy to a pool buffer so the shared buffer isn't clobbered by next frame
            const sendBuffer = this.acquireBuffer(encodedSize)
            sendBuffer.copyFrom(this.screenshotBuffer!, 0, 0, encodedSize)

            this.cachedHeader.setElement("type", TYPE_BINARY_HEADER)
            this.cachedHeader.setElement("id", jsonStr(id))
            this.cachedHeader.setElement("format", jsonStr(format === "png" ? "png" : "jpeg"))
            this.cachedHeader.setElement("length", jsonInt(encodedSize))
            this.cachedHeader.setElement("version", jsonInt(this.frameVersion))

            const ver = this.frameVersion
            this.getDispatcher().setTimeoutAsync(async () => {
                await this.sendJson(this.cachedHeader)
                await this.wsStream!.write(sendBuffer, 0, encodedSize)
                this.releaseBuffer(sendBuffer)
            }, 0)
        })
    }

    private async executeStfCommand(action: string, params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {
        switch (action) {
            case "click":
                return this.handleClick(params)
            case "touch.down":
                return this.handleTouchDown(params)
            case "touch.up":
                return this.handleTouchUp(params)
            case "touch.move":
                return this.handleTouchMove(params)
            case "touch.commit":
                return this.successResult()
            case "key.press":
                return this.handleKeyPress(params)
            case "key.event":
                return this.handleKeyEvent(params)
            case "type":
                return this.handleType(params)
            case "get_screen":
                return this.handleGetScreen(params)
            case "home":
                return this.handleHome()
            case "back":
                return this.handleBack()
            case "swipe":
                return this.handleSwipe(params)
            case "scroll":
                return this.handleScroll(params)
            default: {
                const result = new jsonx.JsonElement()
                result.setElement("error", jsonStr("Unknown STF action: " + action))
                return result
            }
        }
    }

    // --- Command handlers ---

    private successResult(): jsonx.JsonElement {
        const result = new jsonx.JsonElement()
        result.setElement("success", jsonBool(true))
        return result
    }

    private getParamInt(params: jsonx.JsonElement | undefined, name: string, defaultVal: int): int {
        if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
            return defaultVal
        }
        const elem = params.tryGetElement(name)
        if (elem === undefined) {
            return defaultVal
        }
        return Double.toInt(elem.asDouble())
    }

    private getParamString(params: jsonx.JsonElement | undefined, name: string): string | undefined {
        if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }
        const elem = params.tryGetElement(name)
        if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonString) {
            return undefined
        }
        return elem.asString()
    }

    private handleClick(params: jsonx.JsonElement | undefined): jsonx.JsonElement {
        const x = this.getParamInt(params, "x", 0)
        const y = this.getParamInt(params, "y", 0)
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectClick(x, y)
            const result = new jsonx.JsonElement()
            result.setElement("success", jsonBool(true))
            result.setElement("x", jsonInt(x))
            result.setElement("y", jsonInt(y))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private handleTouchDown(params: jsonx.JsonElement | undefined): jsonx.JsonElement {
        const x = this.getParamInt(params, "x", 0)
        const y = this.getParamInt(params, "y", 0)
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectPointer(x, y, 1)
            const result = new jsonx.JsonElement()
            result.setElement("success", jsonBool(true))
            result.setElement("x", jsonInt(x))
            result.setElement("y", jsonInt(y))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private handleTouchUp(params: jsonx.JsonElement | undefined): jsonx.JsonElement {
        const x = this.getParamInt(params, "x", 0)
        const y = this.getParamInt(params, "y", 0)
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectPointer(x, y, 0)
            const result = new jsonx.JsonElement()
            result.setElement("success", jsonBool(true))
            result.setElement("x", jsonInt(x))
            result.setElement("y", jsonInt(y))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private handleTouchMove(params: jsonx.JsonElement | undefined): jsonx.JsonElement {
        const x = this.getParamInt(params, "x", 0)
        const y = this.getParamInt(params, "y", 0)
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectMove(x, y)
            const result = new jsonx.JsonElement()
            result.setElement("success", jsonBool(true))
            result.setElement("x", jsonInt(x))
            result.setElement("y", jsonInt(y))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    /**
     * Press a key that is already a **platform** code.
     *
     * Deliberately not `ApplicationControl.pressKey`: that API runs the code
     * through a Key-enum→GLFW table with a `default: return key` fallback, so
     * feeding it an already-converted code converts it a second time. The
     * table's first entries collide with real GLFW codes — `'1'` (49) matches
     * its Escape rule, `'3'` (51) its Backspace rule — so digits 1–3 silently
     * arrived at the app as Escape/Tab/Backspace while 4–9 came through
     * correctly. `injectKey` takes a platform code and is what `pressKey`
     * ultimately calls, so going straight there keeps every key faithful.
     */
    private pressPlatformKey(appControl: ApplicationControl, platformCode: int, modifiers: int): void {
        const down = 1
        const up = 0
        const shift = KeyboardModifiers.Shift.value.toInt()
        const control = KeyboardModifiers.Control.value.toInt()
        const alt = KeyboardModifiers.Alt.value.toInt()
        const meta = KeyboardModifiers.Meta.value.toInt()
        if (modifiers !== 0) {
            if ((modifiers & shift) !== 0) appControl.injectKey(keyToPlatformCode(Key.LeftShift), 0, down)
            if ((modifiers & control) !== 0) appControl.injectKey(keyToPlatformCode(Key.LeftControl), 0, down)
            if ((modifiers & alt) !== 0) appControl.injectKey(keyToPlatformCode(Key.LeftAlt), 0, down)
            if ((modifiers & meta) !== 0) appControl.injectKey(keyToPlatformCode(Key.LeftMeta), 0, down)
        }
        appControl.injectKey(platformCode, modifiers, down)
        appControl.injectKey(platformCode, modifiers, up)
        if (modifiers !== 0) {
            if ((modifiers & shift) !== 0) appControl.injectKey(keyToPlatformCode(Key.LeftShift), 0, up)
            if ((modifiers & control) !== 0) appControl.injectKey(keyToPlatformCode(Key.LeftControl), 0, up)
            if ((modifiers & alt) !== 0) appControl.injectKey(keyToPlatformCode(Key.LeftAlt), 0, up)
            if ((modifiers & meta) !== 0) appControl.injectKey(keyToPlatformCode(Key.LeftMeta), 0, up)
        }
    }

    private handleKeyPress(params: jsonx.JsonElement | undefined): jsonx.JsonElement {
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            const keyName = this.getParamString(params, "key")
            if (keyName !== undefined) {
                const namedKey = this.resolveKeyName(keyName)
                if (namedKey !== undefined) {
                    const platformCode = keyToPlatformCode(namedKey)
                    console.log(`[STF] key_press: name=${keyName} keyEnum=${namedKey} platformCode=${platformCode}`)
                    this.pressPlatformKey(appControl, platformCode, this.getParamInt(params, "modifiers", 0))
                    const result = new jsonx.JsonElement()
                    result.setElement("success", jsonBool(true))
                    result.setElement("key", jsonStr(keyName))
                    return result
                }
            }
            const key = this.getParamInt(params, "key", 0)
            const modifiers = this.getParamInt(params, "modifiers", 0)
            this.pressPlatformKey(appControl, key, modifiers)
            const result = new jsonx.JsonElement()
            result.setElement("success", jsonBool(true))
            result.setElement("key", jsonInt(key))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private handleKeyEvent(params: jsonx.JsonElement | undefined): jsonx.JsonElement {
        const key = this.getParamInt(params, "key", 0)
        const pressed = this.getParamInt(params, "pressed", 1)
        const modifiers = this.getParamInt(params, "modifiers", 0)
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectKey(key, modifiers, pressed)
            const result = new jsonx.JsonElement()
            result.setElement("success", jsonBool(true))
            result.setElement("key", jsonInt(key))
            result.setElement("pressed", jsonInt(pressed))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private handleType(params: jsonx.JsonElement | undefined): jsonx.JsonElement {
        const text = this.getParamString(params, "text")
        if (text === undefined) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr("Missing text parameter"))
            return result
        }
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectText(text)
            const result = new jsonx.JsonElement()
            result.setElement("success", jsonBool(true))
            result.setElement("text", jsonStr(text))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private async handleGetScreen(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            const screenData = await appControl.getScreenSemantics(undefined, false)
            if (screenData !== undefined) {
                return JSON.parseJsonElement(screenData)
            }
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr("Screen semantics not available"))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private handleHome(): jsonx.JsonElement {
        try {
            const appControl = this.commandHandler.getApplicationControl()
            appControl.pressKey(36 /* KEY_HOME */, 0)
            return this.successResult()
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private handleBack(): jsonx.JsonElement {
        try {
            const appControl = this.commandHandler.getApplicationControl()
            appControl.pressKey(23 /* KEY_BACK */, 0)
            return this.successResult()
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private async handleSwipe(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {
        const x1 = this.getParamInt(params, "x1", 0)
        const y1 = this.getParamInt(params, "y1", 0)
        const x2 = this.getParamInt(params, "x2", 0)
        const y2 = this.getParamInt(params, "y2", 0)
        const duration = this.getParamInt(params, "duration", 300)
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            await appControl.injectSwipe(x1, y1, x2, y2, duration)
            const result = new jsonx.JsonElement()
            result.setElement("success", jsonBool(true))
            result.setElement("x1", jsonInt(x1))
            result.setElement("y1", jsonInt(y1))
            result.setElement("x2", jsonInt(x2))
            result.setElement("y2", jsonInt(y2))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private handleScroll(params: jsonx.JsonElement | undefined): jsonx.JsonElement {
        const x = this.getParamInt(params, "x", 0)
        const y = this.getParamInt(params, "y", 0)
        const deltaX = this.getParamInt(params, "deltaX", 0)
        const deltaY = this.getParamInt(params, "deltaY", 0)
        const window = this.getParamInt(params, "window", 0)
        try {
            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectScroll(x, y, deltaX, deltaY)
            const result = new jsonx.JsonElement()
            result.setElement("success", jsonBool(true))
            result.setElement("x", jsonInt(x))
            result.setElement("y", jsonInt(y))
            result.setElement("deltaX", jsonInt(deltaX))
            result.setElement("deltaY", jsonInt(deltaY))
            return result
        } catch (e) {
            const result = new jsonx.JsonElement()
            result.setElement("error", jsonStr(String(e)))
            return result
        }
    }

    private resolveKeyName(name: string): int | undefined {
        switch (name) {
            case "home": return Key.Home
            case "back": return 23 // Android BACK
            case "enter": return Key.Enter
            case "escape": return Key.Escape
            case "tab": return Key.Tab
            case "backspace": return Key.Backspace
            case "delete": return Key.Delete
            case "left": return Key.Left
            case "right": return Key.Right
            case "up": return Key.Up
            case "down": return Key.Down
            case "space": return Key.Space
            case "end": return Key.End
            case "pageup": return Key.PageUp
            case "pagedown": return Key.PageDown
            case "period": return Key.Period
            case "comma": return Key.Comma
            case "slash": return Key.Slash
            // Letters, so a remote can reach the presenter bindings rather
            // than silently missing them: preso binds O (overview), G (speaker
            // view), B/W (blank screen), N/P (next/prev), A (autoplay),
            // F (fullscreen), Q (quit). An unknown name returns undefined and
            // the press is dropped, which is invisible to the caller — the
            // button simply does nothing.
            case "a": return Key.A
            case "b": return Key.B
            case "c": return Key.C
            case "d": return Key.D
            case "e": return Key.E
            case "f": return Key.F
            case "g": return Key.G
            case "h": return Key.H
            case "i": return Key.I
            case "j": return Key.J
            case "k": return Key.K
            case "l": return Key.L
            case "m": return Key.M
            case "n": return Key.N
            case "o": return Key.O
            case "p": return Key.P
            case "q": return Key.Q
            case "r": return Key.R
            case "s": return Key.S
            case "t": return Key.T
            case "u": return Key.U
            case "v": return Key.V
            case "w": return Key.W
            case "x": return Key.X
            case "y": return Key.Y
            case "z": return Key.Z
            // Digits, so a remote can drive number-driven bindings — preso's
            // "type a slide number then Enter" jump is the one that matters
            // here, and it is the only way to reach an arbitrary slide.
            case "0": return Key.Number0
            case "1": return Key.Number1
            case "2": return Key.Number2
            case "3": return Key.Number3
            case "4": return Key.Number4
            case "5": return Key.Number5
            case "6": return Key.Number6
            case "7": return Key.Number7
            case "8": return Key.Number8
            case "9": return Key.Number9
            default: return undefined
        }
    }

    async close(): Promise<void> {
        this.cancelReconnectionTimer()
        this.reconnectAttempts = 0

        const wasRunning = this.state === STFState.Running
        this.transitionTo(STFState.Closed, "close() called")

        if (this.jsonReader !== undefined) {
            this.jsonReader!.close()
            this.jsonReader = undefined
        }
        if (this.stringWriter !== undefined) {
            this.stringWriter!.close()
            this.stringWriter = undefined
        }
        const stream = this.wsStream
        if (stream !== undefined) {
            await stream.close()
            this.wsStream = undefined
        }

        if (wasRunning) {
            this.transitionTo(STFState.NotInitialized, "closed, ready for reconnection")
        }
    }
}
