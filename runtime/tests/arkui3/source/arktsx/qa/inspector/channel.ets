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

// Grasp viewer channel for the qa inspector.
//
// The grasp server already exposes a purpose-built inspect channel at
// `ws://<host>:<port>/view/<device>/ws` (grasp/server/src/server/viewer-server.ts):
// a WebSocket client receives `info`, sends `{action, params}` and gets
// `{type:"response", data}` back, with every action routed to the target
// device's session via sendToolCallToWSDevice. The inspector is exactly such
// a client — the CDP-client role — while the inspected app needs zero extra
// code beyond its normal grasp connection.
//
// Responses carry no request id, so requests are strictly serialized here.

import { Dispatcher, DirectBuffer, StringWriter, ByteStream, DataBuffer, base64DecodeToBuffer, writeFileSync, Process } from "arktsx.io"
import { OutI32 } from "arktsx.utils"
import {
    HttpClientInterface,
    WebSocketStreamInterface,
    RequestOptions,
    HttpResponse
} from "arktsx.http-client"
import { Data, Image } from "arktsx.graphics"
import { makeSkoalaImagePainter } from "arktsx.ui"
import { InspectorConnection, InspectorModel, ScreenshotFrame } from "./model"

const REQUEST_TIMEOUT_MS: int = 15000
/** Grace after a forwarded click before re-pulling tree + screenshot: the
    click reply only acknowledges injection, not the target's redraw, so an
    immediate refresh would race the pre-click frame. */
const CLICK_REFRESH_DELAY_MS: int = 250
const RECEIVE_BUFFER_BYTES: int = 65536
const MAX_DOWNLOAD_CHARS: int = 8 * 1024 * 1024
// WS text frames carry screenshots (base64 JPEG inside JSON), which reach
// ~1 MB — but the peer is the grasp server, and a hostile or MITM'd one can
// stream an unterminated JSON object forever. Cap the accumulated buffer:
// drop it and let the request timeout surface the failure, instead of OOM.
const MAX_WS_MESSAGE_CHARS: int = 32 * 1024 * 1024
const HTTP_STEP_TIMEOUT_MS: int = 10000
/** Perf is polled on this cadence to drive the live FPS graph. */
const PERF_POLL_INTERVAL_MS: int = 1000
const OFFLINE_HINT: string =
    "offline fixture — type target@host:port above and press Connect (or launch with GRASP_PROXY)"

// WebSocketStreamInterface does not extend ByteStream on every platform, so
// adapt it the same way the framework's GraspAdaptor does.
class WebSocketByteStreamAdapter implements ByteStream {
    private readonly wsStream: WebSocketStreamInterface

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

interface PendingRequest {
    action: string
    params: jsonx.JsonElement | undefined
    resolve: (text: string) => void
    reject: (error: Error) => void
}

export class InspectorChannel {
    private readonly model: InspectorModel
    private readonly dispatcher: Dispatcher
    private readonly client: HttpClientInterface
    // Server/target are mutable: the toolbar's Connect button and device
    // chips retarget the same channel object (swapping object identity across
    // a @memo boundary defeats the memo plugin's variable wrapping).
    private host: string
    private port: int
    private targetName: string
    /** Our own device name on the server — auto-pick skips it (self-inspection
        is reachable by asking for it explicitly, not by falling into it). */
    private ownName: string = "inspector"
    private authKey: string | undefined

    private stream: WebSocketStreamInterface | undefined = undefined
    private writer: StringWriter | undefined = undefined
    private pending: PendingRequest | undefined = undefined
    private readonly queue: PendingRequest[] = []
    private partial: string = ""
    private timeoutHandle: int | undefined = undefined
    private perfPollHandle: int | undefined = undefined
    private closed: boolean = false
    /** False for the placeholder instance used when no GRASP_PROXY is set.
        The channel object is never optional — an optional service crossing a
        @memo boundary defeats the memo plugin's variable wrapping. */
    private configured: boolean = false

    private constructor(
        model: InspectorModel,
        dispatcher: Dispatcher,
        client: HttpClientInterface,
        host: string,
        port: int,
        targetName: string,
        authKey: string | undefined
    ) {
        this.model = model
        this.dispatcher = dispatcher
        this.client = client
        this.host = host
        this.port = port
        this.targetName = targetName
        this.authKey = authKey
    }

    /** A channel that starts unconfigured; `applyServerUrl` (Connect button,
        or GRASP_PROXY at launch) gives it a server to dial. Keeps the shell
        alive in offline fixture mode until then. */
    static offline(model: InspectorModel, dispatcher: Dispatcher, client: HttpClientInterface): InspectorChannel {
        return new InspectorChannel(model, dispatcher, client, "", 0, "", undefined)
    }

    /** Parse "host:port" or "name[@key]@host:port" (optional "?key="; an
        optional "scheme://" prefix is accepted and ignored) and adopt it as
        the server to talk to. Tears down any live viewer session.
        Returns false on a malformed URL. */
    applyServerUrl(url: string): boolean {
        const parts = parseServerUrl(url)
        if (parts === undefined) {
            return false
        }
        this.resetStreams()
        this.host = parts.host
        this.port = parts.port
        this.targetName = parts.name
        this.authKey = parts.authKey
        this.configured = true
        this.model.devices.value = []
        return true
    }

    /** Connect-button entry point: adopt `url` and run the full startup flow. */
    connectToServer(url: string): Promise<void> {
        if (!this.applyServerUrl(url)) {
            this.model.statusText.value = `invalid server URL "${url}" — expected host:port or name@host:port`
            return Promise.resolve()
        }
        return this.startup()
    }

    /** List the server's devices (the same `list_devices` command the grasp
        CLI's `list` command calls), pick a target — the URL's device name if
        it is registered, else the first device — then open the viewer channel
        and pull a dump. A no-op on the unconfigured offline placeholder. */
    async startup(): Promise<void> {
        if (this.closed || !this.configured) {
            return
        }
        this.model.statusText.value = `listing devices on ${this.host}:${this.port}…`
        let names: string[] = []
        try {
            names = await this.listDevicesOnServer()
        } catch (e) {
            this.model.connection.value = InspectorConnection.Failed
            this.model.statusText.value = `device list failed: ${e.message}`
            // Mirrored to stdout: a failed initial connect otherwise leaves no
            // trace outside the window (the h46/h50 "silently offline" cases).
            console.log(`[QA-INSPECTOR] device list failed: ${e.message}`)
            return
        }
        this.model.devices.value = names
        const pick = this.pickDevice(names)
        if (pick === undefined) {
            this.model.connection.value = InspectorConnection.Offline
            this.model.statusText.value = `no devices registered on ${this.host}:${this.port} — start one and press Connect`
            console.log(`[QA-INSPECTOR] no devices registered on ${this.host}:${this.port}`)
            return
        }
        this.targetName = pick
        try {
            await this.connect()
            await this.requestScreen()
            await this.requestScreenshot()
            await this.requestPerf()
        } catch (e) {
            console.log(`[QA-INSPECTOR] startup connect failed: ${e.message}`)
        }
    }

    /** Override the preferred target device (QA_INSPECT_TARGET at launch);
        startup() picks it when the server lists it. */
    preferDevice(name: string): void {
        if (name.length > 0) {
            this.targetName = name
        }
    }

    /** Our own registration name on the grasp server (the runtime default is
        "inspector"); pickDevice() skips it when auto-picking a target. */
    setOwnName(name: string): void {
        if (name.length > 0) {
            this.ownName = name
        }
    }

    /** Switch the viewer session to another device on the same server. */
    selectDevice(name: string): void {
        if (this.closed || !this.configured || name.length === 0) {
            return
        }
        this.targetName = name
        this.resetStreams()
        this.connect().then((): void => {
            this.requestScreen()
            this.requestScreenshot()
            this.requestPerf()
        }).catch((e: Error): void => {
            // Named, not swallowed: the switch failed — surface why (the
            // status line shows the stale connection if the UI misses this).
            console.log(`[QA-INSPECTOR] device switch to '${name}' failed: ${e.message}`)
        })
    }

    private pickDevice(names: string[]): string | undefined {
        for (let i: int = 0; i < names.length; i++) {
            if (names[i] === this.targetName) {
                return names[i]
            }
        }
        // Fallback: first device that is NOT the inspector itself — landing on
        // our own name shows the inspector's chrome tree ("a tree, but not
        // from the app"). We stay a valid last resort when alone on the server.
        let fallback: string | undefined = undefined
        for (let i: int = 0; i < names.length; i++) {
            if (names[i] !== this.ownName) {
                fallback = names[i]
                break
            }
        }
        if (fallback === undefined && names.length > 0) {
            fallback = names[0]
        }
        return fallback
    }

    connect(): Promise<void> {
        if (this.closed || !this.configured) {
            if (!this.configured) {
                this.model.statusText.value = OFFLINE_HINT
            }
            return Promise.resolve()
        }
        if (this.stream !== undefined) {
            return Promise.resolve()
        }
        this.model.connection.value = InspectorConnection.Connecting
        this.model.statusText.value = `connecting to ${this.targetName} at ${this.host}:${this.port}`
        const url = `ws://${this.host}:${this.port}/view/${this.targetName}/ws`
        return this.client.WebSocket(url).then((stream: WebSocketStreamInterface): void => {
            if (this.closed) {
                stream.close().catch((e: Error): void => {
                    console.log(`[QA-INSPECTOR] close-after-connect failed: ${e.message}`)
                })
                return
            }
            this.stream = stream
            this.writer = new StringWriter(new WebSocketByteStreamAdapter(stream))
            this.model.connection.value = InspectorConnection.Live
            this.model.statusText.value = `connected — target "${this.targetName}"`
            console.log(`[QA-INSPECTOR] viewer channel open: ${url}`)
            this.startPerfPolling()
            this.receiveLoop(stream).then((): void => {
                this.handleReceiveEnded(stream, "receive loop ended")
            }).catch((e: Error): void => {
                this.handleReceiveEnded(stream, `receive loop failed: ${e.message}`)
            })
        }).catch((e: Error): void => {
            this.model.connection.value = InspectorConnection.Failed
            this.model.statusText.value = `connect failed: ${e.message}`
            throw e
        })
    }

    /** Drop the current viewer session (if any) and dial again. */
    reconnect(): Promise<void> {
        if (this.closed) {
            return Promise.resolve()
        }
        this.resetStreams()
        return this.connect()
    }

    close(): void {
        if (this.closed) {
            return
        }
        this.closed = true
        this.resetStreams()
        this.model.connection.value = InspectorConnection.Offline
    }

    private resetStreams(): void {
        this.failPending(new Error("inspector channel reset"))
        this.cancelTimeout()
        this.stopPerfPolling()
        this.partial = ""
        // The previous frame stays painted on purpose: clearing it here fed a
        // self-capture loop when switching TO this inspector (the new target
        // captures the just-blanked pane → black replaces black forever).
        // Keeping it shows the stale frame until the new session's own
        // screenshot lands, which is what DevTools do mid-switch too.
        const writer = this.writer
        this.writer = undefined
        if (writer !== undefined) {
            writer.close()
        }
        const stream = this.stream
        this.stream = undefined
        if (stream !== undefined) {
            stream.close().catch((e: Error): void => {
                console.log(`[QA-INSPECTOR] stream close failed during teardown: ${e.message}`)
            })
        }
    }

    /** Fetch a fresh semantics dump from the target (get_screen action).
        Failures land in the status line instead of the caller. */
    requestScreen(): Promise<void> {
        if (!this.configured) {
            // Offline placeholder (Refresh button, startup): keep the hint
            // instead of reporting a bogus connection failure.
            this.model.statusText.value = OFFLINE_HINT
            return Promise.resolve()
        }
        return this.request("get_screen", undefined).then((text: string): Promise<string> => {
            return this.resolveMaybeFileReference(text)
        }).then((dumpJson: string): void => {
            this.model.applyDump(dumpJson)
            this.model.statusText.value =
                `dump: ${this.model.nodeCount.value} nodes (schema v${this.model.schemaVersion.value})`
            console.log(
                `[QA-INSPECTOR] dump applied: ${this.model.nodeCount.value} nodes ` +
                `(schema v${this.model.schemaVersion.value}, ${dumpJson.length} chars)`
            )
        }).catch((e: Error): void => {
            this.model.statusText.value = `get_screen failed: ${e.message}`
            console.log(`[QA-INSPECTOR] get_screen failed: ${e.message}`)
        })
    }

    /** Pull a fresh frame from the target — the grasp `screenshot` tool over
        the viewer channel, JPEG base64 inside a text response (the binary
        get_frame pair is browser-only) — and swap it into the pane. */
    requestScreenshot(): Promise<void> {
        if (!this.configured) {
            this.model.statusText.value = OFFLINE_HINT
            return Promise.resolve()
        }
        const params = new jsonx.JsonElement()
        params.setElement("format", jsonx.JsonElement.createString("jpeg"))
        return this.request("screenshot", params).then((text: string): void => {
            const payload = parseJsonText(text)
            if (payload === undefined) {
                throw new Error("screenshot reply is not JSON")
            }
            // @SuppressWarnings("redundant-non-null-assertion")
            const error = readStringField(payload!, "error")
            if (error.length > 0) {
                throw new Error(`screenshot failed: ${error}`)
            }
            // @SuppressWarnings("redundant-non-null-assertion")
            const frame = decodeScreenshotFrame(payload!)
            if (frame === undefined) {
                throw new Error("screenshot reply carries no image")
            }
            this.model.screenshotFrame.value = frame
            console.log(`[QA-INSPECTOR] screenshot applied (${text.length} chars of reply)`)
        }).catch((e: Error): void => {
            this.model.statusText.value = `screenshot failed: ${e.message}`
            console.log(`[QA-INSPECTOR] screenshot failed: ${e.message}`)
        })
    }

    /** Pull the target's perf snapshot (the get_perf command) and format it
        into the perf panel. Same one-request contract as requestScreen.
        The panel renders aggregates only, so frames:false drops the raw
        frame series — by far the largest part of the payload. */
    requestPerf(): Promise<void> {
        if (!this.configured) {
            this.model.statusText.value = OFFLINE_HINT
            return Promise.resolve()
        }
        const params = new jsonx.JsonElement()
        params.setElement("frames", jsonx.JsonElement.createBoolean(false))
        return this.request("get_perf", params).then((text: string): void => {
            this.model.applyPerf(text)
            console.log(`[QA-INSPECTOR] perf applied (${text.length} chars of reply)`)
        }).catch((e: Error): void => {
            this.model.statusText.value = `get_perf failed: ${e.message}`
            console.log(`[QA-INSPECTOR] get_perf failed: ${e.message}`)
        })
    }

    /** Run one aesthetics assessment on the target (the assess_aesthetics
        action — the server relays the OnAestheticsServer round-trips and
        polls to completion, so this single request spans the whole cascade).
        The reply is {state, report?, repairPrompt?, error?}. */
    requestAesthetics(): Promise<void> {
        if (!this.configured) {
            this.model.statusText.value = OFFLINE_HINT
            return Promise.resolve()
        }
        const params = new jsonx.JsonElement()
        params.setElement("profile", jsonx.JsonElement.createString(this.model.aestheticsProfile.value))
        this.model.statusText.value = "assessing aesthetics…"
        return this.request("assess_aesthetics", params).then((text: string): void => {
            const payload = parseLocalJson(text)
            if (payload === undefined) {
                this.model.statusText.value = "assess_aesthetics reply is not JSON"
                return
            }
            // @SuppressWarnings("redundant-non-null-assertion")
            const error = readStringField(payload!, "error")
            if (error.length > 0) {
                this.model.statusText.value = `aesthetics failed: ${error}`
                this.model.aestheticsSummary.value = `failed: ${error}`
                return
            }
            // @SuppressWarnings("redundant-non-null-assertion")
            const state = readStringField(payload!, "state")
            if (state !== "done") {
                this.model.statusText.value = `aesthetics state: ${state}`
                this.model.aestheticsSummary.value = `state: ${state}`
                return
            }
            const report = payload.tryGetElement("report")
            if (report === undefined) {
                this.model.statusText.value = "aesthetics reply carries no report"
                return
            }
            this.model.applyAesthetics(report)
            this.model.statusText.value = "aesthetics report applied"
            console.log("[QA-INSPECTOR] aesthetics report applied")
        }).catch((e: Error): void => {
            this.model.statusText.value = `assess_aesthetics failed: ${e.message}`
            console.log(`[QA-INSPECTOR] assess_aesthetics failed: ${e.message}`)
        })
    }

    /** Poll get_perf on a fixed cadence so the FPS graph stays live. */
    startPerfPolling(): void {
        if (this.perfPollHandle !== undefined) {
            return
        }
        this.perfPollHandle = this.dispatcher.setInterval((): void => {
            if (!this.closed && this.configured) {
                this.requestPerf()
            }
        }, PERF_POLL_INTERVAL_MS)
    }

    stopPerfPolling(): void {
        if (this.perfPollHandle !== undefined) {
            this.dispatcher.clearInterval(this.perfPollHandle!)
            this.perfPollHandle = undefined
        }
    }

    /** Forward a click at target-screen coordinates to the inspected app. */
    click(x: int, y: int): void {
        if (!this.configured || this.writer === undefined) {
            this.model.lastClickStatus.value = "click failed: viewer channel not connected"
            console.log(`[QA-INSPECTOR] click (${x}, ${y}) dropped — channel not connected`)
            return
        }
        console.log(`[QA-INSPECTOR] forwarding click to target (${x}, ${y})`)
        const params = new jsonx.JsonElement()
        params.setElement("x", jsonx.JsonElement.createInteger(x))
        params.setElement("y", jsonx.JsonElement.createInteger(y))
        this.request("click", params).then((text: string): void => {
            this.model.lastClickStatus.value = `click ok (${x}, ${y}) ${summarizeText(text)}`
            console.log(`[QA-INSPECTOR] click (${x}, ${y}) ok: ${summarizeText(text)}`)
            // The target's UI changed state — pull a fresh dump and screenshot
            // (same pair the Refresh button fires) once the redraw has landed.
            this.dispatcher.setTimeout((): void => {
                if (this.closed) {
                    return
                }
                this.requestScreen()
                this.requestScreenshot()
                this.requestPerf()
            }, CLICK_REFRESH_DELAY_MS)
        }).catch((e: Error): void => {
            this.model.lastClickStatus.value = `click failed: ${e.message}`
            console.log(`[QA-INSPECTOR] click (${x}, ${y}) failed: ${e.message}`)
        })
    }

    // -------------------------------------------------------------------------
    // device listing — the grasp server's plain HTTP /api/call endpoint,
    // calling the same `list_devices` command the grasp CLI's `list` uses
    // -------------------------------------------------------------------------

    private async listDevicesOnServer(): Promise<string[]> {
        const url = `http://${this.host}:${this.port}/api/call`
        const body = new jsonx.JsonElement()
        body.setElement("tool", jsonx.JsonElement.createString("list_devices"))
        body.setElement("args", new jsonx.JsonElement())
        const headers: string[] = ["Content-Type: application/json"]
        if (this.authKey !== undefined && this.authKey!.length > 0) {
            headers.push("Authorization: Bearer " + this.authKey!)
        }
        const options: RequestOptions = {
            timeout: HTTP_STEP_TIMEOUT_MS,
            headers: headers,
        }
        const response = await this.client.Post(url, JSON.stringifyJsonElement(body), options)
        const status = await response.getStatusCode()
        if (status !== 200) {
            throw new Error(`/api/call returned HTTP ${status}`)
        }
        let text = ""
        while (true) {
            const chunk = await response.reader.read()
            if (chunk === undefined) {
                break
            }
            // @SuppressWarnings("redundant-non-null-assertion")
            text += chunk!
            if (text.length > MAX_DOWNLOAD_CHARS) {
                throw new Error(`list_devices reply exceeds ${MAX_DOWNLOAD_CHARS} chars`)
            }
        }
        const parsed = parseJsonText(text)
        if (parsed === undefined) {
            throw new Error("list_devices returned an unparseable body")
        }
        // @SuppressWarnings("redundant-non-null-assertion")
        return deviceNamesFromResult(parsed!)
    }

    // -------------------------------------------------------------------------
    // request plumbing
    // -------------------------------------------------------------------------

    private request(action: string, params: jsonx.JsonElement | undefined): Promise<string> {
        return new Promise<string>((resolve, reject) => {
            this.queue.push({ action: action, params: params, resolve: resolve, reject: reject })
            this.pump()
        })
    }

    private pump(): void {
        if (this.pending !== undefined || this.closed) {
            return
        }
        if (this.queue.length === 0) {
            return
        }
        if (this.writer === undefined) {
            const first = this.queue.shift()!
            first.reject(new Error("viewer channel not connected"))
            this.pump()
            return
        }
        const next = this.queue.shift()!
        this.pending = next
        const message = new jsonx.JsonElement()
        message.setElement("action", jsonx.JsonElement.createString(next.action))
        if (next.params !== undefined) {
            message.setElement("params", next.params!)
        }
        const writer = this.writer!
        writer.write(JSON.stringifyJsonElement(message)).catch((e: Error): void => {
            this.resolvePendingWithError(`send "${next.action}" failed: ${e.message}`)
        })
        this.timeoutHandle = this.dispatcher.setTimeout((): void => {
            if (this.pending === next) {
                this.resolvePendingWithError(`"${next.action}" timed out after ${REQUEST_TIMEOUT_MS / 1000}s`)
                this.pump()
            }
        }, REQUEST_TIMEOUT_MS)
    }

    private resolvePendingWithText(text: string): void {
        this.cancelTimeout()
        const pending = this.pending
        this.pending = undefined
        if (pending !== undefined) {
            pending.resolve(text)
        }
        // Drain the queue: callers may enqueue several requests without
        // awaiting each one (Refresh fires requestScreen() then
        // requestScreenshot() back-to-back), and only this resolution is the
        // signal that the connection is free for the next request. Without
        // the pump a queued request would wait forever — never sent, so not
        // even its timeout arms.
        this.pump()
    }

    private resolvePendingWithError(message: string): void {
        this.cancelTimeout()
        const pending = this.pending
        this.pending = undefined
        if (pending !== undefined) {
            pending.reject(new Error(message))
        }
        this.pump()
    }

    private failPending(error: Error): void {
        this.cancelTimeout()
        const pending = this.pending
        this.pending = undefined
        if (pending !== undefined) {
            pending.reject(error)
        }
        while (this.queue.length > 0) {
            const queued = this.queue.shift()!
            queued.reject(error)
        }
    }

    private cancelTimeout(): void {
        if (this.timeoutHandle !== undefined) {
            this.dispatcher.clearTimeout(this.timeoutHandle!)
            this.timeoutHandle = undefined
        }
    }

    // -------------------------------------------------------------------------
    // receive side
    // -------------------------------------------------------------------------

    private async receiveLoop(stream: WebSocketStreamInterface): Promise<void> {
        const buffer = new DirectBuffer(RECEIVE_BUFFER_BYTES)
        const usedBytes = new OutI32()
        try {
            while (!this.closed) {
                const bytesRead = await stream.read(buffer, 0)
                if (bytesRead <= 0) {
                    break
                }
                const chunk = buffer.decodeToString(0, bytesRead, usedBytes)
                this.ingest(chunk)
            }
        } finally {
            buffer.close()
        }
    }

    /** Accumulate raw bytes and split out complete JSON objects (messages may
        be split or batched within the byte stream). */
    private ingest(chunk: string): void {
        this.partial = this.partial + chunk
        if (this.partial.length > MAX_WS_MESSAGE_CHARS) {
            console.log(`[QA-INSPECTOR] viewer message exceeds ${MAX_WS_MESSAGE_CHARS} chars — dropping (hostile or wedged server?)`)
            this.partial = ""
            return
        }
        let continueScanning = true
        while (continueScanning) {
            continueScanning = false
            const start = this.partial.indexOf("{")
            if (start < 0) {
                this.partial = ""
                break
            }
            if (start > 0) {
                // Leading junk must not happen on this text-only channel; drop it.
                this.partial = this.partial.substring(start)
            }
            const end = findJsonObjectEnd(this.partial)
            if (end > 0) {
                const message = this.partial.substring(0, end)
                this.partial = this.partial.substring(end)
                this.handleMessageText(message)
                continueScanning = true
            }
        }
    }

    private handleMessageText(message: string): void {
        try {
            this.handleViewerElement(JSON.parseJsonElement(message))
        } catch (e) {
            console.log(`[QA-INSPECTOR] unparseable viewer message (${message.length} chars): ${e}`)
        }
    }

    private handleViewerElement(element: jsonx.JsonElement): void {
        const typeElement = element.tryGetElement("type")
        if (typeElement === undefined || typeElement.jsonType !== jsonx.JsonType.JsonString) {
            return
        }
        const type = typeElement.asString()
        if (type === "info") {
            const name = readStringField(element, "device")
            if (name.length > 0) {
                this.model.targetDevice.value = name
            }
            return
        }
        if (type === "error") {
            const error = readStringField(element, "error")
            const message = error.length > 0 ? error : "viewer error (no message)"
            this.resolvePendingWithError(message)
            this.model.statusText.value = `viewer error: ${message}`
            return
        }
        if (type === "frame") {
            // Binary screenshot frames are not requested by this client.
            return
        }
        if (type === "response") {
            const success = element.tryGetElement("success")
            const succeeded = success !== undefined && success.jsonType === jsonx.JsonType.JsonTrue
            if (!succeeded) {
                const error = readStringField(element, "error")
                this.resolvePendingWithError(error.length > 0 ? error : "action failed (no error message)")
                return
            }
            const data = element.tryGetElement("data")
            if (data === undefined) {
                this.resolvePendingWithText("")
                return
            }
            // @SuppressWarnings("redundant-non-null-assertion")
            this.resolvePendingWithText(extractContentText(data!))
            return
        }
    }

    /** A receive loop ended. Only the CURRENT stream's loop may mark the
        channel dead — a loop left over from reconnect() must stay silent. */
    private handleReceiveEnded(stream: WebSocketStreamInterface, reason: string): void {
        if (this.closed || this.stream !== stream) {
            return
        }
        this.failPending(new Error(`viewer channel disconnected: ${reason}`))
        // Stop polling here too: the receive loop can end without going through
        // resetStreams (target died / network dropped), and a 1s poll against a
        // dead writer would otherwise churn the status line forever.
        this.stopPerfPolling()
        this.model.connection.value = InspectorConnection.Failed
        this.model.statusText.value = `disconnected (${reason})`
    }

    // -------------------------------------------------------------------------
    // large-response file references
    // -------------------------------------------------------------------------

    /** get_screen responses larger than the server's 2KB threshold come back as
        a file-reference object; fetch the dump body over HTTP instead. */
    private resolveMaybeFileReference(text: string): Promise<string> {
        let parsed: jsonx.JsonElement | undefined = undefined
        try {
            parsed = JSON.parseJsonElement(text)
        } catch (e) {
            return Promise.resolve(text)
        }
        // @SuppressWarnings("redundant-non-null-assertion")
        const reference = parsed!
        if (readStringField(reference, "_type") !== "file_reference") {
            return Promise.resolve(text)
        }
        const url = readStringField(reference, "_url")
        if (url.length === 0) {
            return Promise.reject<string>(new Error("file_reference without _url"))
        }
        return this.fetchDownload(url)
    }

    private fetchDownload(path: string): Promise<string> {
        const url = `http://${this.host}:${this.port}${path}`
        const options: RequestOptions = { timeout: 15000 }
        if (this.authKey !== undefined && this.authKey!.length > 0) {
            options.headers = ["Authorization: Bearer " + this.authKey!]
        }
        return this.client.Get(url, options).then(async (response: HttpResponse): Promise<string> => {
            const status = await response.getStatusCode()
            if (status !== 200) {
                throw new Error(`download ${path} failed with HTTP ${status}`)
            }
            // StringReader.read() yields one buffer chunk (~4KB) per call and
            // undefined at EOF — loop until the body is fully drained.
            let body = ""
            while (true) {
                const chunk = await response.reader.read()
                if (chunk === undefined) {
                    break
                }
                // @SuppressWarnings("redundant-non-null-assertion")
                body += chunk!
                if (body.length > MAX_DOWNLOAD_CHARS) {
                    throw new Error(`download ${path} exceeds ${MAX_DOWNLOAD_CHARS} chars`)
                }
            }
            if (body.length === 0) {
                throw new Error(`download ${path} returned empty body`)
            }
            return body
        })
    }
}

function summarizeText(text: string): string {
    return text.length > 60 ? text.substring(0, 60) + "…" : text
}


/** Decode the screenshot tool's reply ({jpeg|png: "<base64>"}) into a frame
    (painter + the image's own pixel size) for the screenshot pane. The
    replaced painter is deliberately NOT closed: the render tree may still
    reference it until the next frame, and closing it in place crashes the
    draw — a manual-refresh dev tool tolerates the per-frame leak. */
function decodeScreenshotFrame(payload: jsonx.JsonElement): ScreenshotFrame | undefined {
    let base64 = readStringField(payload, "jpeg")
    if (base64.length === 0) {
        base64 = readStringField(payload, "png")
    }
    if (base64.length === 0) {
        return undefined
    }
    // Debug hook: persist the wire payload so the exact bytes reaching the
    // pane can be inspected from outside the app (QA_INSPECTOR_DUMP_FRAME=1).
    if (Process.current().getEnv("QA_INSPECTOR_DUMP_FRAME") === "1") {
        writeFileSync("/tmp/inspector-frame.b64", base64)
        console.log("[QA-INSPECTOR] frame payload dumped to /tmp/inspector-frame.b64")
    }
    const bytes = base64DecodeToBuffer(base64)
    try {
        // makeFromBytes copies into skia-owned memory, so the scratch
        // DataBuffer can go away immediately afterwards.
        const data = Data.makeFromBytes(bytes.toArrayBuffer(), 0, bytes.length())
        // makeFromEncodedData returns a LAZY image: pixels decode at first
        // DRAW, by which time `data` may already be collected — the draw would
        // then silently produce nothing (imageInfo still reads from the encoded
        // header, so dims/logs look healthy while nothing appears). Eager
        // makeRasterImage() decodes NOW, while the backing data is provably
        // alive; it is defensive hygiene (the lazy original is not closed —
        // makeRasterImage may return it when already raster).
        let image = Image.makeFromEncodedData(data)
        try {
            image = image.makeRasterImage()
        } catch (e) {
            console.log(`[QA-INSPECTOR] raster decode failed, drawing lazy image: ${e}`)
        }
        const info = image.imageInfo
        console.log(`[QA-INSPECTOR] screenshot decoded: ${bytes.length()} bytes -> ${info.width}x${info.height}`)
        return new ScreenshotFrame(makeSkoalaImagePainter(image), info.width, info.height)
    } finally {
        bytes.close()
    }
}

// ---------------------------------------------------------------------------
// /api/call response parsing
// ---------------------------------------------------------------------------

/** `list_devices` result: {devices:[{name,…}]}. */
function deviceNamesFromResult(reply: jsonx.JsonElement): string[] {
    const error = readStringField(reply, "error")
    if (error.length > 0) {
        throw new Error(`list_devices failed: ${error}`)
    }
    const devices = reply.tryGetElement("devices")
    // @SuppressWarnings("redundant-non-null-assertion")
    if (devices === undefined || devices!.jsonType !== jsonx.JsonType.JsonArray) {
        throw new Error("list_devices payload has no devices array")
    }
    const names: string[] = []
    // @SuppressWarnings("redundant-non-null-assertion")
    const entries = devices!.asArray()
    for (let i: int = 0; i < entries.length; i++) {
        const name = readStringField(entries[i], "name")
        if (name.length > 0) {
            names.push(name)
        }
    }
    return names
}

function parseJsonText(text: string): jsonx.JsonElement | undefined {
    if (text.length === 0) {
        return undefined
    }
    try {
        return JSON.parseJsonElement(text)
    } catch (e) {
        return undefined
    }
}

// ---------------------------------------------------------------------------
// server URL parsing — accepts "host:port" or "name[@key]@host:port",
// with the auth key also accepted as "?key=" like GRASP_PROXY allows
// ---------------------------------------------------------------------------

interface ServerUrlParts {
    host: string
    port: int
    name: string
    authKey: string | undefined
}

function parseServerUrl(url: string): ServerUrlParts | undefined {
    let rest = url.trim()
    let name = ""
    let authKey: string | undefined = undefined
    const atIdx = rest.indexOf("@")
    if (atIdx >= 0) {
        const namePart = rest.substring(0, atIdx)
        rest = rest.substring(atIdx + 1)
        const keyColon = namePart.indexOf(":")
        if (keyColon >= 0) {
            name = namePart.substring(0, keyColon)
            const key = namePart.substring(keyColon + 1).trim()
            if (key.length > 0) {
                authKey = key
            }
        } else {
            name = namePart
        }
    }
    const queryIdx = rest.indexOf("?")
    if (queryIdx >= 0) {
        const key = queryParam(rest.substring(queryIdx + 1), "key")
        rest = rest.substring(0, queryIdx)
        if (key !== undefined && key.length > 0) {
            authKey = key
        }
    }
    // Accept both "host:port" and "scheme://host:port" (http/https/ws/wss —
    // pasted GRASP_PROXY values and muscle memory both arrive schemed). The
    // scheme carries no information here: this channel picks ws:// for the
    // viewer stream and http:// for the SSE/JSON endpoints itself. Without
    // the strip, "http://localhost:4001" parsed as host "http://localhost"
    // and every request died with "Couldn't resolve host name".
    const schemeIdx = rest.indexOf("://")
    if (schemeIdx >= 0) {
        rest = rest.substring(schemeIdx + 3)
    }
    const portColon = rest.lastIndexOf(":")
    if (portColon <= 0 || portColon >= rest.length - 1) {
        return undefined
    }
    const host = rest.substring(0, portColon)
    const port = parsePort(rest.substring(portColon + 1))
    if (host.length === 0 || port === undefined) {
        return undefined
    }
    // @SuppressWarnings("redundant-non-null-assertion")
    const parts: ServerUrlParts = { host: host, port: port!, name: name, authKey: authKey }
    return parts
}

function parsePort(text: string): int | undefined {
    if (text.length === 0 || text.length > 5) {
        return undefined
    }
    let value: int = 0
    for (let i: int = 0; i < text.length; i++) {
        const digit: int = "0123456789".indexOf(text.charAt(i))
        if (digit < 0) {
            return undefined
        }
        value = value * 10 + digit
    }
    if (value < 1 || value > 65535) {
        return undefined
    }
    return value
}

function queryParam(query: string, name: string): string | undefined {
    let rest = query
    while (rest.length > 0) {
        let amp = rest.indexOf("&")
        if (amp < 0) {
            amp = rest.length
        }
        const pair = rest.substring(0, amp)
        rest = amp >= rest.length ? "" : rest.substring(amp + 1)
        const eq = pair.indexOf("=")
        if (eq > 0 && pair.substring(0, eq) === name) {
            return pair.substring(eq + 1)
        }
    }
    return undefined
}

function parseLocalJson(text: string): jsonx.JsonElement | undefined {
    try {
        return JSON.parseJsonElement(text)
    } catch (unparseable) {
        return undefined
    }
}

function readStringField(element: jsonx.JsonElement, key: string): string {
    const field = element.tryGetElement(key)
    if (field === undefined || field.jsonType !== jsonx.JsonType.JsonString) {
        return ""
    }
    return field.asString()
}

/** Extract the tool reply text from a raw command `data` payload (the viewer
    now returns results unwrapped, so fall back to the serialized object). */
function extractContentText(data: jsonx.JsonElement): string {
    const content = data.tryGetElement("content")
    if (content !== undefined && content.jsonType === jsonx.JsonType.JsonArray) {
        const items = content.asArray()
        if (items.length > 0) {
            const text = readStringField(items[0], "text")
            if (text.length > 0) {
                return text
            }
        }
    }
    return JSON.stringifyJsonElement(data)
}

/** Index just past the closing brace of the object that starts at index 0,
    honoring string escapes; -1 when the object is still incomplete. */
function findJsonObjectEnd(source: string): int {
    let depth: int = 0
    let inString: boolean = false
    let escaped: boolean = false
    for (let i: int = 0; i < source.length; i++) {
        const ch = source.charAt(i).toString()
        if (escaped) {
            escaped = false
            continue
        }
        if (ch === "\\" && inString) {
            escaped = true
            continue
        }
        if (ch === "\"") {
            inString = !inString
            continue
        }
        if (inString) {
            continue
        }
        if (ch === "{") {
            depth++
        } else if (ch === "}") {
            depth--
            if (depth === 0) {
                return i + 1
            }
        }
    }
    return -1
}
