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

import { Dispatcher, Process, ensureDirSync, mkdirSync, writeBufferToFile, writeFileSync } from "arktsx.io"
import { ApplicationContext, ApplicationControl, RunApplication } from "arktsx.ui"
import { FrameData } from "arktsx.graphics"
import { assessCase, reportToJSON, reportToJSONLine } from "arktsx.aesthetics"
import { BlockingChunkReader, QuiesceState, freshQuiesceState, waitQuiescentThen, loadCase } from "arktsx.a2ui"
import { A2uiStreamHost, StreamSource } from "./streamHost"

export interface SweepOptions {
    frameWidth: int
    frameHeight: int
    emptyThreshold: int // semantics shorter than this (and not crashed) => EMPTY
}

export interface FileResult {
    path: string
    status: string // OK | CRASH | EMPTY | PARSE_ERROR
    reason: string
    bytes: int
    semanticsLen: int
}

const REPORT_PATH = "build/a2ui-sweep-report.json"

// `control.exitApp()` stops the render loop but does not terminate the Panda process
// (without an explicit exit the headless run hangs). Set before exitApp; the trailing
// Process.exit() after RunApplication returns actually terminates with this code.
// (If exitApp's closeFrame teardown SIGSEGVs for a given file, the process dies there
// — fine: the result line is already on stdout before exitApp.)
let processExitCode: int = 0

// Current SurfaceManager for cleanup between files in sweep mode.
// Set by A2uiStreamHost's onManagerReady callback.
// When set, each rendered frame is also dumped to build/screenshots/<rel>.png for the
// vision render-correctness pass.
const screenshotsEnabled: boolean = Process.current().getEnv("A2UI_SCREENSHOTS") === "1"
const SCREENSHOTS_DIR = "build/screenshots"

function screenshotName(rel: string): string {
    return baseName(rel) + ".png"
}

/** Flat, extension-less name for a case file (used for png/txt/log artifacts). */
export function baseName(rel: string): string {
    let out = ""
    for (let i = 0; i < rel.length; i++) {
        const c = rel.charCodeAt(i)
        if (c === 47) out += "_" // '/' -> '_' (flat namespace)
        else out += rel.charAt(i)
    }
    if (out.length >= 5 && out.substring(out.length - 5) === ".json") {
        out = out.substring(0, out.length - 5)
    }
    return out
}

const dumpReports: boolean = Process.current().getEnv("A2UI_DUMP_REPORTS") === "1"
const REPORTS_DIR = "build/reports"
const AESTHETICS_DIR = "build/aesthetics"

/**
 * Assess the currently settled screen (L0 aesthetics estimator) and emit the
 * `[A2UI-AESTHETICS] <json>` machine line collected by sweep.sh. Must run inside
 * a getFrameDataThen callback — the same settled frame the semantics capture uses.
 * With A2UI_DUMP_REPORTS=1 the full report (violations + directives) also goes
 * to build/aesthetics/<case>.json.
 */
function emitAesthetics(control: ApplicationControl, rel: string): void {
    const rootNode = control.getRootComponentNode()
    if (rootNode === undefined) return
    // Scoped to the case subtree (a2uiId "root") so panel and sweep measure
    // the same geometry; falls back to the whole tree when unstamped.
    const report = assessCase(rootNode, "root", rel, [])
    if (report === undefined) return
    console.log("[A2UI-AESTHETICS] " + reportToJSONLine(report))
    if (dumpReports) {
        try {
            ensureDirSync(AESTHETICS_DIR)
            writeFileSync(AESTHETICS_DIR + "/" + baseName(rel) + ".json", reportToJSON(report))
        } catch (e) {
            console.log("[A2UI-SWEEP] aesthetics dump failed " + rel + ": " + e)
        }
    }
}

// A2UI_PACE_MS: 0 (default) = batch mode (all messages pushed before first render);
// >0 = paced streaming: one message per interval with render frames in between.
function paceMs(): int {
    const v = Process.current().getEnv("A2UI_PACE_MS")
    if (v.length === 0) return 0
    const parsed = parseInt(v)
    if (isNaN(parsed) || parsed < 0) return 0
    return parsed.toInt()
}

/** Integer env lookup with a default; a missing or malformed value falls back. */
export function envInt(name: string, def: int): int {
    const v = Process.current().getEnv(name)
    if (v.length === 0) return def
    const parsed = parseInt(v)
    if (isNaN(parsed)) return def
    return parsed.toInt()
}

export function relativize(path: string, base: string): string {
    if (path.length > base.length && path.substring(0, base.length) === base) {
        let r = path.substring(base.length)
        if (r.length > 0 && r.charCodeAt(0) === 47) r = r.substring(1) // '/'
        return r
    }
    return path
}

function firstLine(s: string): string {
    const nl = s.indexOf("\n")
    let line = nl >= 0 ? s.substring(0, nl) : s
    if (line.length > 160) line = line.substring(0, 160)
    return line
}

/**
 * Drives the sweep: for each file, pushes its command messages into the shared
 * streaming source, drains the pipeline across render frames, captures semantics,
 * and classifies the outcome. Renderer exceptions are contained by the framework
 * (rendered as an "Application crashed" overlay) so one bad file never aborts the run.
 */

// ── Shared visual-quiescence helper ────────────────────────────────────────
// No framework render-complete event exists (checked arkui3 framework + the
// solveme app: both rely on settle/idle timing — solveme uses a 3s debounced
// idle animator). Async content (image loads, spinners, fade-ins) keeps
// mutating frames after the command stream drains, so we poll frames and
// proceed only after two consecutive frames are pixel-identical (cheap
// JPEG-digest compare) AND the semantic string is unchanged. Mirrors
// solveme's debounce; hard-capped so a permanently animating UI cannot
// stall the sweep. Implementation lives in harnessCommon.ets.

const MIN_SETTLE_MS: int = 1000
const MAX_SETTLE_MS: int = 5000

class FileSetDriver {
    private files: string[]
    private baseDir: string
    private source: StreamSource
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private results: FileResult[] = []
    private index: int = 0
    private currentSurfaceIds: string[] = []
    private readonly startMs: number
    private readonly emptyThreshold: int
    private quiesce: QuiesceState = freshQuiesceState()

    constructor(
        files: string[],
        baseDir: string,
        source: StreamSource,
        control: ApplicationControl,
        dispatcher: Dispatcher,
        emptyThreshold: int
    ) {
        this.files = files
        this.baseDir = baseDir
        this.source = source
        this.control = control
        this.dispatcher = dispatcher
        this.emptyThreshold = emptyThreshold
        this.startMs = Date.now().toDouble()
    }

    start(): void {
        console.log(`[A2UI-SWEEP] files=${this.files.length} base=${this.baseDir} threshold=${this.emptyThreshold}`)
        this.dispatcher.setTimeout(() => this.next(), 200)
    }

    private next(): void {
        if (this.index >= this.files.length) {
            this.finish()
            return
        }
        const f = this.files[this.index]
        const rel = relativize(f, this.baseDir)
        const loaded = loadCase(f)
        if (!loaded.ok) {
            this.record(rel, "PARSE_ERROR", loaded.error, 0, 0)
            this.index++
            this.dispatcher.setTimeout(() => this.next(), 0)
            return
        }
        // Clear all surface state between files so surfaceId reuse is safe.
        this.source.manager?.cleanup()
        this.currentSurfaceIds = loaded.surfaceIds
        console.log(`[A2UI-SWEEP] BEGIN ${rel} (msgs=${loaded.peakCount}/${loaded.messages.length} surfaces=${loaded.surfaceIds.length})`)
        const pace = paceMs()
        if (pace > 0) {
            this.pacedMessages = loaded.messages
            this.pacedCount = loaded.peakCount
            this.pacedIndex = 0
            this.pacedRel = rel
            this.pacedBytes = loaded.bytes
            this.pushNextPaced(pace)
            return
        }
        for (let i = 0; i < loaded.peakCount; i++) this.source.reader.push(loaded.messages[i])
        this.index++
        this.drainThenCapture(rel, loaded.bytes)
    }

    private pacedMessages: string[] = []
    private pacedCount: int = 0
    private pacedIndex: int = 0
    private pacedRel: string = ""
    private pacedBytes: int = 0

    private pushNextPaced(pace: int): void {
        if (this.pacedIndex >= this.pacedCount) {
            this.index++
            this.dispatcher.setTimeout(() => this.drainThenCapture(this.pacedRel, this.pacedBytes), 50)
            return
        }
        this.source.reader.push(this.pacedMessages[this.pacedIndex])
        this.pacedIndex++
        this.dispatcher.setTimeout(() => this.pushNextPaced(pace), pace)
    }

    private drainThenCapture(rel: string, bytes: int): void {
        this.control.getFrameDataThen((_f: FrameData | undefined, _sem: string | undefined) => {
            if (!this.source.reader.isDrained()) {
                this.dispatcher.setTimeout(() => this.drainThenCapture(rel, bytes), 0)
                return
            }
            waitQuiescentThen(this.control, this.dispatcher, this.quiesce, () => { this.capture(rel, bytes) }, 0, MIN_SETTLE_MS, MAX_SETTLE_MS)
            return
        })
    }

    private capture(rel: string, bytes: int): void {
        this.control.getFrameDataThen((frame: FrameData | undefined, sem: string | undefined) => {
            const s = sem ?? ""
            const len: int = s.length
            const crashed = s.indexOf("Application crashed") >= 0
            let status = "OK"
            let reason = ""
            if (crashed) {
                status = "CRASH"
                reason = firstLine(s)
            } else if (len < this.emptyThreshold) {
                status = "EMPTY"
                reason = "semantics len " + len.toString()
            }
            // Save screenshot for visual inspection (same logic as OneFileDriver)
            if (screenshotsEnabled && frame !== undefined && len >= this.emptyThreshold) {
                try {
                    ensureDirSync(SCREENSHOTS_DIR)
                    const png = frame.toPNG()
                    writeBufferToFile(SCREENSHOTS_DIR + "/" + screenshotName(rel), png)
                    png.close()
                } catch (e) {
                    console.log("[A2UI-SWEEP] screenshot failed " + rel + ": " + e)
                }
            }
            // Dump semantics report for text-based inspection
            if (dumpReports && len > 0) {
                try {
                    ensureDirSync(REPORTS_DIR)
                    writeFileSync(REPORTS_DIR + "/" + baseName(rel) + ".txt", s)
                } catch (e) {
                    console.log("[A2UI-SWEEP] report dump failed " + rel + ": " + e)
                }
            }
            emitAesthetics(this.control, rel)
            this.record(rel, status, reason, bytes, len)
            this.dispatcher.setTimeout(() => this.next(), 0)
        }, { captureSemantics: true })
    }

    private record(rel: string, status: string, reason: string, bytes: int, semanticsLen: int): void {
        this.results.push({ path: rel, status, reason, bytes, semanticsLen })
        const rsn = reason.length > 0 ? " :: " + reason : ""
        console.log(`[A2UI-SWEEP] RESULT ${status} ${rel}${rsn}`)
    }

    private finish(): void {
        let ok = 0
        let crash = 0
        let empty = 0
        let parse = 0
        for (const r of this.results) {
            if (r.status === "OK") ok++
            else if (r.status === "CRASH") crash++
            else if (r.status === "EMPTY") empty++
            else if (r.status === "PARSE_ERROR") parse++
        }
        const dur = Date.now().toDouble() - this.startMs
        console.log(
            `[A2UI-SWEEP] SUMMARY total=${this.results.length} ok=${ok} empty=${empty}` +
            ` crash=${crash} parse_error=${parse} dur=${dur}ms`
        )
        let shown = 0
        for (const r of this.results) {
            if (r.status === "CRASH" || r.status === "PARSE_ERROR" || r.status === "EMPTY") {
                console.log(`[A2UI-SWEEP] FAIL ${r.path} (${r.status}) :: ${r.reason}`)
                shown++
                if (shown >= 40) break
            }
        }
        writeReport(this.results)
        processExitCode = (crash + parse) > 0 ? 1 : 0
        this.control.exitApp(processExitCode)
    }
}

function writeReport(results: FileResult[]): void {
    const entries: jsonx.JsonElement[] = []
    for (let i = 0; i < results.length; i++) {
        const r = results[i]
        const entry: jsonx.JsonElement = new jsonx.JsonElement()
        entry.setElement("path", jsonx.JsonElement.createString(r.path))
        entry.setElement("status", jsonx.JsonElement.createString(r.status))
        entry.setElement("reason", jsonx.JsonElement.createString(r.reason))
        entry.setElement("bytes", jsonx.JsonElement.createInteger(r.bytes))
        entry.setElement("semanticsLen", jsonx.JsonElement.createInteger(r.semanticsLen))
        entries.push(entry)
    }
    const out: string = JSON.stringifyJsonElement(jsonx.JsonElement.createArray(entries))
    try {
        mkdirSync("build")
        writeFileSync(REPORT_PATH, out)
        console.log(`[A2UI-SWEEP] wrote ${REPORT_PATH} (${out.length} bytes)`)
    } catch (e) {
        console.log(`[A2UI-SWEEP] failed to write ${REPORT_PATH}: ${e}`)
    }
}

/** Entry: mount the streaming host headless and drive the file set. */
export function runSweep(files: string[], baseDir: string, options: SweepOptions): void {
    const streamSource = new StreamSource(new BlockingChunkReader())
    RunApplication((ctx: ApplicationContext) => A2uiStreamHost(ctx, streamSource), {
        appTitle: "a2ui-sweep",
        frameWidth: options.frameWidth,
        frameHeight: options.frameHeight,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            const driver = new FileSetDriver(
                files, baseDir, streamSource, control, app.getDispatcher(), options.emptyThreshold
            )
            driver.start()
        },
    })
    new StdProcess.ProcessManager().exit(processExitCode)
}

// ---------------------------------------------------------------------------
// Per-file isolation driver.
//
// The shared-host sweep can't give accurate per-file pass/fail: once one file's
// content throws during render, the incremental runtime stays in the crashed
// state and every subsequent file reports CRASH. So the full corpus is run one
// file per process (`sweep-one.ets` + scripts/sweep.sh). Each run mounts a fresh
// host, feeds exactly one file, classifies, prints a machine-readable JSON line,
// and exits.
// ---------------------------------------------------------------------------

export interface Classification {
    status: string
    reason: string
}

export function classify(s: string, emptyThreshold: int): Classification {
    const ci = s.indexOf("Application crashed")
    if (ci >= 0) {
        let reason = s.substring(ci, ci + 200)
        const nl = reason.indexOf("\n")
        if (nl >= 0) reason = reason.substring(0, nl)
        return { status: "CRASH", reason }
    }
    const len: int = s.length
    if (len < emptyThreshold) {
        return { status: "EMPTY", reason: "semantics len " + len.toString() }
    }
    return { status: "OK", reason: "" }
}

export function buildResultJson(path: string, status: string, reason: string, bytes: int, semanticsLen: int): string {
    const root: jsonx.JsonElement = new jsonx.JsonElement()
    root.setElement("path", jsonx.JsonElement.createString(path))
    root.setElement("status", jsonx.JsonElement.createString(status))
    root.setElement("reason", jsonx.JsonElement.createString(reason))
    root.setElement("bytes", jsonx.JsonElement.createInteger(bytes))
    root.setElement("semanticsLen", jsonx.JsonElement.createInteger(semanticsLen))
    return JSON.stringifyJsonElement(root)
}

class OneFileDriver {
    private rel: string
    private messages: string[]
    private peakCount: int
    private bytes: int
    private source: StreamSource
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private readonly emptyThreshold: int
    private classified: Classification = { status: "OK", reason: "" }
    private peakSemLen: int = 0
    private quiesce: QuiesceState = freshQuiesceState()

    constructor(
        rel: string,
        messages: string[],
        peakCount: int,
        bytes: int,
        source: StreamSource,
        control: ApplicationControl,
        dispatcher: Dispatcher,
        emptyThreshold: int
    ) {
        this.rel = rel
        this.messages = messages
        this.peakCount = peakCount
        this.bytes = bytes
        this.source = source
        this.control = control
        this.dispatcher = dispatcher
        this.emptyThreshold = emptyThreshold
    }

    start(): void {
        // A2UI_PACE_MS > 0: paced streaming — push one message at a time, letting
        // the render loop produce frames between messages. This reproduces the
        // real streaming behavior (lazy-attach: children referenced before they
        // exist) that the batch mode (all messages pushed up front) cannot test.
        const pace = paceMs()
        if (pace > 0) {
            this.pushIndex = 0
            this.pushNextPaced(pace)
            return
        }
        // Push only the UI-building prefix (before any trailing deleteSurface cleanup)
        // so the rendered surface is present at capture time.
        for (let i = 0; i < this.peakCount; i++) this.source.reader.push(this.messages[i])
        this.dispatcher.setTimeout(() => this.drainPeak(), 50)
    }

    private pushIndex: int = 0

    private pushNextPaced(pace: int): void {
        if (this.pushIndex >= this.peakCount) {
            this.dispatcher.setTimeout(() => this.drainPeak(), 50)
            return
        }
        this.source.reader.push(this.messages[this.pushIndex])
        this.pushIndex++
        this.dispatcher.setTimeout(() => this.pushNextPaced(pace), pace)
    }

    private drainPeak(): void {
        this.control.getFrameDataThen((_f: FrameData | undefined, _sem: string | undefined) => {
            if (!this.source.reader.isDrained()) {
                this.dispatcher.setTimeout(() => { this.drainPeak() }, 0)
                return
            }
            const quiesce = this.quiesce
            const control = this.control
            const dispatcher = this.dispatcher
            const self = this
            waitQuiescentThen(control, dispatcher, quiesce, () => { self.capturePeak() }, 0, MIN_SETTLE_MS, MAX_SETTLE_MS)
            return
        })
    }


    private capturePeak(): void {
        this.control.getFrameDataThen((frame: FrameData | undefined, sem: string | undefined) => {
            const s = sem ?? ""
            this.classified = classify(s, this.emptyThreshold)
            this.peakSemLen = s.length
            if (screenshotsEnabled && frame !== undefined) {
                try {
                    ensureDirSync(SCREENSHOTS_DIR)
                    const png = frame.toPNG()
                    writeBufferToFile(SCREENSHOTS_DIR + "/" + screenshotName(this.rel), png)
                    png.close()
                } catch (e) {
                    console.log("[A2UI-SWEEP] screenshot failed " + this.rel + ": " + e)
                }
            }
            if (dumpReports && s.length > 0) {
                try {
                    ensureDirSync(REPORTS_DIR)
                    writeFileSync(REPORTS_DIR + "/" + baseName(this.rel) + ".txt", s)
                } catch (e) {
                    console.log("[A2UI-SWEEP] report dump failed " + this.rel + ": " + e)
                }
            }
            emitAesthetics(this.control, this.rel)
            // Faithfully replay the remainder (e.g. the trailing deleteSurface cleanup)
            // so no command is dropped — we just don't capture after it.
            for (let i = this.peakCount; i < this.messages.length; i++) this.source.reader.push(this.messages[i])
            if (this.peakCount >= this.messages.length) {
                this.finish()
                return
            }
            this.dispatcher.setTimeout(() => this.drainTail(), 0)
        }, { captureSemantics: true })
    }

    private drainTail(): void {
        this.control.getFrameDataThen((_f: FrameData | undefined, _sem: string | undefined) => {
            if (!this.source.reader.isDrained()) {
                this.dispatcher.setTimeout(() => this.drainTail(), 0)
                return
            }
            this.finish()
        })
    }

    private finish(): void {
        console.log("[A2UI-STATUS] " + this.classified.status + " " + this.rel)
        console.log("[A2UI-JSON] " + buildResultJson(this.rel, this.classified.status, this.classified.reason, this.bytes, this.peakSemLen))
        processExitCode = (this.classified.status === "OK" || this.classified.status === "EMPTY") ? 0 : 1
        this.control.exitApp(processExitCode)
    }
}

/**
 * Run exactly one file in a fresh headless app. Prints:
 *   [A2UI-STATUS] <status> <relpath>          (human, live progress)
 *   [A2UI-JSON]  {path,status,reason,...}     (machine, collected by sweep.sh)
 */
export function runOneFile(file: string, baseDir: string, options: SweepOptions): void {
    const rel = relativize(file, baseDir)
    const loaded = loadCase(file)
    const streamSource = new StreamSource(new BlockingChunkReader())
    RunApplication((ctx: ApplicationContext) => A2uiStreamHost(ctx, streamSource), {
        appTitle: "a2ui-sweep-one",
        frameWidth: options.frameWidth,
        frameHeight: options.frameHeight,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            if (!loaded.ok) {
                console.log("[A2UI-STATUS] PARSE_ERROR " + rel)
                console.log("[A2UI-JSON] " + buildResultJson(rel, "PARSE_ERROR", loaded.error, 0, 0))
                processExitCode = 1
                control.exitApp(processExitCode)
                return
            }
            new OneFileDriver(
                rel, loaded.messages, loaded.peakCount, loaded.bytes, streamSource, control, app.getDispatcher(), options.emptyThreshold
            ).start()
        },
    })
    new StdProcess.ProcessManager().exit(processExitCode)
}

