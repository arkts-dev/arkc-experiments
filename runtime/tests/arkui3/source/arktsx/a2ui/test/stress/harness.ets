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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    RunApplication,
    ApplicationContext,
    ApplicationControl,
    SizePolicy,
    Column as ArkColumn,
    withTheme,
    Button,
    Column,
    Text,
} from "arktsx.ui"
import { RepeatByArray, toCallsiteID, rememberMutableState } from "arkui.incremental.runtime"
import { Libc } from "arktsx.libc"
import { Process, Dispatcher, JsonAccumulatingReader, readFileSync, StringArrayReader } from "arktsx.io"
import { FrameData } from "arktsx.graphics"
import {
    SurfacesFromReader,
    Surface,
    SurfaceManager,
    SurfaceServerActionCallback,
    SurfaceCommand,
    provideSurfaceManager,
    A2UIThemeLight,
    BlockingChunkReader,
    NullWriter,
} from "arktsx.a2ui"
import { createSurfaceMessage, buildTreeUpdateMessage, boundTextComponent, columnComponent, updateComponentsRaw, updateDataModelMessage } from "./streams"

/**
 * CLI-only, headless stress harness for the A2UI renderer + streaming pipeline.
 *
 * Memory is measured via `Libc.getProcessMemoryRSS()` (process resident set, KB).
 * Absolute RSS includes allocator arenas + the Panda runtime, so it is noisy; the
 * reliable signal is the **post-warmup slope** of RSS vs. iterations. A plateau
 * means the path behaves properly; sustained linear growth means it leaks.
 *
 * There is no exposed GC / malloc_trim, so we cannot deflate the allocator before
 * sampling — handled by discarding the warmup samples and using the slope.
 */

export interface StressOptions {
    frameWidth: int
    frameHeight: int
    batchSize: int          // messages (stream) or iterations (direct) per driven batch
    sampleEvery: int        // sample RSS every N batches
    leakThresholdKbPerKIter: number  // report LEAK if post-warmup slope exceeds this (KB / 1000 batches)
    warmupFraction: number  // fraction of samples to discard as warmup (0..0.8)
}

export const DEFAULT_OPTIONS: StressOptions = {
    frameWidth: 400,
    frameHeight: 800,
    batchSize: 20,
    sampleEvery: 5,
    leakThresholdKbPerKIter: 100,
    warmupFraction: 0.25,
}

export interface Sample {
    batch: int
    rssKb: number
}

export interface ScenarioReport {
    name: string
    batches: int
    durationMs: number
    bytes: int
    baselineRssKb: number
    finalRssKb: number
    peakRssKb: number
    deltaKb: number
    slopeKbPerKIter: number
    leaked: boolean
}

function rssKb(): number {
    return Libc.getProcessMemoryRSS().toDouble()
}

function nowMs(): number {
    return Date.now()
}

/** Post-warmup least-squares slope of RSS (KB) vs. batch index. KB per 1000 batches. */
function computeSlopeKbPerKIter(samples: Sample[], warmupFraction: number): number {
    const n = samples.length
    if (n < 4) return 0
    let start = (warmupFraction * n.toDouble()).toInt()
    if (start < 1) start = 1
    if (start >= n - 1) return 0
    let sx = 0.0
    let sy = 0.0
    let sxx = 0.0
    let sxy = 0.0
    let count = 0.0
    for (let i = start; i < n; i++) {
        const x = samples[i].batch.toDouble()
        const y = samples[i].rssKb
        sx += x
        sy += y
        sxx += x * x
        sxy += x * y
        count += 1.0
    }
    const denom = count * sxx - sx * sx
    if (denom === 0.0) return 0
    const slope = (count * sxy - sx * sy) / denom // KB / batch
    return slope * 1000.0
}

function buildReport(
    name: string,
    samples: Sample[],
    batches: int,
    bytes: int,
    startMs: number,
    options: StressOptions
): ScenarioReport {
    const baseline = samples.length > 0 ? samples[0].rssKb : 0.0
    const finalRss = samples.length > 0 ? samples[samples.length - 1].rssKb : 0.0
    let peak = baseline
    for (const s of samples) {
        if (s.rssKb > peak) peak = s.rssKb
    }
    const slope = computeSlopeKbPerKIter(samples, options.warmupFraction)
    return {
        name,
        batches,
        durationMs: nowMs() - startMs,
        bytes,
        baselineRssKb: baseline,
        finalRssKb: finalRss,
        peakRssKb: peak,
        deltaKb: finalRss - baseline,
        slopeKbPerKIter: slope,
        leaked: slope > options.leakThresholdKbPerKIter,
    }
}

export function printReport(r: ScenarioReport): void {
    const verdict = r.leaked ? "LEAK" : "OK"
    console.log(
        `[STRESS] ${r.name}: batches=${r.batches} bytes=${r.bytes} dur=${r.durationMs}ms` +
        ` rss baseline=${r.baselineRssKb.toFixed(0)} final=${r.finalRssKb.toFixed(0)}` +
        ` peak=${r.peakRssKb.toFixed(0)} Δ=${r.deltaKb.toFixed(0)}KB` +
        ` slope=${r.slopeKbPerKIter.toFixed(2)}KB/1k-batch -> ${verdict}`
    )
    if (r.bytes > 0 && r.durationMs > 0) {
        const kbps = (r.bytes.toDouble() / 1024.0) / (r.durationMs.toDouble() / 1000.0)
        console.log(`[STRESS] ${r.name}: throughput=${kbps.toFixed(1)} KB/s`)
    }
}

// ---------------------------------------------------------------------------
// Streaming receiver (primary): mount the real SurfacesFromReader pipeline and
// feed it a large A2UI JSON stream chunk-by-chunk.
// ---------------------------------------------------------------------------

let streamSource: BlockingChunkReader | undefined = undefined

@memo
function StreamReceiverUi(_app: ApplicationContext): void {
    // JsonAccumulatingReader implements both Reader and PushReader, so
    // SurfacesFromReader uses the push path (rememberPushReader) — the same path
    // the real client uses for an LLM chat stream. Wrap in the A2UI theme so the
    // built-in components (Column/etc.) resolve their inner styles.
    const reader = new JsonAccumulatingReader(streamSource!)
    const writer = new NullWriter<jsonx.JsonElement>()
    withTheme(A2UIThemeLight) {
        SurfacesFromReader(reader, writer, false)
    }
}

class StreamReceiverDriver {
    private name: string
    private messages: string[]
    private options: StressOptions
    private source: BlockingChunkReader
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private samples: Sample[] = []
    private batch: int = 0
    private readonly startMs: number
    private readonly totalBytes: int

    constructor(
        name: string,
        messages: string[],
        options: StressOptions,
        source: BlockingChunkReader,
        control: ApplicationControl,
        dispatcher: Dispatcher
    ) {
        this.name = name
        this.messages = messages
        this.options = options
        this.source = source
        this.control = control
        this.dispatcher = dispatcher
        this.startMs = nowMs()
        this.totalBytes = bytesOf(messages)
    }

    start(): void {
        this.dispatcher.setTimeout(() => {
            this.samples.push({ batch: 0, rssKb: rssKb() })
            this.pushNext()
        }, 200)
    }

    private pushNext(): void {
        if (this.messages.length === 0) {
            this.finish()
            return
        }
        const target = this.batch * this.options.batchSize
        if (target >= this.messages.length) {
            // All pushed; signal EOF and let the pipeline drain before sampling.
            this.source.signalEof()
            this.dispatcher.setTimeout(() => this.drainThenFinish(), 0)
            return
        }
        const end = target + this.options.batchSize
        const limit = end > this.messages.length ? this.messages.length : end
        for (let j = target; j < limit; j++) this.source.push(this.messages[j])
        this.batch++
        // Force a render frame; sample on completion.
        this.control.getFrameDataThen((frame: FrameData | undefined, _sem: string | undefined) => {
            if (this.batch % this.options.sampleEvery === 0) {
                this.samples.push({ batch: this.batch, rssKb: rssKb() })
            }
            this.dispatcher.setTimeout(() => this.pushNext(), 0)
        })
    }

    private drainThenFinish(): void {
        if (!this.source.isDrained()) {
            this.control.getFrameDataThen((frame: FrameData | undefined, _s: string | undefined) => {
                this.dispatcher.setTimeout(() => this.drainThenFinish(), 0)
            })
            return
        }
        this.finish()
    }

    private finish(): void {
        this.samples.push({ batch: this.batch, rssKb: rssKb() })
        const report = buildReport(this.name, this.samples, this.batch, this.totalBytes, this.startMs, this.options)
        printReport(report)
        this.control.exitApp(report.leaked ? 1 : 0)
    }
}

/**
 * Run the streaming receiver against a pre-generated list of JSON messages.
 * The harness pushes messages in batches, forces a render frame between batches,
 * samples RSS, and reports whether the receiver behaves properly (bounded RSS).
 */
export function runStreamReceiver(
    name: string,
    messages: string[],
    options: StressOptions
): void {
    const source = new BlockingChunkReader()
    streamSource = source
    RunApplication(StreamReceiverUi, {
        appTitle: name,
        frameWidth: options.frameWidth,
        frameHeight: options.frameHeight,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            const driver = new StreamReceiverDriver(name, messages, options, source, control, app.getDispatcher())
            driver.start()
        },
    })
    new StdProcess.ProcessManager().exit(0)
}

// ---------------------------------------------------------------------------
// Direct renderer driver (isolation): bypass the JSON pipeline and drive a
// SurfaceManager directly with constructed SurfaceCommands. Used to separate
// renderer-side leaks from parser/reader-side leaks.
// ---------------------------------------------------------------------------

let directManager: SurfaceManager | undefined = undefined

@memo
function DirectRenderUi(_app: ApplicationContext): void {
    const manager = directManager!
    withTheme(A2UIThemeLight) {
        provideSurfaceManager(manager) {
            ArkColumn({ sizePolicy: SizePolicy.Wrapped }) {
                RepeatByArray(manager.surfaceIds.value,
                    (id: string, index: int) => toCallsiteID(id),
                    (id: string, index: int) => { Surface(id) })
            }
        }
    }
}

class DirectRendererDriver {
    private name: string
    private step: (iteration: int) => SurfaceCommand[]
    private iterations: int
    private options: StressOptions
    private manager: SurfaceManager
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private samples: Sample[] = []
    private i: int = 0
    private readonly startMs: number

    constructor(
        name: string,
        step: (iteration: int) => SurfaceCommand[],
        iterations: int,
        options: StressOptions,
        manager: SurfaceManager,
        control: ApplicationControl,
        dispatcher: Dispatcher
    ) {
        this.name = name
        this.step = step
        this.iterations = iterations
        this.options = options
        this.manager = manager
        this.control = control
        this.dispatcher = dispatcher
        this.startMs = nowMs()
    }

    start(): void {
        this.dispatcher.setTimeout(() => {
            this.samples.push({ batch: 0, rssKb: rssKb() })
            this.runIter()
        }, 200)
    }

    private runIter(): void {
        if (this.i >= this.iterations) {
            this.samples.push({ batch: this.i, rssKb: rssKb() })
            const report = buildReport(this.name, this.samples, this.i, 0, this.startMs, this.options)
            printReport(report)
            this.control.exitApp(report.leaked ? 1 : 0)
            return
        }
        const commands = this.step(this.i)
        this.manager.updateWithCommands(commands)
        this.i++
        this.control.getFrameDataThen((frame: FrameData | undefined, _sem: string | undefined) => {
            if (this.i % this.options.sampleEvery === 0) {
                this.samples.push({ batch: this.i, rssKb: rssKb() })
            }
            this.dispatcher.setTimeout(() => this.runIter(), 0)
        })
    }
}

export function runStressDirect(
    name: string,
    step: (iteration: int) => SurfaceCommand[],
    iterations: int,
    options: StressOptions
): void {
    const noopCallback: SurfaceServerActionCallback = (_surface: string, _event, _manager: SurfaceManager) => {}
    const manager = new SurfaceManager(noopCallback)
    directManager = manager
    RunApplication(DirectRenderUi, {
        appTitle: name,
        frameWidth: options.frameWidth,
        frameHeight: options.frameHeight,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            const driver = new DirectRendererDriver(name, step, iterations, options, manager, control, app.getDispatcher())
            driver.start()
        },
    })
    new StdProcess.ProcessManager().exit(0)
}

// --- env helpers ---

/**
 * Read a recorded chat file (`~/.local/share/Harmony Assist/chats/chat-*.json`),
 * extract every UISurface message's `inboundTraffic` (the recorded A2UI wire stream —
 * a concatenated run of JSON objects), and replay it through the REAL pipeline:
 * StringArrayReader -> JsonAccumulatingReader -> SurfacesFromReader. No custom parsing
 * or chunking — only existing streamed readers. Forces frames as the stream drains,
 * samples RSS throughout (mem tracking), and captures final semantics for correctness.
 */
let chatReplayStream: string = ""

@memo
function ChatReplayUi(_app: ApplicationContext): void {
    const reader = new JsonAccumulatingReader(new StringArrayReader([chatReplayStream]))
    const writer = new NullWriter<jsonx.JsonElement>()
    withTheme(A2UIThemeLight) {
        SurfacesFromReader(reader, writer, false)
    }
}

class ChatReplayDriver {
    private name: string
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private options: StressOptions
    private samples: Sample[] = []
    private frame: int = 0
    private readonly frames: int
    private readonly startMs: number

    constructor(name: string, control: ApplicationControl, dispatcher: Dispatcher, options: StressOptions, frames: int) {
        this.name = name
        this.control = control
        this.dispatcher = dispatcher
        this.options = options
        this.frames = frames
        this.startMs = nowMs()
    }

    start(): void {
        this.dispatcher.setTimeout(() => {
            this.samples.push({ batch: 0, rssKb: rssKb() })
            this.tick()
        }, 200)
    }

    private tick(): void {
        this.control.getFrameDataThen((_f: FrameData | undefined, _sem: string | undefined) => {
            this.frame++
            if (this.frame % this.options.sampleEvery === 0) {
                this.samples.push({ batch: this.frame, rssKb: rssKb() })
            }
            if (this.frame >= this.frames) {
                this.finish()
            } else {
                this.dispatcher.setTimeout(() => this.tick(), 0)
            }
        })
    }

    private finish(): void {
        this.samples.push({ batch: this.frame, rssKb: rssKb() })
        const report = buildReport(this.name, this.samples, this.frame, this.name.length, this.startMs, this.options)
        printReport(report)
        // Correctness: capture semantics to confirm the real tree rendered (non-empty,
        // and not the "Application crashed" fallback).
        this.control.getFrameDataThen((_f: FrameData | undefined, sem: string | undefined) => {
            const s = sem ?? ""
            const crashed = s.indexOf("Application crashed") >= 0
            console.log(`[REPLAY] semantics: ${s.length} chars, crashed=${crashed}`)
            if (crashed) console.log(`[REPLAY] ${s.substring(0, 400)}`)
            this.control.exitApp(report.leaked || crashed ? 1 : 0)
        }, { captureSemantics: true })
    }
}

export function runChatReplay(filePath: string, options: StressOptions): void {
    const content = readFileSync(filePath)
    const root = JSON.parseJsonElement(content)
    const messagesElem = root.tryGetElement("messages")
    let combined = ""
    let surfaceCount = 0
    if (messagesElem !== undefined && messagesElem.jsonType === jsonx.JsonType.JsonArray) {
        const arr = messagesElem.asArray()
        for (const m of arr) {
            const typeElem = m.tryGetElement("type")
            if (typeElem !== undefined && typeElem.asString() === "UISurface") {
                const traffic = m.tryGetElement("inboundTraffic")
                if (traffic !== undefined && traffic.jsonType === jsonx.JsonType.JsonString) {
                    combined += traffic.asString()
                    surfaceCount++
                }
            }
        }
    }
    chatReplayStream = combined
    const frames = envIntC("STRESS_FRAMES", 200)
    // STRESS_EMPTY=1: feed an empty stream (no surfaces created) but still run the same
    // frame loop. The delta vs a real replay isolates the per-frame FrameData / base-render
    // cost from the A2UI tree-render cost.
    const empty = Process.current().getEnv("STRESS_EMPTY") === "1"
    if (empty) {
        chatReplayStream = ""
        console.log(`[REPLAY] STRESS_EMPTY=1: empty stream, ${frames} frames (FrameData/base-render baseline)`)
    } else {
        console.log(`[REPLAY] ${filePath}: ${surfaceCount} UISurface(s), ${combined.length} bytes -> StringArrayReader, ${frames} frames`)
    }
    RunApplication(ChatReplayUi, {
        appTitle: "chat-replay",
        frameWidth: options.frameWidth,
        frameHeight: options.frameHeight,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            const driver = new ChatReplayDriver(empty ? "chat-replay-empty" : "chat-replay", control, app.getDispatcher(), options, frames)
            driver.start()
        },
    })
    new StdProcess.ProcessManager().exit(0)
}

function envIntC(name: string, def: int): int {
    const v = Process.current().getEnv(name)
    if (v.length === 0) return def
    const parsed = parseInt(v)
    if (isNaN(parsed)) return def
    return parsed.toInt()
}

function bytesOf(messages: string[]): int {
    let total = 0
    for (const m of messages) total += m.length
    return total
}

/** Read an env var as int with a default. */
export function envInt(name: string, def: int): int {
    const v = Process.current().getEnv(name)
    if (v.length === 0) return def
    const parsed = parseInt(v)
    if (isNaN(parsed)) return def
    return parsed.toInt()
}

/** Read an env var as number (float) with a default. */
export function envNumber(name: string, def: number): number {
    const v = Process.current().getEnv(name)
    if (v.length === 0) return def
    const parsed = parseFloat(v)
    if (isNaN(parsed)) return def
    return parsed
}

// ---------------------------------------------------------------------------
// Render-correctness test (safety net for the leak rework).
//
// Renders a surface with one Text, captures semantics, sends an update that
// changes the Text value, captures semantics again, and asserts the change
// propagated to the rendered tree. This is the regression guard for changes to
// createComponent / reconstructParents / updateSurface: if granular reactivity
// breaks, the second capture will not differ from the first.
// ---------------------------------------------------------------------------

let renderTestSource: BlockingChunkReader | undefined = undefined

@memo
function RenderTestUi(_app: ApplicationContext): void {
    const reader = new JsonAccumulatingReader(renderTestSource!)
    const writer = new NullWriter<jsonx.JsonElement>()
    withTheme(A2UIThemeLight) {
        SurfacesFromReader(reader, writer, false)
    }
}

class RenderTestDriver {
    private surfaceId: string
    private source: BlockingChunkReader
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private semBefore: string | undefined = undefined
    private semAfter: string | undefined = undefined

    constructor(surfaceId: string, source: BlockingChunkReader, control: ApplicationControl, dispatcher: Dispatcher) {
        this.surfaceId = surfaceId
        this.source = source
        this.control = control
        this.dispatcher = dispatcher
    }

    start(): void {
        this.dispatcher.setTimeout(() => this.step1(), 200)
    }

    private step1(): void {
        this.source.push(createSurfaceMessage(this.surfaceId))
        this.source.push(buildTreeUpdateMessage(this.surfaceId, 1, "before"))
        this.capture("before", () => this.step2())
    }

    private step2(): void {
        this.source.push(buildTreeUpdateMessage(this.surfaceId, 1, "after"))
        this.capture("after", () => this.finish())
    }

    private capture(label: string, next: () => void): void {
        // Give the push pipeline a moment to drain the pushed messages before
        // forcing the frame, so the captured semantics reflect the update.
        this.dispatcher.setTimeout(() => {
            this.control.getFrameDataThen((_frame: FrameData | undefined, semantics: string | undefined) => {
                if (label === "before") {
                    this.semBefore = semantics
                } else {
                    this.semAfter = semantics
                }
                const len = semantics !== undefined ? semantics.length : 0
                console.log(`[RENDERTEST] captured ${label}: ${len} chars`)
                next()
            }, { captureSemantics: true })
        }, 150)
    }

    private finish(): void {
        const before = this.semBefore
        const after = this.semAfter
        const beforeHas = before !== undefined && before.indexOf("before") >= 0
        const afterHas = after !== undefined && after.indexOf("after") >= 0
        const differ = before !== undefined && after !== undefined && before !== after
        const ok = beforeHas && afterHas && differ
        console.log(`[RENDERTEST] ${ok ? "PASS" : "FAIL"} (beforeHas=${beforeHas}, afterHas=${afterHas}, differ=${differ})`)
        if (!ok) {
            console.log(`[RENDERTEST] semBefore: ${before}`)
            console.log(`[RENDERTEST] semAfter:  ${after}`)
        }
        this.control.exitApp(ok ? 0 : 1)
    }
}

export function runRenderTest(surfaceId: string): void {
    const source = new BlockingChunkReader()
    renderTestSource = source
    RunApplication(RenderTestUi, {
        appTitle: "render-test",
        frameWidth: 400,
        frameHeight: 800,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            const driver = new RenderTestDriver(surfaceId, source, control, app.getDispatcher())
            driver.start()
        },
    })
    new StdProcess.ProcessManager().exit(0)
}

// ---------------------------------------------------------------------------
// Standalone incremental-redraw test.
//
// Pushes a sequence of updates a real chat produces and asserts each one
// actually redrew: append a child, append another, update one child's value,
// then remove a child. Captures semantics after every update. This is the guard
// for incremental reactivity (the full-resync render-test above does not cover
// append / remove / single-child value changes).
// ---------------------------------------------------------------------------

interface IncPhase {
    label: string
    messages: string[]
    check: (semantics: string) => boolean
}

let incrementalSource: BlockingChunkReader | undefined = undefined

@memo
function IncrementalTestUi(_app: ApplicationContext): void {
    const reader = new JsonAccumulatingReader(incrementalSource!)
    const writer = new NullWriter<jsonx.JsonElement>()
    withTheme(A2UIThemeLight) {
        SurfacesFromReader(reader, writer, false)
    }
}

class IncrementalRedrawDriver {
    private surfaceId: string
    private source: BlockingChunkReader
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private phases: IncPhase[]
    private index: int = 0
    private failedCount: int = 0

    constructor(
        surfaceId: string,
        source: BlockingChunkReader,
        control: ApplicationControl,
        dispatcher: Dispatcher,
        phases: IncPhase[]
    ) {
        this.surfaceId = surfaceId
        this.source = source
        this.control = control
        this.dispatcher = dispatcher
        this.phases = phases
    }

    start(): void {
        this.dispatcher.setTimeout(() => this.runPhase(), 200)
    }

    private runPhase(): void {
        if (this.index >= this.phases.length) {
            this.finish()
            return
        }
        const phase = this.phases[this.index]
        for (const m of phase.messages) this.source.push(m)
        // Give the push pipeline time to drain before forcing the frame.
        this.dispatcher.setTimeout(() => {
            this.control.getFrameDataThen((_frame: FrameData | undefined, semantics: string | undefined) => {
                const sem = semantics ?? ""
                const ok = phase.check(sem)
                console.log(`[INCR] phase "${phase.label}": ${ok ? "PASS" : "FAIL"} (sem=${sem.length} chars)`)
                if (!ok) {
                    this.failedCount++
                    console.log(`[INCR]   semantics: ${sem}`)
                }
                this.index++
                this.dispatcher.setTimeout(() => this.runPhase(), 0)
            }, { captureSemantics: true })
        }, 150)
    }

    private finish(): void {
        const ok = this.failedCount === 0
        console.log(`[INCR] ${ok ? "PASS" : "FAIL"} (${this.phases.length - this.failedCount}/${this.phases.length} phases)`)
        this.control.exitApp(ok ? 0 : 1)
    }
}

export function runIncrementalRedrawTest(surfaceId: string): void {
    const source = new BlockingChunkReader()
    incrementalSource = source
    const phases: IncPhase[] = [
        {
            label: "initial: root + t0=m-0",
            messages: [createSurfaceMessage(surfaceId), buildTreeUpdateMessage(surfaceId, 1, "m")],
            check: (s: string): boolean => s.indexOf("m-0") >= 0
        },
        {
            label: "append t1=m-1",
            messages: [buildTreeUpdateMessage(surfaceId, 2, "m")],
            check: (s: string): boolean => s.indexOf("m-1") >= 0 && s.indexOf("m-0") >= 0
        },
        {
            label: "append t2=m-2",
            messages: [buildTreeUpdateMessage(surfaceId, 3, "m")],
            check: (s: string): boolean => s.indexOf("m-2") >= 0
        },
        {
            label: "update t0 to M-0 (m-0 must disappear)",
            messages: [buildTreeUpdateMessage(surfaceId, 3, "M")],
            check: (s: string): boolean => s.indexOf("M-0") >= 0 && s.indexOf("m-0") < 0
        },
        {
            label: "remove t2 (M-2 must disappear)",
            messages: [buildTreeUpdateMessage(surfaceId, 2, "M")],
            check: (s: string): boolean => s.indexOf("M-2") < 0
        },
    ]
    RunApplication(IncrementalTestUi, {
        appTitle: "incremental-redraw-test",
        frameWidth: 400,
        frameHeight: 800,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            const driver = new IncrementalRedrawDriver(surfaceId, source, control, app.getDispatcher(), phases)
            driver.start()
        },
    })
    new StdProcess.ProcessManager().exit(0)
}

/**
 * Binding-redraw test: a Text whose content is a DataBinding (`/msg`), updated via
 * updateDataModel WITHOUT resending the component. This is the chat streaming pattern
 * (token text grows through data-model updates). Asserts the bound text re-renders on
 * each data-model change.
 */
export function runBindingRedrawTest(surfaceId: string): void {
    const source = new BlockingChunkReader()
    incrementalSource = source
    const components = columnComponent("root", ["bt"]) + "," + boundTextComponent("bt", "/msg")
    const phases: IncPhase[] = [
        {
            label: "create + boundText(/msg=alpha)",
            messages: [
                createSurfaceMessage(surfaceId),
                updateComponentsRaw(surfaceId, "[" + components + "]"),
                updateDataModelMessage(surfaceId, "/msg", "\"alpha\""),
            ],
            check: (s: string): boolean => s.indexOf("alpha") >= 0
        },
        {
            label: "updateDataModel /msg=beta (no component resend)",
            messages: [updateDataModelMessage(surfaceId, "/msg", "\"beta\"")],
            check: (s: string): boolean => s.indexOf("beta") >= 0 && s.indexOf("alpha") < 0
        },
        {
            label: "updateDataModel /msg=gamma",
            messages: [updateDataModelMessage(surfaceId, "/msg", "\"gamma\"")],
            check: (s: string): boolean => s.indexOf("gamma") >= 0 && s.indexOf("beta") < 0
        },
    ]
    RunApplication(IncrementalTestUi, {
        appTitle: "binding-redraw-test",
        frameWidth: 400,
        frameHeight: 800,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            const driver = new IncrementalRedrawDriver(surfaceId, source, control, app.getDispatcher(), phases)
            driver.start()
        },
    })
    new StdProcess.ProcessManager().exit(0)
}

// ---------------------------------------------------------------------------
// E2E click -> UI-update latency test.
//
// A plain counter Button (not A2UI — isolates the render/event-loop latency that
// FrameData/screenshot changes can affect). Each iteration: inject a click, then poll
// frames (with semantics) until the button text reflects the incremented counter, and
// record ms from click to reflected frame. Reports avg / p50 / p99 / max over N clicks.
// ---------------------------------------------------------------------------

@memo
function ClickLatencyApp(_app: ApplicationContext): void {
    const count = rememberMutableState(0)
    Column({}) {
        Button({
            text: count.value.toString() + "#",
            onClick: (): void => { console.log("[LATENCY] onClick fired"); count.value = count.value + 1 },
        })
    }
}

class ClickLatencyDriver {
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private readonly clicks: int
    private readonly x: int
    private readonly y: int
    private latencies: number[] = []
    private done: int = 0
    private pollAttempts: int = 0
    private readonly startMs: number

    constructor(control: ApplicationControl, dispatcher: Dispatcher, clicks: int, x: int, y: int) {
        this.control = control
        this.dispatcher = dispatcher
        this.clicks = clicks
        this.x = x
        this.y = y
        this.startMs = nowMs()
    }

    start(): void {
        // Let the app mount + render the initial frame, then begin clicking.
        this.dispatcher.setTimeout(() => this.nextClick(), 300)
    }

    private nextClick(): void {
        if (this.done >= this.clicks) {
            this.report()
            return
        }
        const expected = (this.done + 1).toString() + "#"
        const t0 = nowMs()
        this.pollAttempts = 0
        this.control.injectClick(this.x, this.y)
        this.poll(t0, expected)
    }

    private poll(t0: number, expected: string): void {
        this.control.getFrameDataThen((_f: FrameData | undefined, sem: string | undefined) => {
            const s = sem ?? ""
            if (s.indexOf(expected) >= 0) {
                const ms = nowMs() - t0
                this.latencies.push(ms)
                console.log(`[LATENCY] click ${this.done + 1}: ${ms.toFixed(1)}ms`)
                this.done++
                this.dispatcher.setTimeout(() => this.nextClick(), 0)
            } else {
                this.pollAttempts++
                if (this.pollAttempts > 60) {
                    // Click not reflected in ~60 frames — dump diagnostics and bail.
                    console.log(`[LATENCY] click ${this.done + 1} NOT reflected after ${this.pollAttempts} frames; expected "${expected}"`)
                    console.log(`[LATENCY] semantics: ${s.substring(0, 2000)}`)
                    this.control.exitApp(1)
                    return
                }
                this.dispatcher.setTimeout(() => this.poll(t0, expected), 0)
            }
        }, { captureSemantics: true })
    }

    private report(): void {
        const n = this.latencies.length
        if (n === 0) {
            console.log("[LATENCY] no samples collected")
            this.control.exitApp(1)
            return
        }
        let sum = 0.0
        let mx = 0.0
        for (const l of this.latencies) { sum += l; if (l > mx) mx = l }
        const avg = sum / n.toDouble()
        const sorted = this.latencies.slice().sort((a: number, b: number): int => (a < b ? -1 : (a > b ? 1 : 0)))
        const p50 = sorted[(n / 2).toInt()]
        const p99idx = (n.toDouble() * 0.99).toInt()
        const p99 = sorted[p99idx >= n ? n - 1 : p99idx]
        console.log(`[LATENCY] click->UI over ${n} clicks: avg=${avg.toFixed(1)}ms p50=${p50.toFixed(1)}ms p99=${p99.toFixed(1)}ms max=${mx.toFixed(1)}ms (total ${nowMs() - this.startMs}ms)`)
        this.control.exitApp(0)
    }
}

export function runClickLatencyTest(clicks: int): void {
    const x = envIntC("STRESS_CLICK_X", 200)
    const y = envIntC("STRESS_CLICK_Y", 21)
    RunApplication(ClickLatencyApp, {
        appTitle: "click-latency",
        frameWidth: 400,
        frameHeight: 300,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            console.log(`[LATENCY] starting ${clicks} clicks at (${x},${y})`)
            const driver = new ClickLatencyDriver(control, app.getDispatcher(), clicks, x, y)
            driver.start()
        },
    })
    new StdProcess.ProcessManager().exit(0)
}
