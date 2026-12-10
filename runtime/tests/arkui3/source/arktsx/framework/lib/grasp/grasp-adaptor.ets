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

import { CoroutineExtras } from "arkruntime/debug";

import { HttpClientInterface, WebSocketStreamInterface } from "arktsx.http-client"
import { Base64, DirectBuffer, StringWriter, ByteStream, DataBuffer, Dispatcher } from "arktsx.io"
import { OutI32 } from "arktsx.utils"
import { GraspCommandHandler } from "./handler"
import { GraspConfig, parseGraspProxyString, getGraspAuthKeyEnv } from "./env"
import { runQueryDump } from "../testing/selectors"
import { perfSnapshotToJsonElement } from "../perf"

/**
 * Adapter that wraps a WebSocketStreamInterface to make it usable as a ByteStream.
 * Required because WebSocketStreamInterface doesn't extend ByteStream class
 * (though WebSocketStream implementation does extend ByteStream).
 */
class WebSocketByteStreamAdapter implements ByteStream {
    private wsStream: WebSocketStreamInterface

    constructor(wsStream: WebSocketStreamInterface) {
        super()
        this.wsStream = wsStream
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        return this.wsStream.read(buffer, offset)
    }

    async write(buffer: DataBuffer, offset: int, count: int): Promise<int> {
        return this.wsStream.write(buffer, offset, count)
    }

    async close(): Promise<void> {
        return this.wsStream.close()
    }
}

/**
 * GraspAdaptor state machine
 * States are mutually exclusive and transition in specific ways
 */
export enum GraspState {
    NotInitialized,  // Initial state - connectAsync() not called yet
    Connecting,      // WebSocket connection in progress
    Connected,       // WebSocket connected
    Running,         // Message loop active and receiving commands
    Closed,          // Connection closed gracefully (can reconnect)
    Error            // Error occurred (can reconnect)
}

/**
 * Registration message sent to proxy
 */
class RegisterMessage {
    type: string = "register"
    name: string = ""
}

export class GraspAdaptor {
    // Build a jsonx.JsonElement from a builder lambda. Caller stringifies or embeds as needed.
    private static jsonElement(build: (el: jsonx.JsonElement) => void): jsonx.JsonElement {
        const el = new jsonx.JsonElement()
        build(el)
        return el
    }

    // Build a JSON string from a builder lambda.
    private static jsonResponse(build: (el: jsonx.JsonElement) => void): string {
        return JSON.stringifyJsonElement(GraspAdaptor.jsonElement(build))
    }

    // Single-field error element: {"error":"..."}
    private static errorElement(msg: string): jsonx.JsonElement {
        return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(msg))
        })
    }


    private state: GraspState = GraspState.NotInitialized

    private config?: GraspConfig
    private readonly httpClient: HttpClientInterface

    private static readonly debug: boolean = false
    private wsStream: WebSocketStreamInterface | undefined = undefined
    private stringWriter: StringWriter | undefined = undefined
    private readonly commandHandler: GraspCommandHandler
    private deviceId?: string
    private reconnectAttempts: int = 0
    private static readonly MAX_RECONNECT_ATTEMPTS: int = 20
    private static readonly BASE_RECONNECT_DELAY_MS: int = 1000
    private static readonly MAX_RECONNECT_DELAY_MS: int = 30000
    private reconnectTimer: int | undefined = undefined
    private keepaliveTimer: int | undefined = undefined
    private static readonly KEEPALIVE_INTERVAL_MS: int = 30000

    constructor(commandHandler: GraspCommandHandler, graspUrlString: string, httpClient: HttpClientInterface) {
        this.commandHandler = commandHandler
        this.httpClient = httpClient
        const config = parseGraspProxyString(graspUrlString)
        if (config !== undefined) {
            // If authKey not provided in URL, try environment variable
            if (config.authKey === undefined) {
                config.authKey = getGraspAuthKeyEnv()
            }
            // Trim and clean up authKey
            if (config.authKey !== undefined) {
                config.authKey = config.authKey!.trim()
                if (config.authKey!.length === 0) {
                    config.authKey = undefined
                }
            }
            this.config = config
        } else {
        }
    }

    private bufferToString(buffer: DirectBuffer, bytes: int): string {
        const usedBytes = new OutI32()
        return buffer.decodeToString(0, bytes, usedBytes)
    }

    private async sendString(data: string): Promise<void> {
        if (this.stringWriter === undefined) {
            return
        }
        await this.stringWriter!.write(data)
    }

    // State Helper Methods

    /**
     * Check if reconnection is possible from current state
     */
    private canReconnect(): boolean {
        return this.state === GraspState.NotInitialized ||
               this.state === GraspState.Closed ||
               this.state === GraspState.Error
    }

    /**
     * Check if adaptor is in operational state (receiving commands)
     */
    private isOperational(): boolean {
        return this.state === GraspState.Running
    }

    /**
     * Clean up WebSocket resources without changing state
     */
    private async cleanupResources(): Promise<void> {
        // Cancel any pending reconnection timer and keepalive
        this.cancelReconnectionTimer()
        this.stopKeepalive()

        if (this.stringWriter !== undefined) {
            this.stringWriter!.close()
            this.stringWriter = undefined
        }
        const stream = this.wsStream
        if (stream !== undefined) {
            await stream.close()
            this.wsStream = undefined
        }
    }

    /**
     * Schedule reconnection after a delay with exponential backoff
     */
    private scheduleReconnection(): void {
        // Cancel any existing timer
        this.cancelReconnectionTimer()

        if (this.reconnectAttempts >= GraspAdaptor.MAX_RECONNECT_ATTEMPTS) {
            console.log("[Grasp] Max reconnection attempts reached (" + this.reconnectAttempts + ")")
            return
        }

        this.reconnectAttempts++
        // Exponential backoff: 1s, 2s, 4s, 8s, 16s, 30s, 30s, ...
        const delay = Double.toInt(Math.min(
            GraspAdaptor.BASE_RECONNECT_DELAY_MS * Math.pow(2, this.reconnectAttempts - 1),
            GraspAdaptor.MAX_RECONNECT_DELAY_MS
        ))
        console.log("[Grasp] Scheduling reconnection attempt " + this.reconnectAttempts + " in " + delay + "ms")

        // Get shared dispatcher from application
        const dispatcher = this.getDispatcher()

        // Schedule reconnection after delay
        this.reconnectTimer = dispatcher.setTimeout(() => {
            this.reconnectTimer = undefined
            if (this.canReconnect()) {
                console.log("[Grasp] Attempting reconnection #" + this.reconnectAttempts + "...")
                this.connect().catch((e: Error) => {
                    console.log("[Grasp] Reconnection failed: " + e.message)
                })
            }
        }, delay)
    }

    /**
     * Cancel pending reconnection timer
     */
    private cancelReconnectionTimer(): void {
        if (this.reconnectTimer !== undefined) {
            const dispatcher = this.getDispatcher()
            dispatcher.clearTimeout(this.reconnectTimer!)
            this.reconnectTimer = undefined
        }
    }

    /**
     * Start periodic keepalive (protocol-level ping via JSON message)
     */
    private startKeepalive(): void {
        this.stopKeepalive()
        const dispatcher = this.getDispatcher()
        this.keepaliveTimer = dispatcher.setInterval(() => {
            if (this.state === GraspState.Running && this.stringWriter !== undefined) {
                this.sendString(GraspAdaptor.jsonResponse((el) => {
                    el.setElement("type", jsonx.JsonElement.createString("keepalive"))
                }))
            }
        }, GraspAdaptor.KEEPALIVE_INTERVAL_MS)
    }

    /**
     * Stop periodic keepalive
     */
    private stopKeepalive(): void {
        if (this.keepaliveTimer !== undefined) {
            const dispatcher = this.getDispatcher()
            dispatcher.clearInterval(this.keepaliveTimer!)
            this.keepaliveTimer = undefined
        }
    }

    /**
     * Get shared dispatcher from application (commandHandler provides it)
     */
    private getDispatcher(): Dispatcher {
        return this.commandHandler.getDispatcher()
    }

    /**
     * Transition to a new state with logging
     */
    private transitionTo(newState: GraspState, reason: string): void {
        const oldState = this.state
        this.state = newState
        console.log(`[Grasp] State transition: ${this.stateName(oldState)} -> ${this.stateName(newState)} (${reason})`)
    }

    /**
     * Get human-readable state name for logging
     */
    private stateName(s: GraspState): string {
        switch (s) {
            case GraspState.NotInitialized: return "NotInitialized"
            case GraspState.Connecting: return "Connecting"
            case GraspState.Connected: return "Connected"
            case GraspState.Running: return "Running"
            case GraspState.Closed: return "Closed"
            case GraspState.Error: return "Error"
            default: return "Unknown"
        }
    }

    /**
     * Check if grasp adaptor is active and running (receiving commands)
     */
    isRunning(): boolean {
        return this.state === GraspState.Running
    }

    /**
     * Check if WebSocket is connected
     */
    isConnected(): boolean {
        return this.state === GraspState.Connected ||
               this.state === GraspState.Running
    }

    /**
     * Get current state (for debugging/testing)
     */
    getState(): GraspState {
        return this.state
    }

    connect(): Promise<void> {
        if (this.config === undefined) {
            return Promise.resolve()
        }


        // Check if we can connect from current state
        if (!this.canReconnect()) {
            return Promise.resolve()
        }

        // Transition to Connecting state
        this.transitionTo(GraspState.Connecting, "initiated by connect()")

        return new Promise<void>((resolve, reject) => {
            const dispatcher = this.getDispatcher()
            dispatcher.setTimeoutAsync(async () => {
                try {
                    resolve(undefined)
                    await this.connectWebSocket()
                } catch(e) {
                    this.transitionTo(GraspState.Error, `connection failed: ${e}`)
                    reject(e)
                }
                return Promise.resolve()
            }, 5)
        })
    }

    async executeCommand(method: string, params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {
        let result: jsonx.JsonElement
        switch (method) {
            case "get_screen":
                result = await this.handleGetScreen(params)
                break
            case "query":
                result = await this.handleQuery(params)
                break
            case "click":
                result = await this.handleClick(params)
                break
            case "type_text":
                result = await this.handleTypeText(params)
                break
            case "swipe":
                result = await this.handleSwipe(params)
                break
            case "home":
                result = await this.handleHome(params)
                break
            case "back":
                result = await this.handleBack(params)
                break
            case "send_message":
                result = await this.handleSendMessage(params)
                break
            case "get_frame_data":
                result = await this.handleGetFrameData(params)
                break
            case "screenshot":
                result = await this.handleScreenshot(params)
                break
            case "inject_pointer":
                result = await this.handleInjectPointer(params)
                break
            case "inject_key":
                result = await this.handleInjectKey(params)
                break
            case "press_key":
                result = await this.handlePressKey(params)
                break
            case "inject_text":
                result = await this.handleInjectText(params)
                break
            case "inject_scroll":
                result = await this.handleInjectScroll(params)
                break
            case "inject_move":
                result = await this.handleInjectMove(params)
                break
            case "inject_frame_move":
                result = await this.handleInjectFrameMove(params)
                break
            case "send_json":
                result = await this.handleGraspMessage(params)
                break
            case "get_perf":
                result = await this.handleGetPerf(params)
                break
            case "set_perf":
                result = await this.handleSetPerf(params)
                break
            case "exit_app":
                result = await this.handleExitApp(params)
                break
            default:
                result = GraspAdaptor.errorElement("Unknown command: " + method)
        }
        return result
    }

    private async connectWebSocket(): Promise<void> {
        const url = "ws://" + this.config!.host + ":" + this.config!.port + "/device"

        // Prepare headers if authentication key is configured
        let headers: string[] | undefined = undefined
        const authKey = this.config!.authKey
        if (authKey !== undefined && authKey.length > 0) {
            headers = ["Authorization: Bearer " + authKey]
        }

        try {
            this.wsStream = await this.httpClient.WebSocket(url, undefined, headers)
            // Create StringWriter for the stream (reuse across sends)
            if (this.stringWriter !== undefined) {
                this.stringWriter!.close()
            }
            this.stringWriter = new StringWriter(new WebSocketByteStreamAdapter(this.wsStream!))
            this.transitionTo(GraspState.Connected, "WebSocket connection established")

            // Reset reconnection attempts on successful connection
            this.reconnectAttempts = 0

            // Register device
            await this.register()

            // Transition to Running state and start message loop
            this.transitionTo(GraspState.Running, "registration complete, starting message loop")

            // Start keepalive ping
            this.startKeepalive()

            // Start message receive loop
            this.messageLoop().then(() => {
                this.transitionTo(GraspState.Closed, "message loop ended")
                this.cleanupResources()
                this.scheduleReconnection()
            }).catch((e: Error) => {
                this.transitionTo(GraspState.Error, `message loop error: ${e.message}`)
                this.cleanupResources()
                this.scheduleReconnection()
            })

        } catch (e) {
            console.log("[Grasp] WebSocket connection failed: " + e)
            this.transitionTo(GraspState.Error, `connection failed: ${e}`)
            // Schedule reconnection attempt
            this.scheduleReconnection()
            throw e
        }

    }

    private async register(): Promise<void> {
        const registerMsg = new RegisterMessage()
        registerMsg.type = "register"
        registerMsg.name = this.config!.name
        const jsonStr: string = JSON.stringify(registerMsg)

        await this.sendString(jsonStr)
    }

    private async messageLoop(): Promise<void> {
        // Message loop runs while in Running state
        // Receive message (blocks until data arrives)
        if (GraspAdaptor.debug) console.error(`[Grasp] messageLoop starting on worker ${CoroutineExtras.getWorkerId()}`)
        const buffer = new DirectBuffer(4096)
        while (this.state === GraspState.Running) {
            const stream = this.wsStream
            if (stream === undefined) {
                break
            }

            try {
                const bytesRead = await stream.read(buffer, 0)
                if (bytesRead <= 0) {
                    // End of stream
                    break
                }
                const data = this.bufferToString(buffer, bytesRead)
                // Handle the received data
                this.handleMessage(data)
            } catch (e) {
                if (this.state === GraspState.Running) {
                    console.log("[Grasp] WebSocket error in message loop: " + e)
                    this.transitionTo(GraspState.Error, `WebSocket error: ${e}`)
                    await this.cleanupResources()
                    this.scheduleReconnection()
                    throw e  // Reject promise to trigger outer catch block
                }
                break  // State is not Running, just exit loop
            }
        }
        buffer.close()
    }

    private handleMessage(message: string): void {
        try {

            // Parse JSON using ArkTS JSON parser
            const rootElement = JSON.parseJsonElement(message)

            if (this.handleRegistrationAck(rootElement)) {
                return
            }

            // Ignore keepalive acknowledgments
            const typeElem = rootElement.tryGetElement("type")
            if (typeElem !== undefined && typeElem.jsonType === jsonx.JsonType.JsonString && typeElem.asString() === "keepalive_ack") {
                return
            }

            if (this.state === GraspState.Running) {
                this.handleServerCommand(rootElement)
            }
        } catch (e) {
            console.error(`[Grasp] Failed to handle message: ${e}. Message length: ${message.length}`)
        }
    }

    /**
     * Handle registration acknowledgment message from proxy
     * @returns true if message was a registration ack, false otherwise
     */
    private handleRegistrationAck(rootElement: jsonx.JsonElement): boolean {
        const typeElem = rootElement.tryGetElement("type")
        if (typeElem === undefined || typeElem.jsonType !== jsonx.JsonType.JsonString) {
            return false
        }

        if (typeElem.asString() !== "registered") {
            return false
        }

        const statusElem = rootElement.tryGetElement("status")
        if (statusElem !== undefined && statusElem.jsonType === jsonx.JsonType.JsonString) {
        } else {
        }

        // Parse deviceId and name from registration response (new protocol)
        const deviceIdElem = rootElement.tryGetElement("deviceId")
        if (deviceIdElem !== undefined && deviceIdElem.jsonType === jsonx.JsonType.JsonString) {
            this.deviceId = deviceIdElem.asString()
            console.log("[Grasp] Assigned deviceId: " + this.deviceId)
        }

        const nameElem = rootElement.tryGetElement("name")
        if (nameElem !== undefined && nameElem.jsonType === jsonx.JsonType.JsonString) {
            console.log("[Grasp] Registered name: " + nameElem.asString())
        }

        return true
    }

    private handleServerCommand(rootElement: jsonx.JsonElement): void {
        const methodElem = rootElement.tryGetElement("method")
        if (methodElem === undefined || methodElem.jsonType !== jsonx.JsonType.JsonString) {
            return
        }

        const method = methodElem.asString()
        const idElem = rootElement.tryGetElement("id")
        const paramsElem = rootElement.tryGetElement("params")

        if (idElem === undefined || idElem.jsonType !== jsonx.JsonType.JsonString) {
            return
        }

        const id = idElem.asString()
        // Execute command handler and send response - fire and forget
        this.executeCommandAsync(method, paramsElem, id)
    }

    private async executeCommandAsync(method: string, params: jsonx.JsonElement | undefined, id: string): Promise<void> {
        try {
            const result = await this.executeCommand(method, params)
            const responseStr = GraspAdaptor.jsonResponse((el) => {
            el.setElement("id", jsonx.JsonElement.createString(id))
            el.setElement("result", result)
        })
            await this.sendString(responseStr)
        } catch (error) {
            // Try to send error response
            const errorResponse = GraspAdaptor.jsonResponse((el) => {
            el.setElement("id", jsonx.JsonElement.createString(id))
            el.setElement("error", jsonx.JsonElement.createString(String(error)))
        })
            await this.sendString(errorResponse)
        }
    }

    private async handleGetScreen(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        let includeInvisible = false
        if (params !== undefined && params.jsonType === jsonx.JsonType.JsonObject) {
            const windowElem = params.tryGetElement("window")
            if (windowElem !== undefined) {
                windowIndex = Double.toInt(windowElem.asDouble())
            }
            const includeInvisibleElem = params.tryGetElement("includeInvisible")
            if (includeInvisibleElem !== undefined) {
                const elem = includeInvisibleElem
                if (elem.jsonType === jsonx.JsonType.JsonTrue || elem.jsonType === jsonx.JsonType.JsonFalse) {
                    includeInvisible = elem.asBoolean()
                }
            }
        }

        try {
            const appControl = this.commandHandler.getApplicationControl()
            const screenData = await appControl.getScreenSemantics(undefined, includeInvisible)
            if (screenData !== undefined) {
                return JSON.parseJsonElement(screenData)
            } else {
                return GraspAdaptor.jsonElement((el) => {
                el.setElement("error", jsonx.JsonElement.createString("Screen semantics not available"))
                el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
                el.setElement("includeInvisible", jsonx.JsonElement.createBoolean(includeInvisible))
            })
            }
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
                el.setElement("error", jsonx.JsonElement.createString(String(e)))
                el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
                el.setElement("includeInvisible", jsonx.JsonElement.createBoolean(includeInvisible))
            })
        }
    }

    /**
     * Handle query command - selector-based lookup over the current
     * semantics dump (the selectors engine applied server-side, so callers
     * stop hand-grepping get_screen output).
     */
    private async handleQuery(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {
        if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
            return GraspAdaptor.errorElement("query needs params: {selector, state?, includeInvisible?}")
        }
        let includeInvisible = false
        const includeInvisibleElem = params.tryGetElement("includeInvisible")
        if (includeInvisibleElem !== undefined) {
            const elem = includeInvisibleElem
            if (elem.jsonType === jsonx.JsonType.JsonTrue || elem.jsonType === jsonx.JsonType.JsonFalse) {
                includeInvisible = elem.asBoolean()
            }
        }
        try {
            const appControl = this.commandHandler.getApplicationControl()
            const screenData = await appControl.getScreenSemantics(undefined, includeInvisible)
            if (screenData === undefined) {
                return GraspAdaptor.errorElement("Screen semantics not available")
            }
            return JSON.parseJsonElement(runQueryDump(screenData, params))
        } catch (e) {
            return GraspAdaptor.errorElement(String(e))
        }
    }

    /**
     * Handle get_perf command - returns the FrameTimingObserver snapshot
     * (FPS, frame phase times, jank, RSS, cold-start, and runtime-profiler
     * counters when the profiler is enabled). Optional param
     * `{frames: false}` drops the raw frame series from the payload for
     * aggregate-only consumers.
     */
    private async handleGetPerf(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {
        const appControl = this.commandHandler.getApplicationControl()
        const snapshot = appControl.getPerfSnapshot()
        if (snapshot === undefined) {
            return GraspAdaptor.errorElement("Perf observer not available")
        }
        let includeFrames = true
        if (params !== undefined && params.jsonType === jsonx.JsonType.JsonObject) {
            const framesElem = params.tryGetElement("frames")
            if (framesElem !== undefined) {
                includeFrames = framesElem.jsonType === jsonx.JsonType.JsonTrue
            }
        }
        return perfSnapshotToJsonElement(snapshot, includeFrames)
    }

    /**
     * Handle set_perf command - params `{enabled: boolean}` toggle the
     * incremental-runtime profiler on a live app without relaunching.
     */
    private async handleSetPerf(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {
        let enabled = false
        if (params !== undefined && params.jsonType === jsonx.JsonType.JsonObject) {
            const enabledElem = params.tryGetElement("enabled")
            if (enabledElem !== undefined) {
                enabled = enabledElem.jsonType === jsonx.JsonType.JsonTrue
            }
        }
        this.commandHandler.getApplicationControl().enablePerfProfiler(enabled)
        return GraspAdaptor.jsonElement((el) => {
            el.setElement("enabled", jsonx.JsonElement.createBoolean(enabled))
        })
    }

    /**
     * Handle click command - simulate clicking at coordinates (synchronous)
     */
    private async handleClick(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const xElem = params.tryGetElement("x")
            const yElem = params.tryGetElement("y")
            const windowElem = params.tryGetElement("window")

            if (xElem === undefined || yElem === undefined) {
                return GraspAdaptor.errorElement("Missing x or y parameter")
            }

            const x: int = Double.toInt(xElem.asDouble())
            const y: int = Double.toInt(yElem.asDouble())
            const windowIndex: int = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0


            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectClick(x, y, windowIndex)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("x", jsonx.JsonElement.createInteger(x))
            el.setElement("y", jsonx.JsonElement.createInteger(y))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.errorElement(String(e))
        }
    }

    /**
     * Handle type_text command - simulate typing text (synchronous)
     */
    private async handleTypeText(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const xElem = params.tryGetElement("x")
            const yElem = params.tryGetElement("y")
            const textElem = params.tryGetElement("text")
            const windowElem = params.tryGetElement("window")

            if (xElem === undefined || yElem === undefined || textElem === undefined) {
                return GraspAdaptor.errorElement("Missing x, y, or text parameter")
            }

            const x: int = Double.toInt(xElem.asDouble())
            const y: int = Double.toInt(yElem.asDouble())
            const text: string = textElem.asString()
            const windowIndex: int = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0

            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectText(text, windowIndex)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("x", jsonx.JsonElement.createInteger(x))
            el.setElement("y", jsonx.JsonElement.createInteger(y))
            el.setElement("text", jsonx.JsonElement.createString(text))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.errorElement(String(e))
        }
    }

    /**
     * Handle swipe command - simulate swipe gesture (synchronous)
     */
    private async handleSwipe(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const x1Elem = params.tryGetElement("x1")
            const y1Elem = params.tryGetElement("y1")
            const x2Elem = params.tryGetElement("x2")
            const y2Elem = params.tryGetElement("y2")
            const durationElem = params.tryGetElement("duration")
            const windowElem = params.tryGetElement("window")

            if (x1Elem === undefined || y1Elem === undefined || x2Elem === undefined || y2Elem === undefined) {
                return GraspAdaptor.errorElement("Missing x1, y1, x2, or y2 parameter")
            }

            const x1: int = Double.toInt(x1Elem.asDouble())
            const y1: int = Double.toInt(y1Elem.asDouble())
            const x2: int = Double.toInt(x2Elem.asDouble())
            const y2: int = Double.toInt(y2Elem.asDouble())
            const duration: int = durationElem !== undefined ? Double.toInt(durationElem.asDouble()) : 300
            const windowIndex: int = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0


            // Get ApplicationControl to perform swipe via injectSwipe
            const appControl = this.commandHandler.getApplicationControl()
            await appControl.injectSwipe(x1, y1, x2, y2, duration)

            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("x1", jsonx.JsonElement.createInteger(x1))
            el.setElement("y1", jsonx.JsonElement.createInteger(y1))
            el.setElement("x2", jsonx.JsonElement.createInteger(x2))
            el.setElement("y2", jsonx.JsonElement.createInteger(y2))
            el.setElement("duration", jsonx.JsonElement.createInteger(duration))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.errorElement(String(e))
        }
    }

    /**
     * Handle home command - simulate home button press (synchronous)
     * Uses GLFW KEY_HOME = 268 for desktop platforms.
     */
    private async handleHome(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        if (params !== undefined && params.jsonType === jsonx.JsonType.JsonObject) {
            const windowElem = params.tryGetElement("window")
            if (windowElem !== undefined) {
                windowIndex = Double.toInt(windowElem.asDouble())
            }
        }

        try {
            const appControl = this.commandHandler.getApplicationControl()
            // GLFW KEY_HOME = 268, press then release
            appControl.injectKey(268, 0, 1, windowIndex)
            appControl.injectKey(268, 0, 0, windowIndex)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("key", jsonx.JsonElement.createString("HOME"))
            el.setElement("keycode", jsonx.JsonElement.createInteger(268))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.errorElement(String(e))
        }
    }

    /**
     * Handle back command - simulate back button press (synchronous)
     * Uses GLFW KEY_BACKSPACE = 259 for desktop platforms (ESC = 256 as alternative).
     */
    private async handleBack(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        if (params !== undefined && params.jsonType === jsonx.JsonType.JsonObject) {
            const windowElem = params.tryGetElement("window")
            if (windowElem !== undefined) {
                windowIndex = Double.toInt(windowElem.asDouble())
            }
        }

        try {
            const appControl = this.commandHandler.getApplicationControl()
            // GLFW KEY_ESCAPE = 256 (common back equivalent on desktop), press then release
            appControl.injectKey(256, 0, 1, windowIndex)
            appControl.injectKey(256, 0, 0, windowIndex)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("key", jsonx.JsonElement.createString("BACK"))
            el.setElement("keycode", jsonx.JsonElement.createInteger(256))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.errorElement(String(e))
        }
    }

    /**
     * Handle send_message command
     */
    private async handleSendMessage(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const topicElem = params.tryGetElement("topic")
            const argsElem = params.tryGetElement("args")

            if (topicElem === undefined || topicElem.jsonType !== jsonx.JsonType.JsonString) {
                return GraspAdaptor.errorElement("Missing or invalid topic parameter")
            }

            const topic = topicElem.asString()
            let args: Any[] = []
            if (argsElem !== undefined && argsElem.jsonType === jsonx.JsonType.JsonArray) {
                const arr = argsElem.asArray()
                for (let i = 0; i < arr.length; i++) {
                    // Convert JSON element to Any (simplified - just use string representation)
                    const elem = arr[i]
                    if (elem.jsonType === jsonx.JsonType.JsonString) {
                        args.push(elem.asString())
                    } else if (elem.jsonType === jsonx.JsonType.JsonNumber) {
                        args.push(elem.asDouble())
                    } else if (elem.jsonType === jsonx.JsonType.JsonTrue || elem.jsonType === jsonx.JsonType.JsonFalse) {
                        args.push(elem.asBoolean())
                    } else if (elem.jsonType === jsonx.JsonType.JsonNull) {
                        args.push(undefined)
                    } else {
                        args.push(elem.toString())
                    }
                }
            }

            const appControl = this.commandHandler.getApplicationControl()
            appControl.sendMessage(topic, args)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("topic", jsonx.JsonElement.createString(topic))
        })
        } catch (e) {
            return GraspAdaptor.errorElement(String(e))
        }
    }

    /**
     * Handle get_frame_data command
     */
    private async handleGetFrameData(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        if (params !== undefined && params.jsonType === jsonx.JsonType.JsonObject) {
            const windowElem = params.tryGetElement("window")
            if (windowElem !== undefined) {
                windowIndex = Double.toInt(windowElem.asDouble())
            }
        }

        try {
            const appControl = this.commandHandler.getApplicationControl()
            const frameData = await appControl.getFrameData()
            if (frameData !== undefined) {
                try {
                    // Convert FrameData to JSON (simplified - just return success)
                    return GraspAdaptor.jsonElement((el) => {
                    el.setElement("success", jsonx.JsonElement.createBoolean(true))
                    el.setElement("hasFrameData", jsonx.JsonElement.createBoolean(true))
                    el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
                })
                } finally {
                    frameData.dispose()
                }
            } else {
                return GraspAdaptor.jsonElement((el) => {
                el.setElement("success", jsonx.JsonElement.createBoolean(true))
                el.setElement("hasFrameData", jsonx.JsonElement.createBoolean(false))
                el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
            })
            }
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(String(e)))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        }
    }

    /**
     * Handle screenshot command
     */
    private async handleScreenshot(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        let format = "png"
        if (params !== undefined && params.jsonType === jsonx.JsonType.JsonObject) {
            const windowElem = params.tryGetElement("window")
            if (windowElem !== undefined) {
                windowIndex = Double.toInt(windowElem.asDouble())
            }
            const formatElem = params.tryGetElement("format")
            if (formatElem !== undefined) {
                format = formatElem.asString()
            }
        }

        try {
            const appControl = this.commandHandler.getApplicationControl()
            const frameData = await appControl.getFrameData()
            if (frameData === undefined) {
                return GraspAdaptor.jsonElement((el) => {
                el.setElement("error", jsonx.JsonElement.createString("No frame data available"))
                el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
            })
            }
            try {
                let buffer: DirectBuffer
                let key: string
                if (format === "png") {
                    buffer = frameData.toPNG()
                    key = "png"
                } else {
                    buffer = frameData.toJPEG()
                    key = "jpeg"
                }
                try {
                    if (buffer.length() === 0) {
                        return GraspAdaptor.jsonElement((el) => {
                        el.setElement("error", jsonx.JsonElement.createString("Empty frame data"))
                        el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
                    })
                    }
                    const base64 = Base64.encodeBuffer(buffer)
                    return GraspAdaptor.jsonElement((el) => {
                    el.setElement(key, jsonx.JsonElement.createString(base64))
                    el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
                })
                } finally {
                    buffer.close()
                }
            } finally {
                frameData.dispose()
            }
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(String(e)))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        }
    }

    /**
     * Handle inject_pointer command
     */
    private async handleInjectPointer(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const xElem = params.tryGetElement("x")
            const yElem = params.tryGetElement("y")
            const downElem = params.tryGetElement("down")
            const windowElem = params.tryGetElement("window")

            if (xElem === undefined || yElem === undefined || downElem === undefined) {
                return GraspAdaptor.errorElement("Missing x, y, or down parameter")
            }

            const x: int = Double.toInt(xElem.asDouble())
            const y: int = Double.toInt(yElem.asDouble())
            const down: int = Double.toInt(downElem.asDouble())
            windowIndex = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0


            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectPointer(x, y, down)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("x", jsonx.JsonElement.createInteger(x))
            el.setElement("y", jsonx.JsonElement.createInteger(y))
            el.setElement("down", jsonx.JsonElement.createInteger(down))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(String(e)))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        }
    }

    /**
     * Handle inject_key command
     */
    private async handleInjectKey(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const keyElem = params.tryGetElement("key")
            const modifiersElem = params.tryGetElement("modifiers")
            const isPressedElem = params.tryGetElement("isPressed")
            const windowElem = params.tryGetElement("window")

            if (keyElem === undefined || isPressedElem === undefined) {
                return GraspAdaptor.errorElement("Missing key or isPressed parameter")
            }

            const key: int = Double.toInt(keyElem.asDouble())
            const modifiers: int = modifiersElem !== undefined ? Double.toInt(modifiersElem.asDouble()) : 0
            const isPressed: int = Double.toInt(isPressedElem.asDouble())
            windowIndex = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0


            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectKey(key, modifiers, isPressed)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("key", jsonx.JsonElement.createInteger(key))
            el.setElement("modifiers", jsonx.JsonElement.createInteger(modifiers))
            el.setElement("isPressed", jsonx.JsonElement.createInteger(isPressed))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(String(e)))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        }
    }

    /**
     * Handle press_key command (presses key down then up with optional modifiers)
     */
    private async handlePressKey(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const keyElem = params.tryGetElement("key")
            const modifiersElem = params.tryGetElement("modifiers")
            const windowElem = params.tryGetElement("window")

            if (keyElem === undefined) {
                return GraspAdaptor.errorElement("Missing key parameter")
            }

            const key: int = Double.toInt(keyElem.asDouble())
            const modifiers: int = modifiersElem !== undefined ? Double.toInt(modifiersElem.asDouble()) : 0
            windowIndex = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0


            const appControl = this.commandHandler.getApplicationControl()
            // `key` is already a platform (GLFW) keycode — the same convention
            // as inject_key (handleInjectKey) and handleHome/handleBack below.
            // pressKey()/pressKeyWithModifiers() expect a Key *enum* value and
            // run the code back through platformKeyFromEnum, which remaps codes
            // that collide with special enum values (e.g. GLFW 49 "1" equals
            // Key.Escape's enum value 49 → injected as Escape). Inject the raw
            // code directly — press then release — holding the modifier keys
            // around it so ModifierTracker records the combination.
            // GLFW modifier codes: Shift=340, Control=341, Alt=342, Meta=343.
            if ((modifiers & 2) !== 0) { appControl.injectKey(341, 0, 1, windowIndex) } // Control
            if ((modifiers & 1) !== 0) { appControl.injectKey(340, 0, 1, windowIndex) } // Shift
            if ((modifiers & 4) !== 0) { appControl.injectKey(342, 0, 1, windowIndex) } // Alt
            if ((modifiers & 8) !== 0) { appControl.injectKey(343, 0, 1, windowIndex) } // Meta
            appControl.injectKey(key, 0, 1, windowIndex)
            appControl.injectKey(key, 0, 0, windowIndex)
            if ((modifiers & 8) !== 0) { appControl.injectKey(343, 0, 0, windowIndex) } // Meta
            if ((modifiers & 4) !== 0) { appControl.injectKey(342, 0, 0, windowIndex) } // Alt
            if ((modifiers & 1) !== 0) { appControl.injectKey(340, 0, 0, windowIndex) } // Shift
            if ((modifiers & 2) !== 0) { appControl.injectKey(341, 0, 0, windowIndex) } // Control
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("key", jsonx.JsonElement.createInteger(key))
            el.setElement("modifiers", jsonx.JsonElement.createInteger(modifiers))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(String(e)))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        }
    }

    /**
     * Handle inject_text command (different from type_text - injects text to focused component)
     */
    private async handleInjectText(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const textElem = params.tryGetElement("text")
            const windowElem = params.tryGetElement("window")
            if (textElem === undefined || textElem.jsonType !== jsonx.JsonType.JsonString) {
                return GraspAdaptor.errorElement("Missing or invalid text parameter")
            }

            const text: string = textElem.asString()
            windowIndex = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0

            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectText(text)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("text", jsonx.JsonElement.createString(text))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(String(e)))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        }
    }

    /**
     * Handle inject_scroll command
     */
    private async handleInjectScroll(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const xElem = params.tryGetElement("x")
            const yElem = params.tryGetElement("y")
            const deltaXElem = params.tryGetElement("deltaX")
            const deltaYElem = params.tryGetElement("deltaY")
            const windowElem = params.tryGetElement("window")

            if (xElem === undefined || yElem === undefined || deltaXElem === undefined || deltaYElem === undefined) {
                return GraspAdaptor.errorElement("Missing x, y, deltaX, or deltaY parameter")
            }

            const x: int = Double.toInt(xElem.asDouble())
            const y: int = Double.toInt(yElem.asDouble())
            const deltaX: int = Double.toInt(deltaXElem.asDouble())
            const deltaY: int = Double.toInt(deltaYElem.asDouble())
            windowIndex = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0


            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectScroll(x, y, deltaX, deltaY)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("x", jsonx.JsonElement.createInteger(x))
            el.setElement("y", jsonx.JsonElement.createInteger(y))
            el.setElement("deltaX", jsonx.JsonElement.createInteger(deltaX))
            el.setElement("deltaY", jsonx.JsonElement.createInteger(deltaY))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(String(e)))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        }
    }

    /**
     * Handle inject_move command
     */
    private async handleInjectMove(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const xElem = params.tryGetElement("x")
            const yElem = params.tryGetElement("y")
            const windowElem = params.tryGetElement("window")

            if (xElem === undefined || yElem === undefined) {
                return GraspAdaptor.errorElement("Missing x or y parameter")
            }

            const x: int = Double.toInt(xElem.asDouble())
            const y: int = Double.toInt(yElem.asDouble())
            windowIndex = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0


            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectMove(x, y)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("x", jsonx.JsonElement.createInteger(x))
            el.setElement("y", jsonx.JsonElement.createInteger(y))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(String(e)))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        }
    }

    /**
     * Handle inject_frame_move command
     */
    private async handleInjectFrameMove(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        let windowIndex = 0
        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const xElem = params.tryGetElement("x")
            const yElem = params.tryGetElement("y")
            const windowElem = params.tryGetElement("window")

            if (xElem === undefined || yElem === undefined) {
                return GraspAdaptor.errorElement("Missing x or y parameter")
            }

            const x: int = Double.toInt(xElem.asDouble())
            const y: int = Double.toInt(yElem.asDouble())
            windowIndex = windowElem !== undefined ? Double.toInt(windowElem.asDouble()) : 0


            const appControl = this.commandHandler.getApplicationControl()
            appControl.injectFrameMove(x, y)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("x", jsonx.JsonElement.createInteger(x))
            el.setElement("y", jsonx.JsonElement.createInteger(y))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        } catch (e) {
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("error", jsonx.JsonElement.createString(String(e)))
            el.setElement("window", jsonx.JsonElement.createInteger(windowIndex))
        })
        }
    }

    /**
     * Handle exit_app command
     */
    private async handleExitApp(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {

        try {
            let code = 0
            if (params !== undefined && params.jsonType === jsonx.JsonType.JsonObject) {
                const codeElem = params.tryGetElement("code")
                if (codeElem !== undefined) {
                    code = Double.toInt(codeElem.asDouble())
                }
            }


            const appControl = this.commandHandler.getApplicationControl()
            appControl.exitApp(code)
            return GraspAdaptor.jsonElement((el) => {
            el.setElement("success", jsonx.JsonElement.createBoolean(true))
            el.setElement("code", jsonx.JsonElement.createInteger(code))
        })
        } catch (e) {
            return GraspAdaptor.errorElement(String(e))
        }
    }

    // Handle send_json command - forward arbitrary JSON to the app's onGraspMessage handler.
    // Returns the handler's JsonElement response, or a default success element.
    private async handleGraspMessage(params: jsonx.JsonElement | undefined): Promise<jsonx.JsonElement> {
        try {
            if (params === undefined || params.jsonType !== jsonx.JsonType.JsonObject) {
                return GraspAdaptor.errorElement("Missing or invalid parameters")
            }

            const dataElem = params.tryGetElement("data")
            if (dataElem === undefined) {
                return GraspAdaptor.errorElement("Missing data parameter")
            }

            // Forward to app handler; capture response for bidirectional communication
            const response = this.commandHandler.onGraspMessage(dataElem)
            if (response !== undefined) {
                return response
            }

            return GraspAdaptor.jsonElement((el) => {
                el.setElement("success", jsonx.JsonElement.createBoolean(true))
            })
        } catch (e) {
            return GraspAdaptor.errorElement(String(e))
        }
    }

    /**
     * Close the connection gracefully
     */
    async close(): Promise<void> {
        // Cancel any pending reconnection timer
        this.cancelReconnectionTimer()

        // Reset reconnection attempts
        this.reconnectAttempts = 0

        // Transition to Closed state (this will cause messageLoop to exit)
        const wasRunning = this.state === GraspState.Running
        this.transitionTo(GraspState.Closed, "close() called")

        if (this.stringWriter !== undefined) {
            this.stringWriter!.close()
            this.stringWriter = undefined
        }
        const stream = this.wsStream
        if (stream !== undefined) {
            await stream.close()
            this.wsStream = undefined
        }


        // Reset to NotInitialized to allow reconnection
        if (wasRunning) {
            this.transitionTo(GraspState.NotInitialized, "closed and ready for reconnection")
        }
    }
}
