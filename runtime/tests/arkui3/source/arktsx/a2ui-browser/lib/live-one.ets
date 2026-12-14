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
import { RepeatByArray, toCallsiteID, rememberDisposable } from "arkui.incremental.runtime"
import { Process, ensureDirSync, writeFileSync, writeBufferToFile, Dispatcher, JsonAccumulatingReader } from "arktsx.io"
import { ApplicationContext, ApplicationControl, RunApplication, SizePolicy, Column as ArkColumn, withTheme, Card as ArkCard, indents } from "arktsx.ui"
import { HttpClient } from "arktsx.http-client"
import {
    ResponseMode,
    SmartyInteractiveStream,
    Surface,
    SurfaceReaderScope,
    currentSurfaceManager,
    DynamicValue,
    A2UIThemeLight,
    type LLMConfig,
    type RequestOptions,
} from "arktsx.a2ui"
import { FrameData, getTimestamp } from "arktsx.graphics"
import { Libc } from "arktsx.libc"
import { BlockingChunkReader, NullWriter, QuiesceState, freshQuiesceState, waitQuiescentThen, koalaPressHandlers } from "arktsx.a2ui"

// ============================================================================
// Env config
// ============================================================================

function env(name: string, def: string): string {
    const v = Process.current().getEnv(name)
    return v.length === 0 ? def : v
}
function envInt(name: string, def: int): int {
    const v = Process.current().getEnv(name)
    if (v.length === 0) return def
    const parsed = parseInt(v)
    if (isNaN(parsed)) return def
    return parsed.toInt()
}

const WS_URL = env("LIVE_WS_URL", "ws://127.0.0.1:4199/smarty/ws/orchestrator")
const PROMPT = env("LIVE_PROMPT", "")
const OUT_DIR = env("LIVE_OUT_DIR", "build/live")
const TAG = env("LIVE_TAG", "live")
const MAX_PRESSES = envInt("LIVE_MAX_PRESSES", 12)
const IDLE_MS = envInt("LIVE_IDLE_MS", 45000)
const SETTLE_MIN_MS = envInt("LIVE_SETTLE_MIN_MS", 1000)
const SETTLE_MAX_MS = envInt("LIVE_SETTLE_MAX_MS", 5000)

// ============================================================================
// Render mount — mirrors A2uiStreamHost's proven sweep mount exactly:
// a BlockingChunkReader of raw JSON command strings wrapped in
// JsonAccumulatingReader + NullWriter, themed, stretched column,
// RepeatByArray over surface ids. A pump task drains the live
// SmartyInteractiveStream and pushes serialized ui_update commands into the
// chunk reader (same shape the sweep replays), while server actions written
// by pressed buttons go straight back through the live stream.
// ============================================================================

/**
 * Wraps the live stream: snoops koala_press handler ids out of the streamed
 * payloads (semantics dumps don't include action contexts) and rewrites
 * blob-surface image variants that would collapse to zero height.
 */
class ConnectGateStream {
    private delegate: SmartyInteractiveStream
    private seenHandlers: Set<string> = new Set<string>()
    constructor(delegate: SmartyInteractiveStream) {
        this.delegate = delegate
    }
    /** Handler ids discovered from streamed koala_press actions (insertion order). */
    discoveredHandlers(): string[] {
        const out: string[] = []
        this.seenHandlers.forEach((h: string) => { out.push(h) })
        return out
    }
    private snoop(s: string): void {
        const handlers = koalaPressHandlers(s)
        for (let i = 0; i < handlers.length; i++) this.seenHandlers.add(handlers[i])
    }

    /** Blob-surface images (geometry diagrams) arrive with largeFeature,
     *  whose Wrapped height collapses to zero when the SVG painter reports
     *  no intrinsic size — the figure never paints. Rewrite those to
     *  smallFeature (fixed 120 width, Wrapped height paints reliably) at the
     *  pump so the real session renders its diagrams. */
    private fixupImageVariant(s: string): string {
        if (s.indexOf("\"blob/") < 0) return s
        if (s.indexOf("largeFeature") < 0) return s
        return s.split("\"largeFeature\"").join("\"smallFeature\"")
    }
    /** Pump: read JsonElements from the live stream, push raw JSON into the
     *  chunk reader the render tree consumes. Runs until stream ends. */
    async pumpLoop(chunkSource: BlockingChunkReader): Promise<void> {
        while (true) {
            const el = await this.delegate.read()
            if (el === undefined) {
                return
            }
            const s0 = JSON.stringifyJsonElement(el)
            this.snoop(s0)
            const s = this.fixupImageVariant(s0)
            chunkSource.push(s)
        }
    }
    async write(element: jsonx.JsonElement): Promise<int> {
        return this.delegate.write(element)
    }
    close(): void {
        this.delegate.close()
    }
}

/** Solveme renders each surface inside a chat-message card; that container
 *  is what gives bare components (e.g. a full-bleed Image surface) their
 *  layout size. */
@memo
function SurfaceInCard(id: string): void {
    ArkCard({ padding: indents(8) }) {
        Surface(id)
    }
}

@memo
export function LiveHost(_ctx: ApplicationContext, chunkSource: BlockingChunkReader): void {
    const writer = rememberDisposable<NullWriter<jsonx.JsonElement>>(
        () => new NullWriter<jsonx.JsonElement>(),
        (w?: NullWriter<jsonx.JsonElement>) => { w?.close() })
    const reader = rememberDisposable<JsonAccumulatingReader>(
        () => new JsonAccumulatingReader(chunkSource),
        (r?: JsonAccumulatingReader) => { r?.close() })
    withTheme(A2UIThemeLight) {
        SurfaceReaderScope(reader, writer, false) {
            const manager = currentSurfaceManager()
            ArkColumn({ sizePolicy: SizePolicy.Stretched }) {
                RepeatByArray(manager.surfaceIds.value,
                    (id: string, index: int) => toCallsiteID(id),
                    (id: string, index: int) => { SurfaceInCard(id) })
            }
        }
    }
}

// ============================================================================
// Driver
// ============================================================================

class PressRecord {
    n: int = 0
    tMs: long = 0
    handler: string = ""
    semLen: int = 0
    constructor(n: int, tMs: long, handler: string, semLen: int) {
        this.n = n; this.tMs = tMs; this.handler = handler; this.semLen = semLen
    }
}

class LiveResult {
    tag: string = TAG
    prompt: string = PROMPT.slice(0, 150)
    presses: PressRecord[] = []
}

class LiveDriver {
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private chunkSource: BlockingChunkReader
    private gate: ConnectGateStream | undefined = undefined
    private stream: SmartyInteractiveStream | undefined = undefined
    private result: LiveResult = new LiveResult()
    private pressed: Set<string> = new Set<string>()
    private t0: long = 0
    private quiesce: QuiesceState = freshQuiesceState()

    constructor(control: ApplicationControl, dispatcher: Dispatcher, chunkSource: BlockingChunkReader) {
        this.control = control
        this.dispatcher = dispatcher
        this.chunkSource = chunkSource
    }

    now(): long { return getTimestamp() }

    /** Un-pressed koala_press handler ids from the gate stream's snooping of
     *  live ui_update payloads. */
    pendingHandlers(): string[] {
        const gate = this.gate
        if (gate === undefined) return []
        const discovered = gate.discoveredHandlers()
        const out: string[] = []
        for (let i = 0; i < discovered.length; i++) {
            if (!this.pressed.has(discovered[i])) out.push(discovered[i])
        }
        return out
    }

    /** Wait until frames are pixel- and semantics-stable (bounded). */
    waitQuiescent(next: () => void): void {
        waitQuiescentThen(this.control, this.dispatcher, this.quiesce, next, 0, SETTLE_MIN_MS, SETTLE_MAX_MS)
    }

    captureFrame(name: string): void {
        this.control.getFrameDataThen((frame: FrameData | undefined, _sem: string | undefined) => {
            if (frame !== undefined) {
                try {
                    const png = frame.toPNG()
                    writeBufferToFile(OUT_DIR + "/" + name + ".png", png)
                    png.close()
                    console.log("[LIVE] captured " + name)
                } catch (e) {
                    console.log("[LIVE] capture failed " + name + ": " + e)
                }
            }
        })
    }

    dumpSemanticsThen(name: string, onDone: (sem: string, len: int) => void): void {
        this.control.getFrameDataThen((_f: FrameData | undefined, sem: string | undefined) => {
            const s = sem ?? ""
            if (s.length > 0) {
                try {
                    writeFileSync(OUT_DIR + "/" + name + ".sem.txt", s)
                } catch (e) {
                    // OUT_DIR may be read-only in CI — the run's verdict comes
                    // from stdout, so losing the .sem.txt artifact is tolerable.
                    console.log("[LIVE] semantics dump failed " + name + ": " + e)
                }
            }
            onDone(s, s.length)
        }, { captureSemantics: true })
    }

    /** Wait for interactive UI: a snooped koala_press handler or deadline. */
    awaitInitialUI(deadline: long, onDone: () => void): void {
        if (this.pendingHandlers().length > 0) {
            this.waitQuiescent(() => { onDone() })
            return
        }
        if (this.now() >= deadline) {
            // No pressable handlers ever appeared (non-interactive surface,
            // e.g. a diagram) — capture once the frames settle instead.
            console.log("[LIVE] initial-UI deadline hit (handlers seen: 0); settling for capture")
            this.waitQuiescent(() => { onDone() })
            return
        }
        const self = this
        this.dispatcher.setTimeout(() => { self.awaitInitialUI(deadline, onDone) }, 500)
    }

    /** Press handlers one at a time through the real stream (solveme path). */
    pressLoop(_sem: string): void {
        if (this.result.presses.length >= MAX_PRESSES) {
            this.finish()
            return
        }
        const pending = this.pendingHandlers()
        if (pending.length === 0) {
            this.finish()
            return
        }
        const handler = pending[0]
        this.pressed.add(handler)
        const tPress = this.now() - this.t0
        const ctx = new Map<string, DynamicValue>()
        ctx.set("_handler", handler)
        const stream = this.stream!
        const self = this
        stream.sendAction("koala_press", ctx).then(() => {
            self.dispatcher.setTimeout(() => {
                self.waitQuiescent(() => {
                    const n = self.result.presses.length + 1
                    self.captureFrame(TAG + "-press" + n.toString())
                    self.dumpSemanticsThen(TAG + "-press" + n.toString(), (semAfter: string, len: int) => {
                        self.result.presses.push(new PressRecord(n, tPress, handler, len))
                        console.log("[LIVE] press #" + n.toString() + " handler=" + handler + " semLen=" + len.toString())
                        // small grace for new buttons streamed by the press response
                        self.dispatcher.setTimeout(() => { self.pressLoop(semAfter) }, 1200)
                    })
                })
            }, 500)
        }).catch((e: Error) => {
            console.log("[LIVE] sendAction failed: " + e)
            self.finish()
        })
    }

    finish(): void {
        try {
            ensureDirSync(OUT_DIR)
            writeFileSync(OUT_DIR + "/" + TAG + "-result.json", JSON.stringify(this.result))
        } catch (e) {
            console.log("[LIVE] result write failed: " + e)
        }
        console.log("[LIVE-JSON] " + JSON.stringify(this.result))
        this.control.exitApp(0)
    }

    start(): void {
        this.t0 = this.now()
        console.log("[LIVE] connecting " + WS_URL + " prompt=\"" + PROMPT.slice(0, 60) + "…\"")
        ensureDirSync(OUT_DIR)
        const llmConfig: LLMConfig = {
            endpoint: env("LIVE_LLM_ENDPOINT", ""),
            key: env("LIVE_LLM_KEY", ""),
            model: env("LIVE_LLM_MODEL", "GLM-5.3"),
            smartModel: env("LIVE_LLM_MODEL", "GLM-5.3"),
            parameters: { temperature: 0 },
        }
        const options: RequestOptions = { stream: true, respond: ResponseMode.A2UI }
        const httpClient = new HttpClient()
        const stream = new SmartyInteractiveStream(WS_URL, httpClient, true)
        this.stream = stream
        this.gate = new ConnectGateStream(stream)
        const gate = this.gate!
        const chunkSource = this.chunkSource
        const self = this
        stream.connect(llmConfig, options).then(() => {
            console.log("[LIVE] connected; starting pump + sending prompt")
            gate.pumpLoop(chunkSource) // drain live stream into the render chunk reader
            return stream.sendQuery(PROMPT, undefined, "chat-status-0")
        }).then(() => {
            self.awaitInitialUI(self.now() + IDLE_MS, () => {
                self.captureFrame(TAG + "-initial")
                self.dumpSemanticsThen(TAG + "-initial", (_s: string, _l: int) => {
                    self.pressLoop("")
                })
            })
        }).catch((e: Error) => {
            console.log("[LIVE] connect/query failed: " + e)
            self.finish()
        })
    }
}

// ============================================================================
// Entry
// ============================================================================

export function runLive(): void {
    Libc.initCrashHandlers()
    // The chunk source is passed as a parameter (not a module-level global):
    // LiveHost's rememberDisposable reader and the driver's pump share it.
    const chunkSource = new BlockingChunkReader()
    RunApplication((ctx: ApplicationContext) => LiveHost(ctx, chunkSource), {
        appTitle: "a2ui-live",
        frameWidth: 400,
        frameHeight: 1200,
        headless: true,
        // graspUrl makes the framework set DataLoader.baseUrl, so relative
        // image URLs like /blobs/geometry-*.png resolve against the live
        // smarty server during real-app rendering.
        graspUrl: env("LIVE_GRASP_URL", "").length > 0 ? env("LIVE_GRASP_URL", "") : undefined,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            new LiveDriver(control, app.getDispatcher(), chunkSource).start()
        },
    })
}
