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

import { Reader, Writer, StringReader, JsonAccumulatingReader, DataBuffer, DirectBuffer, ByteStream, InteractiveStream, Dispatcher, PipeWaiter, usleep } from "arktsx.io"
import { HttpClient, WebSocketStreamInterface } from "arktsx.http-client"
import { ServerAction, DynamicParser, DynamicValue } from "./types"
import { Libc } from "arktsx.libc"

// TODO: import proper types from smarty? Not available in framework.
// Define minimal LLMConfig and RequestOptions interfaces locally.
export interface LLMParameters {
    // @SuppressWarnings("optional-interface-property")
    temperature?: number
    // @SuppressWarnings("optional-interface-property")
    max_tokens?: number
    // @SuppressWarnings("optional-interface-property")
    top_p?: number
}

export interface LLMConfig {
    endpoint: string
    key: string
    model: string       // fast model for routine tasks
    // @SuppressWarnings("optional-interface-property")
    smartModel?: string  // smart model for complex tasks
    // @SuppressWarnings("optional-interface-property")
    parameters?: LLMParameters
}

export enum ResponseMode {
    A2UI = "a2ui",
    Text = "text",
}

export interface RequestOptions {
    // @SuppressWarnings("optional-interface-property")
    stream?: boolean
    // @SuppressWarnings("optional-interface-property")
    tools?: string[]
    // @SuppressWarnings("optional-interface-property")
    cache?: boolean
    // @SuppressWarnings("optional-interface-property")
    cache_ttl?: number
    // @SuppressWarnings("optional-interface-property")
    max_tokens?: number
    // @SuppressWarnings("optional-interface-property")
    temperature?: number
    // @SuppressWarnings("optional-interface-property")
    respond?: ResponseMode
}

/**
 * The error type the server sends for an LLM failure that is NOT fatal to the
 * connection — see `onLlmError`. Spelled once here because this value crosses the
 * wire: a second literal elsewhere that drifts by a character would quietly turn a
 * survivable failure back into a thrown one.
 */
export const LLM_ERROR_TYPE: string = 'llm_error'

// WebSocket message types for SMARTY interactive stream
export interface UserData {
    query: string
}

export interface InitMessageData {
    llm: LLMConfig
    user: UserData
    // @SuppressWarnings("optional-interface-property")
    options?: RequestOptions
    // @SuppressWarnings("optional-interface-property")
    sessionId?: string
    // @SuppressWarnings("optional-interface-property")
    visionKey?: string
    // @SuppressWarnings("optional-interface-property")
    imageGenKey?: string
}

export enum ClientMessageType {
    Init = "init",
    Action = "action",
    Continue = "continue",
    Close = "close",
}

export interface ClientMessage {
    type: ClientMessageType
    // @SuppressWarnings("optional-interface-property")
    sessionId?: string
    data: InitMessageData | object | undefined
}

export interface StatusMessageData {
    status: string
    // @SuppressWarnings("optional-interface-property")
    message?: string
    // @SuppressWarnings("optional-interface-property")
    smartySessionId?: string
    // @SuppressWarnings("optional-interface-property")
    streamUrl?: string
}

export interface TextMessageData {
    text: string
}

export interface ErrorMessageData {
    code: string
    message: string
}

export interface DoneMessageData {
    smartySessionId: string
}

export enum ServerMessageType {
    Status = "status",
    UiUpdate = "ui_update",
    Text = "text",
    Error = "error",
    Done = "done",
    Raw = "raw",
    RequestAesthetics = "request_aesthetics",
}

export interface ServerMessage {
    type: ServerMessageType
    // @SuppressWarnings("optional-interface-property")
    sessionId?: string
    data: StatusMessageData | jsonx.JsonElement | TextMessageData | ErrorMessageData | DoneMessageData
}

export class LocationData {
    latitude: number = 0
    longitude: number = 0
    description?: string
}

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
 * SMARTY Interactive WebSocket Stream (Platform-neutral)
 *
 * Connects to SMARTY WebSocket server and implements Reader<jsonx.JsonElement>
 * and Writer<jsonx.JsonElement> interfaces for bidirectional communication.
 * Uses WebSocketStreamInterface from arktsx.http-client for platform compatibility.
 *
 * Usage:
 *   const stream = new SmartyInteractiveStream("ws://localhost:4000/smarty/ws")  // or ws://localhost:4000/smarty/ws/calculator for plugin-specific endpoint
 *   await stream.connect(llmConfig, userQuery, options)
 *   SurfacesFromReader(stream, stream)
 */
export class SmartyInteractiveStream implements InteractiveStream {
    private ws: WebSocketStreamInterface | undefined
    private url: string
    private sessionId: string | undefined
    private smartySessionId: string | undefined
    private disposed: boolean = false
    private httpClient: HttpClient
    private sessionEnded: boolean = false
    private jsonReader: JsonAccumulatingReader | undefined
    private readonly instanceId: string
    private static instanceCounter: int = 0
    private readCallCount: int = 0
    private debug: boolean
    private llmConfig: LLMConfig | undefined
    private options: RequestOptions | undefined
    private visionKey: string | undefined
    private imageGenKey: string | undefined
    private reconnectAttempts: int = 0
    private static readonly MAX_RECONNECT_ATTEMPTS: int = 20
    private static readonly BASE_RECONNECT_DELAY_MS: int = 1000
    private static readonly MAX_RECONNECT_DELAY_MS: int = 30000
    private lastLocation: LocationData | undefined
    // Promise-based signal for read() to wait for reconnection without blocking the event loop.
    // When sendQuery()/sendAction() reconnect, they resolve this promise to wake up read().
    private reconnectResolve: ((value: undefined) => void) | undefined = undefined
    // Shared in-flight reconnection attempt, see tryReconnect().
    private reconnectInFlight: Promise<boolean> | undefined = undefined
    // Suspending-delay dispatcher for backoff waits (created lazily, one per stream).
    private delayDispatcher: Dispatcher | undefined = undefined
    onSubmitQuery: ((text: string) => void) | undefined = undefined
    onServiceMessage: ((data: jsonx.JsonElement) => void) | undefined = undefined
    /**
     * The server asks the client to judge a surface's aesthetics once its UI
     * stream has finished (a `request_aesthetics` message). Clients without an
     * aesthetics judge leave it unset and simply ignore the message.
     */
    onRequestAesthetics: ((surfaceId: string) => void) | undefined = undefined
    onMessageSent: ((charsCount: int) => void) | undefined = undefined
    /**
     * The server could not reach its LLM (bad key, unknown model, exhausted
     * budget, a gateway that is down). Unlike every other error frame this one is
     * NOT fatal to the connection: the problem is the endpoint's, so reconnecting
     * to smarty fixes nothing and costs the user the conversation they are in.
     * The failure is handed to the app to show, and the session stays up.
     */
    onLlmError: ((code: string, message: string) => void) | undefined = undefined
    /**
     * The model's own prose, for a turn that renders no UI.
     *
     * The server sends this as the only account such a turn has of itself — the
     * clarification, the summary, the "here is what I found". Read and dropped
     * when nothing is listening, which leaves the user looking at a question
     * followed by silence.
     */
    onAssistantText: ((text: string) => void) | undefined = undefined
    deixisContextProvider: () => string = () => ""
    /**
     * Optional client identification merged into the init message's data as
     * `client` — e.g. a billboard sets {type:"billboard", screen:{...}}. Absent
     * field = current behavior (no client info sent).
     */
    clientInfo: jsonx.JsonElement | undefined = undefined
    /**
     * The most recent ui_update payload per surfaceId, serialized as received —
     * the raw A2UI commands that rendered each surface. Observability hook for
     * tooling (e.g. the billboard's aesthetics dumps) that needs the exact
     * component tree a judgement was made against. Populated only while
     * captureSurfaceJson is on — the per-message stringify of the whole
     * component tree is wasted work unless a consumer actually reads this.
     */
    readonly lastSurfaceJson: Map<string, string> = new Map<string, string>()
    /**
     * Whether arriving ui_update payloads are serialized into lastSurfaceJson.
     * Off by default; a consumer that needs the capture opts in (the billboard
     * turns it on together with BILLBOARD_AESTHETICS_DUMP).
     */
    captureSurfaceJson: boolean = false

    constructor(url: string, httpClient: HttpClient, debug: boolean = false) {
        this.url = url
        this.debug = debug
        this.httpClient = httpClient
        this.instanceId = `smarty_${SmartyInteractiveStream.instanceCounter++}`
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Constructor with url: ${url}`)
    }

    private stringToDataBuffer(s: string): DataBuffer {
        const maxSize = s.length * 4 // worst-case UTF-8
        const directBuf = new DirectBuffer(maxSize)
        const written = Libc.stringToData(s, directBuf.address(), 0, maxSize)
        const resultBuf = new DirectBuffer(written)
        resultBuf.copyFrom(directBuf, 0, 0, written)
        directBuf.close()
        return resultBuf
    }

    /**
     * Connect to SMARTY WebSocket server and send init message (without query)
     */
    async connect(
        llmConfig: LLMConfig,
        options?: RequestOptions,
        visionKey?: string,
        imageGenKey?: string
    ): Promise<void> {
        // @SuppressWarnings("implicit-truthiness")
        if (this.ws && this.reconnectAttempts === 0) {
            throw new Error("Already connected")
        }

        // Store config for reconnection
        this.llmConfig = llmConfig
        this.options = options
        if (visionKey !== undefined) {
            this.visionKey = visionKey
        }
        if (imageGenKey !== undefined) {
            this.imageGenKey = imageGenKey
        }

        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Connecting to ${this.url}`)
        try {
            const client = this.httpClient
            const ws = await client.WebSocket(this.url)
            this.ws = ws

            // Create JSON reader for parsing WebSocket messages
            this.jsonReader = new JsonAccumulatingReader(new StringReader(ws))

            // Reset reconnection attempts on successful connection
            this.reconnectAttempts = 0

            // Send init message (without user query)
            const initMessageObj = new jsonx.JsonElement()
            initMessageObj.setElement('type', jsonx.JsonElement.createString('init'))
            // Optionally include sessionId if we have one (for reconnection)
            if (this.sessionId !== undefined) {
                initMessageObj.setElement('sessionId', jsonx.JsonElement.createString(this.sessionId as string))
            }
            const dataObj = new jsonx.JsonElement()
            const llmJson: jsonx.JsonElement = this.llmConfigToJsonElement(llmConfig)
            const opts: RequestOptions = options !== undefined ? options : { stream: true, respond: ResponseMode.A2UI }
            const optionsJson: jsonx.JsonElement = this.requestOptionsToJsonElement(opts)
            dataObj.setElement('llm', llmJson)
            dataObj.setElement('options', optionsJson)
            if (this.visionKey !== undefined && this.visionKey!.length > 0) {
                dataObj.setElement('visionKey', jsonx.JsonElement.createString(this.visionKey!))
            }
            if (this.imageGenKey !== undefined && this.imageGenKey!.length > 0) {
                dataObj.setElement('imageGenKey', jsonx.JsonElement.createString(this.imageGenKey!))
            }
            // The per-variant models and endpoint overrides travel in the deixis
            // context, which the server merges as messages arrive — too late for a
            // session whose first action is a command (/image, /describe): its
            // daemon env would be built from server defaults, i.e. the old model
            // against the new endpoint. Seed the same context at init.
            const initDeixis: string = this.deixisContextProvider()
            if (initDeixis.length > 0) {
                dataObj.setElement('deixis', jsonx.JsonElement.createString(initDeixis))
            }
            if (this.clientInfo !== undefined) {
                dataObj.setElement('client', this.clientInfo!)
            }
            initMessageObj.setElement('data', dataObj)
            // Debug: log JSON type and verify structure
            if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] initMessageObj type: ${initMessageObj.jsonType}`)
            // Use ArkTS's JsonElement serialization
            const messageStr = JSON.stringifyJsonElement(initMessageObj)
            if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Sending init message (length: ${messageStr.length})`)
            const buffer = this.stringToDataBuffer(messageStr)
            try {
                await ws.write(buffer, 0, buffer.length())
            } finally {
                buffer.close()
            }
            if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Sent init message`)
            const cb0 = this.onMessageSent
            if (cb0) cb0(messageStr.length)
            // Wake a read() that parked before the connection existed. Only
            // sendQuery()/sendAction() used to signal reconnection — a client
            // that only listens (e.g. a billboard) would leave its read loop
            // asleep forever with the reader never consuming the stream.
            this.notifyReconnected()
        } catch (error) {
            if (this.debug) console.error(`[SmartyInteractiveStream#${this.instanceId}] Error in connect: ${error}`)
            // Clean up partial connection state, but don't dispose the stream.
            // This allows subsequent sendQuery()/sendAction() calls to retry reconnection.
            this.cleanupConnection()
            throw error
        }
    }

    /**
     * Send a user query as an action message
     */
    async sendQuery(query: string, surfaceId?: string, statusSurfaceId?: string): Promise<void> {
        let ws = this.ws
        // @SuppressWarnings("implicit-truthiness")
        if (!ws || this.disposed) {
            if (this.llmConfig === undefined) {
                throw new Error("Not connected")
            }
            // Allow reconnection: reset state that may have been set by failed connect()
            this.disposed = false
            this.sessionEnded = false
            this.reconnectAttempts = 0
            // Try to reconnect
            const reconnected = await this.tryReconnect()
            if (!reconnected) {
                throw new Error("Not connected")
            }
            ws = this.ws!
            // Wake up read() loop so it can consume responses
            this.notifyReconnected()
        }

        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] sendQuery: ${query}`)

        // Send sendMessage action
        const actionMessageObj = new jsonx.JsonElement()
        actionMessageObj.setElement('type', jsonx.JsonElement.createString('action'))
        if (this.sessionId !== undefined) {
            actionMessageObj.setElement('sessionId', jsonx.JsonElement.createString(this.sessionId as string))
        }
        const dataObj = new jsonx.JsonElement()
        dataObj.setElement('name', jsonx.JsonElement.createString('sendMessage'))
        const contextObj = new jsonx.JsonElement()
        contextObj.setElement('message', jsonx.JsonElement.createString(query))
        if (surfaceId !== undefined) {
            contextObj.setElement('surfaceId', jsonx.JsonElement.createString(surfaceId))
        }
        if (statusSurfaceId !== undefined) {
            contextObj.setElement('statusSurfaceId', jsonx.JsonElement.createString(statusSurfaceId))
        }
        const deixisCtx = this.deixisContextProvider()
        if (deixisCtx.length > 0) {
            contextObj.setElement('deixis', jsonx.JsonElement.createString(deixisCtx))
        }
        dataObj.setElement('context', contextObj)
        actionMessageObj.setElement('data', dataObj)

        const messageStr = JSON.stringifyJsonElement(actionMessageObj)
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Sending query message (length: ${messageStr.length})`)
        const buffer = this.stringToDataBuffer(messageStr)
        try {
            await ws.write(buffer, 0, buffer.length())
        } finally {
            buffer.close()
        }
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Query message sent`)
        const cb1 = this.onMessageSent
        if (cb1) cb1(messageStr.length)
    }

    /**
     * Send a button action (book-flight, sort, etc.) to the server
     */
    async sendAction(actionName: string, context: Map<string, DynamicValue>): Promise<void> {
        let ws = this.ws
        // @SuppressWarnings("implicit-truthiness")
        if (!ws || this.disposed) {
            if (this.llmConfig === undefined) {
                throw new Error("Not connected")
            }
            // Allow reconnection: reset state that may have been set by failed connect()
            this.disposed = false
            this.sessionEnded = false
            this.reconnectAttempts = 0
            const reconnected = await this.tryReconnect()
            if (!reconnected) {
                throw new Error("Not connected")
            }
            ws = this.ws!
            // Wake up read() loop so it can consume responses
            this.notifyReconnected()
        }

        // Send action message
        const actionMessageObj = new jsonx.JsonElement()
        actionMessageObj.setElement('type', jsonx.JsonElement.createString('action'))
        if (this.sessionId !== undefined) {
            actionMessageObj.setElement('sessionId', jsonx.JsonElement.createString(this.sessionId as string))
        }
        const dataObj = new jsonx.JsonElement()
        dataObj.setElement('name', jsonx.JsonElement.createString(actionName))

        // Build context object using same pattern as contextToJsonElement
        const contextJson = this.contextToJsonElement(context)
        dataObj.setElement('context', contextJson)
        actionMessageObj.setElement('data', dataObj)

        const messageStr = JSON.stringifyJsonElement(actionMessageObj)
        const buffer = this.stringToDataBuffer(messageStr)
        try {
            await ws.write(buffer, 0, buffer.length())
        } finally {
            buffer.close()
        }
        const cb2 = this.onMessageSent
        if (cb2) cb2(messageStr.length)
    }

    /**
     * Send viewport resize event to the server.
     * The server uses this to size browser/VNC screenshots to match the chat window.
     */
    async sendResize(width: number, height: number): Promise<void> {
        const context = new Map<string, DynamicValue>()
        context.set('width', width)
        context.set('height', height)
        await this.sendAction('resize', context)
    }

    /**
     * Send a clearContext action to clear server-side session state.
     * Called when the user clears the chat history to reset the server's
     * conversation context (chat history, blob storage, surface tracking).
     */
    async sendClearContext(): Promise<void> {
        const context = new Map<string, DynamicValue>()
        await this.sendAction('clearContext', context)
    }

    /**
     * Send user location update to the server.
     * The server uses this to provide location-aware responses.
     * Location is stored and automatically resent after reconnection.
     */
    async sendLocation(latitude: number, longitude: number, description?: string): Promise<void> {
        const loc: LocationData = new LocationData()
        loc.latitude = latitude
        loc.longitude = longitude
        if (description !== undefined) {
            loc.description = description
        }
        this.lastLocation = loc
        const context = new Map<string, DynamicValue>()
        context.set('latitude', latitude)
        context.set('longitude', longitude)
        if (description !== undefined) {
            context.set('description', description)
        }
        await this.sendAction('location', context)
    }

    /**
     * Convenience method: connect and send query in one call (backward compatible)
     */
    async connectWithQuery(
        llmConfig: LLMConfig,
        userQuery: string,
        options?: RequestOptions
    ): Promise<void> {
        await this.connect(llmConfig, options)
        await this.sendQuery(userQuery)
    }

    private llmConfigToJsonElement(llm: LLMConfig): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        obj.setElement('endpoint', jsonx.JsonElement.createString(llm.endpoint))
        obj.setElement('key', jsonx.JsonElement.createString(llm.key))
        obj.setElement('model', jsonx.JsonElement.createString(llm.model))
        const params = llm.parameters
        if (params !== undefined) {
            const paramsObj = new jsonx.JsonElement()
            const temperature = params.temperature
            if (temperature !== undefined) {
                paramsObj.setElement('temperature', jsonx.JsonElement.createDouble(temperature))
            }
            const maxTokens = params.max_tokens
            if (maxTokens !== undefined) {
                paramsObj.setElement('max_tokens', jsonx.JsonElement.createDouble(maxTokens))
            }
            const topP = params.top_p
            if (topP !== undefined) {
                paramsObj.setElement('top_p', jsonx.JsonElement.createDouble(topP))
            }
            obj.setElement('parameters', paramsObj)
        }
        return obj
    }

    private userDataToJsonElement(user: UserData): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        obj.setElement('query', jsonx.JsonElement.createString(user.query))
        return obj
    }

    private requestOptionsToJsonElement(options: RequestOptions): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        const stream = options.stream
        if (stream !== undefined) {
            obj.setElement('stream', jsonx.JsonElement.createBoolean(stream))
        }
        const tools = options.tools
        if (tools !== undefined) {
            const toolsArray = tools.map(tool => jsonx.JsonElement.createString(tool))
            obj.setElement('tools', jsonx.JsonElement.createArray(toolsArray))
        }
        const cache = options.cache
        if (cache !== undefined) {
            obj.setElement('cache', jsonx.JsonElement.createBoolean(cache))
        }
        const cacheTtl = options.cache_ttl
        if (cacheTtl !== undefined) {
            obj.setElement('cache_ttl', jsonx.JsonElement.createDouble(cacheTtl))
        }
        const maxTokens = options.max_tokens
        if (maxTokens !== undefined) {
            obj.setElement('max_tokens', jsonx.JsonElement.createDouble(maxTokens))
        }
        const temperature = options.temperature
        if (temperature !== undefined) {
            obj.setElement('temperature', jsonx.JsonElement.createDouble(temperature))
        }
        const respond = options.respond
        if (respond !== undefined) {
            obj.setElement('respond', jsonx.JsonElement.createString(respond.valueOf()))
        }
        return obj
    }

    private contextToJsonElement(context: Map<string, DynamicValue>): jsonx.JsonElement {
        const obj = new jsonx.JsonElement({})
        // forEach: pair-indexed `entry[0]`/`entry[1]` triggers inserted casts.
        context.forEach((value: DynamicValue, key: string): void => {
            obj.setElement(key, DynamicParser.serializeDynamicValue(value))
        })
        return obj
    }

    private processMessage(element: jsonx.JsonElement): jsonx.JsonElement | undefined {
        // Check if element is a JSON object
        if (element.jsonType !== jsonx.JsonType.JsonObject) {
            if (this.debug) console.error(`[SmartyInteractiveStream#${this.instanceId}] Message is not a JSON object`)
            return undefined
        }
        const typeElem = element.tryGetElement('type')
        if (!typeElem || typeElem.jsonType !== jsonx.JsonType.JsonString) {
            if (this.debug) console.error(`[SmartyInteractiveStream#${this.instanceId}] Missing or invalid type field`)
            return undefined
        }
        const type = typeElem.asString()
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Received: ${type}`)
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Raw message: ${JSON.stringifyJsonElement(element)}`)
        const data = element.tryGetElement('data')
        const sessionIdElem = element.tryGetElement('sessionId')
        const sessionId = sessionIdElem !== undefined && sessionIdElem.jsonType === jsonx.JsonType.JsonString ? sessionIdElem.asString() : undefined

        switch (type) {
            case 'status':
                if (data !== undefined && data.jsonType === jsonx.JsonType.JsonObject) {
                    const statusElem = data.tryGetElement('status')
                    if (statusElem !== undefined && statusElem.jsonType === jsonx.JsonType.JsonString) {
                        const status = statusElem.asString()
                        if (status === 'connected') {
                            this.sessionId = sessionId
                        } else if (status === 'session_created') {
                            const smartySessionIdElem = data.tryGetElement('smartySessionId')
                            if (smartySessionIdElem !== undefined && smartySessionIdElem.jsonType === jsonx.JsonType.JsonString) {
                                this.smartySessionId = smartySessionIdElem.asString()
                                if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] SMARTY session created: ${this.smartySessionId}`)
                            }
                        }
                    }
                }
                return undefined
            case 'ui':
            // fallthrough
            case 'ui_update':
                // data should be A2UI JSON element
                if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] UI update: ${data ? JSON.stringifyJsonElement(data) : 'null'}`)
                if (data !== undefined && data.jsonType === jsonx.JsonType.JsonObject) {
                    const versionElem = data.tryGetElement('version')
                    if (versionElem !== undefined && versionElem.jsonType === jsonx.JsonType.JsonString) {
                    }
                    // Keep the raw A2UI commands per surface for observability
                    // consumers (see lastSurfaceJson) — only when a consumer
                    // opted in, so the default path never pays the stringify.
                    const updateElem = data.tryGetElement('updateComponents')
                    // @SuppressWarnings("implicit-truthiness")
                    if (this.captureSurfaceJson && updateElem && updateElem.jsonType === jsonx.JsonType.JsonObject) {
                        const surfaceIdElem = updateElem.tryGetElement('surfaceId')
                        if (surfaceIdElem !== undefined && surfaceIdElem.jsonType === jsonx.JsonType.JsonString) {
                            this.lastSurfaceJson.set(surfaceIdElem.asString(), JSON.stringifyJsonElement(data))
                        }
                    }
                }
                return data
            case 'text':
                if (data !== undefined && data.jsonType === jsonx.JsonType.JsonObject) {
                    const textElem = data.tryGetElement('text')
                    if (textElem !== undefined && textElem.jsonType === jsonx.JsonType.JsonString) {
                        const text = textElem.asString()
                        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Text: ${text}`)
                        // Read the callback out first, as the other callbacks do:
                        // the app may clear it while we are inside this frame.
                        const handler = this.onAssistantText
                        if (handler !== undefined) {
                            handler(text)
                        }
                    }
                }
                return undefined
            case 'error':
                if (data !== undefined && data.jsonType === jsonx.JsonType.JsonObject) {
                    let errorCode: string = 'unknown'
                    let errorMessage: string = 'Unknown error'

                    // Check for server format: data.error object with type and message
                    const errorElem = data.tryGetElement('error')
                    if (errorElem !== undefined && errorElem.jsonType === jsonx.JsonType.JsonObject) {
                        const typeElem = errorElem.tryGetElement('type')
                        const messageElem = errorElem.tryGetElement('message')
                        if (typeElem !== undefined && typeElem.jsonType === jsonx.JsonType.JsonString) {
                            errorCode = typeElem.asString()
                        }
                        if (messageElem !== undefined && messageElem.jsonType === jsonx.JsonType.JsonString) {
                            errorMessage = messageElem.asString()
                        }
                    } else {
                        // Check for old format: data.code and data.message directly
                        const codeElem = data.tryGetElement('code')
                        const messageElem = data.tryGetElement('message')
                        if (codeElem !== undefined && codeElem.jsonType === jsonx.JsonType.JsonString) {
                            errorCode = codeElem.asString()
                        }
                        if (messageElem !== undefined && messageElem.jsonType === jsonx.JsonType.JsonString) {
                            errorMessage = messageElem.asString()
                        }
                    }

                    if (this.debug) console.error(`[SmartyInteractiveStream#${this.instanceId}] Error: ${errorCode}: ${errorMessage}`)
                    if (errorCode === LLM_ERROR_TYPE) {
                        // Read the callback out first, as the other callbacks do:
                        // the app may clear it while we are inside this frame.
                        const handler = this.onLlmError
                        if (handler !== undefined) {
                            handler(errorCode, errorMessage)
                            // Absorbed only because somebody is showing it. An app
                            // with no handler has nowhere to put this, and dropping
                            // it there would turn a reported failure into a screen
                            // that simply stops — the case this frame exists to end.
                            return undefined
                        }
                    }
                    // Throw error so it propagates to caller
                    throw new Error(`${errorCode}: ${errorMessage}`)
                }
                return undefined
            case 'done':
                if (data !== undefined && data.jsonType === jsonx.JsonType.JsonObject) {
                    const smartySessionIdElem = data.tryGetElement('smartySessionId')
                    if (smartySessionIdElem !== undefined && smartySessionIdElem.jsonType === jsonx.JsonType.JsonString) {
                        const smartySessionId = smartySessionIdElem.asString()
                        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Done: SMARTY session ${smartySessionId}`)
                        // Note: done signals end of LLM response, but don't dispose - allow more queries
                    }
                }
                return undefined
            case 'submit_query':
                if (data !== undefined && data.jsonType === jsonx.JsonType.JsonObject) {
                    const textElem = data.tryGetElement('text')
                    if (textElem !== undefined && textElem.jsonType === jsonx.JsonType.JsonString) {
                        const text = textElem.asString()
                        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Submit query from server: "${text}"`)
                        const cb = this.onSubmitQuery
                        if (cb) {
                            cb(text)
                        }
                    }
                }
                return undefined
            case 'service':
                if (data !== undefined && data.jsonType === jsonx.JsonType.JsonObject) {
                    if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Service message: ${JSON.stringifyJsonElement(data)}`)
                    const cb = this.onServiceMessage
                    if (cb) {
                        cb(data)
                    }
                }
                return undefined
            case 'request_aesthetics':
                if (data !== undefined && data.jsonType === jsonx.JsonType.JsonObject) {
                    const surfaceElem = data.tryGetElement('surfaceId')
                    if (surfaceElem !== undefined && surfaceElem.jsonType === jsonx.JsonType.JsonString) {
                        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Request aesthetics: ${surfaceElem.asString()}`)
                        const cb = this.onRequestAesthetics
                        if (cb) {
                            cb(surfaceElem.asString())
                        }
                    }
                }
                return undefined
            default:
                if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Unknown message type: ${type}`)
                return undefined
        }
    }

    // Reader interface implementation
    async read(): Promise<jsonx.JsonElement | undefined> {
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] READ OF INTERACTIVE (call count: ${++this.readCallCount})`)
        if (this.disposed) {
            if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Already disposed`)
            return undefined
        }
        if (this.sessionEnded) {
            if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Session ended`)
            return undefined
        }

        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Starting read loop`)
        while (true) {
            let jsonReader = this.jsonReader
            if (!jsonReader) {
                // No connection - wait for sendQuery()/sendAction() to reconnect.
                // This is an async wait that doesn't block the event loop.
                if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] No connection, waiting for reconnect...`)
                await new Promise<undefined>((resolve: (value: undefined) => void) => {
                    this.reconnectResolve = resolve
                })
                // Reconnected - check again
                jsonReader = this.jsonReader
                if (!jsonReader) {
                    if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Still no connection after reconnect signal`)
                    return undefined
                }
            }

            try {
                const element = await jsonReader.read()
                if (element === undefined) {
                    // End of stream - server disconnected
                    if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] End of stream from jsonReader`)
                    this.cleanupConnection()
                    // Drive reconnection ourselves: read-only clients (e.g. a
                    // billboard) never write, so no sendQuery()/sendAction()
                    // will ever trigger it. Fall back to the parked wait when
                    // attempts are exhausted, preserving write-driven recovery.
                    const reconnected = await this.tryReconnect()
                    if (!reconnected) {
                        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Waiting for reconnect after disconnect...`)
                        await new Promise<undefined>((resolve: (value: undefined) => void) => {
                            this.reconnectResolve = resolve
                        })
                    }
                    // Retry with new connection
                    continue
                }
                if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] await retunred`)
                const result = this.processMessage(element)
                if (result !== undefined) {
                    // ui_update returned JsonElement
                    if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] End read loop`)
                    return result
                }
                // other message types processed, continue loop
                if (this.sessionEnded) {
                    if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Session ended`)
                    return undefined
                }
            } catch (e) {
                if (this.debug) console.error(`[SmartyInteractiveStream#${this.instanceId}] Read error: ${e}`)
                this.cleanupConnection()
                // Same as the EOF path: reconnect ourselves for read-only
                // clients, park for write-driven recovery when attempts run out.
                const reconnected = await this.tryReconnect()
                if (!reconnected) {
                    if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Waiting for reconnect after error...`)
                    await new Promise<undefined>((resolve: (value: undefined) => void) => {
                        this.reconnectResolve = resolve
                    })
                }
                // Retry with new connection
                continue
            }
        }
    }

    // Writer interface implementation
    async write(element: jsonx.JsonElement): Promise<int> {
        let ws = this.ws
        // @SuppressWarnings("implicit-truthiness")
        if (!ws || this.disposed) {
            if (this.llmConfig === undefined) {
                throw new Error("Not connected")
            }
            // Allow reconnection: reset state that may have been set by failed connect()
            this.disposed = false
            this.sessionEnded = false
            this.reconnectAttempts = 0
            const reconnected = await this.tryReconnect()
            if (!reconnected) {
                throw new Error("Not connected")
            }
            ws = this.ws!
            // Wake up read() loop so it can consume responses
            this.notifyReconnected()
        }

        // Parse JsonElement to ServerAction
        const action = ServerAction.fromJSON(element)
        if (action === undefined) {
            if (this.debug) console.warn(`[SmartyInteractiveStream#${this.instanceId}] failed to parse ServerAction from JSON`)
            return 0
        }

        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] write: Server action: ${action.name}`)

        // Convert ServerAction to action message
        const actionMessageObj = new jsonx.JsonElement()
        actionMessageObj.setElement('type', jsonx.JsonElement.createString('action'))
        // Include sessionId if we have one
        if (this.sessionId !== undefined) {
            actionMessageObj.setElement('sessionId', jsonx.JsonElement.createString(this.sessionId as string))
        }
        const dataObj = new jsonx.JsonElement()
        dataObj.setElement('name', jsonx.JsonElement.createString(action.name))
        // Always include context (contextToJsonElement adds dummy property when empty)
        const contextJson = this.contextToJsonElement(action.context)
        dataObj.setElement('context', contextJson)
        actionMessageObj.setElement('data', dataObj)
        // Debug: log JSON type
        const messageStr = JSON.stringifyJsonElement(actionMessageObj)
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Sending action message (length: ${messageStr.length})`)
        const buffer = this.stringToDataBuffer(messageStr)
        try {
            await ws.write(buffer, 0, buffer.length())
        } finally {
            buffer.close()
        }
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] action message sent`)
        const cb3 = this.onMessageSent
        if (cb3) cb3(messageStr.length)
        // Return approximate bytes written
        return buffer.length()
    }

    close(): void {
        this.dispose()
    }

    /**
     * Notify the read() loop that reconnection succeeded.
     * Resolves the promise that read() is awaiting, so it resumes consuming messages.
     */
    private notifyReconnected(): void {
        const resolve = this.reconnectResolve
        if (resolve) {
            this.reconnectResolve = undefined
            resolve(undefined)
        }
    }

    /**
     * Clean up stale WebSocket connection (without marking as disposed)
     */
    private cleanupConnection(): void {
        this.jsonReader?.close()
        this.jsonReader = undefined
        const ws = this.ws
        // @SuppressWarnings("implicit-truthiness")
        if (ws) {
            try { ws.close() } catch (_) {}
            this.ws = undefined
        }
    }

    /**
     * Attempt to reconnect with exponential backoff.
     * Returns true if reconnection succeeded, false otherwise.
     * Concurrent callers (the read loop may drive reconnection while a
     * write arrives) share a single in-flight attempt — two parallel
     * connect() calls would race on this.ws and leak a websocket.
     */
    private async tryReconnect(): Promise<boolean> {
        if (this.reconnectInFlight !== undefined) {
            return await this.reconnectInFlight!
        }
        this.reconnectInFlight = this.reconnectOnce()
        try {
            return await this.reconnectInFlight!
        } finally {
            this.reconnectInFlight = undefined
        }
    }

    private async reconnectOnce(): Promise<boolean> {
        if (this.disposed || this.llmConfig === undefined) {
            return false
        }

        if (this.reconnectAttempts >= SmartyInteractiveStream.MAX_RECONNECT_ATTEMPTS) {
            if (this.debug) console.error(`[SmartyInteractiveStream#${this.instanceId}] Max reconnection attempts reached`)
            return false
        }

        this.reconnectAttempts++
        const delay = Double.toInt(Math.min(
            SmartyInteractiveStream.BASE_RECONNECT_DELAY_MS * Math.pow(2, this.reconnectAttempts - 1),
            SmartyInteractiveStream.MAX_RECONNECT_DELAY_MS
        ))
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Reconnecting attempt ${this.reconnectAttempts} in ${delay}ms`)

        // Wait before reconnecting. A blocking usleep here would stall the
        // coroutine worker this read loop runs on — freezing everything that
        // shares the dispatcher (rotator dwell, autoplay, animations) for the
        // whole backoff window — so delay() suspends instead.
        if (this.delayDispatcher === undefined) {
            const waiter = PipeWaiter.create()
            this.delayDispatcher = waiter === undefined ? undefined : new Dispatcher(waiter, undefined, undefined)
        }
        // Local binding: ArkTS does not smart-cast field access after the check.
        const delayDispatcher = this.delayDispatcher
        if (delayDispatcher !== undefined) {
            await delayDispatcher.delay(delay)
        } else {
            // Dispatcher unavailable (PipeWaiter.create failed) — a rare
            // path; block rather than spin hot retries.
            usleep(delay * 1000)
        }

        if (this.disposed) {
            return false
        }

        try {
            await this.connect(this.llmConfig!, this.options, this.visionKey, this.imageGenKey)
            if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] Reconnected successfully`)
            // Resend location after reconnection so server has it in new session
            if (this.lastLocation !== undefined) {
                const loc = this.lastLocation!
                try {
                    const context = new Map<string, DynamicValue>()
                    context.set('latitude', loc.latitude)
                    context.set('longitude', loc.longitude)
                    if (loc.description !== undefined) {
                        context.set('description', loc.description!)
                    }
                    await this.sendAction('location', context)
                } catch (_) {
                    // Location resend is best-effort
                }
            }
            return true
        } catch (e) {
            if (this.debug) console.error(`[SmartyInteractiveStream#${this.instanceId}] Reconnection failed: ${e}`)
            return false
        }
    }

    dispose(): void {
        this.disposed = true
        this.sessionEnded = true
        this.reconnectAttempts = SmartyInteractiveStream.MAX_RECONNECT_ATTEMPTS // Prevent reconnection
        this.jsonReader?.close()
        this.jsonReader = undefined
        const ws = this.ws
        // @SuppressWarnings("implicit-truthiness")
        if (ws) {
            ws.close()
            this.ws = undefined
        }
        if (this.debug) console.log(`[SmartyInteractiveStream#${this.instanceId}] disposed`)
    }

}
