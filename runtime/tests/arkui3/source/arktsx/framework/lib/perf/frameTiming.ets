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

/**
 * Frame-level perf introspection for the render loop.
 *
 * FrameTimingObserver is owned by AppImpl and records, per frame, the
 * wall-clock cost of the three render phases plus the frame interval, into
 * a bounded ring buffer. snapshot() aggregates those into FPS, percentiles,
 * jank, RSS, cold-start and the raw frame series — the data qa/perf uses to
 * reason about where a slow frame's time actually went.
 *
 * Always-on by design: this is production telemetry, so recording runs for
 * every app without opt-in. The per-frame cost is bounded and flat — four
 * Libc.gettimeofday_us() direct-interop clock reads plus field writes into
 * a pre-allocated ring slot (no allocation), well under a microsecond per
 * frame. The render loops skip even the clock reads when the observer is
 * disabled (enable(false)), so the off path costs two field reads.
 *
 * Phase semantics (measured around the RunApplication loop, so they are the
 * whole-loop wall-clock, not the runtime's internal view):
 *   update    — updateStateManager() (dirty-state snapshot)
 *   recompute — recomputeInnerState() (memo recompute: build + measure + layout)
 *   draw      — drawSync exactly; in the async loop the segment also covers
 *               waitDrawComplete() — the PREVIOUS frame's pending draws — so
 *               there a slow draw surfaces in the next frame's draw bucket
 *
 * The RuntimeProfiler counters (invalidations, computes, builds, real vs
 * cached draws, measures/layouts, and the runtime's own phase max times)
 * live in RuntimeProfiler, which exposes them only as a report string and
 * only while enabled; snapshot() parses that report into
 * RuntimeProfilerStats. RuntimeProfiler is opt-in (ApplicationOptions.perf,
 * toggled at runtime via the set_perf grasp command) because its per-state
 * counters cost time — numbers captured with it enabled are slightly
 * inflated by the observation itself, so measure frame budgets with perf
 * off. The counters are emitted on specific runtime paths only
 * (invalidation fires on post-composition state sets, realDraw/cachedDraw
 * on the dirty draw path, builds/computes through the instrumented scopeEx
 * entry), so in a configuration that exercises none of them — a headless
 * dump-pumped run, verified — they legitimately read zero; the phase max
 * times always populate.
 *
 * Threading: snapshot() reads the ring without synchronization. In test
 * mode the main loop is parked between frames, so a dispatcher-thread read
 * is exact; in async mode the render thread rewrites slots concurrently,
 * and each slot carries a seqlock generation so a snapshot can drop a slot
 * that was rewritten mid-copy instead of mixing two frames. Call
 * getPerfSnapshot() from the main thread for exact reads.
 */

import { RuntimeProfiler } from "arkui.incremental.runtime"
import { Libc } from "arktsx.libc"
import { MemoryPressure } from "../memory/pressure"

/** Microseconds in a 60 Hz frame — the default jank budget. */
const JANK_BUDGET_US: long = 16667
/** One second in microseconds — the trailing FPS window. */
const ONE_SECOND_US: long = 1000000
/** RSS sampled once per this many frames (~1 s at 60 Hz) to keep the observer cheap. */
const RSS_SAMPLE_EVERY: int = 60

/** One frame's recorded timings. */
export class FrameSample {
    /**
     * Seqlock generation, bumped around each rewrite: odd while the writer
     * is mid-slot. Readers skip a slot whose generation changed during the
     * copy — that copy would otherwise mix two frames.
     */
    seq: int = 0
    frameStartUs: long = 0
    /** Interval from the previous frame start; 0 for the first frame. */
    totalUs: long = 0
    updateUs: long = 0
    recomputeUs: long = 0
    drawUs: long = 0
    rssKb: long = 0
}

/** Percentile/avg/max aggregate over a set of frame durations. */
export interface FramePhaseStats {
    p50Us: long
    p95Us: long
    p99Us: long
    avgUs: double
    /** Single worst sample — the frame/phase to open first when diagnosing. */
    maxUs: long
}

/** RuntimeProfiler counters parsed from RuntimeProfiler.getReport(). */
export interface RuntimeProfilerStats {
    invalidations: long
    computes: long
    builds: long
    nodes: long
    realDraws: long
    cachedDraws: long
    measures: long
    layouts: long
    profilerFps: double
    /** Running-max phase times (µs) from the runtime's internal instrumentation. */
    updateMaxUs: long
    buildMaxUs: long
    layoutMaxUs: long
    drawMaxUs: long
}

/** The queryable perf snapshot — what get_perf / getPerfSnapshot return. */
export interface PerfSnapshot {
    enabled: boolean
    frameCount: long
    /** Trailing-window frames per second. */
    fps: double
    frameTimeUs: FramePhaseStats
    updateUs: FramePhaseStats
    recomputeUs: FramePhaseStats
    drawUs: FramePhaseStats
    jankCount: long
    jankBudgetUs: long
    rssKb: long
    /** Observer start to first frame; 0 until the first frame is recorded. */
    coldStartUs: long
    runtimeProfilerReport: string
    runtimeProfiler: RuntimeProfilerStats
    /** The recent frame series (oldest first) — the timeline for localizing a jank. */
    frames: FrameSample[]
}

function ascendingLong(a: long, b: long): int {
    if (a < b) {
        return -1
    }
    if (a > b) {
        return 1
    }
    return 0
}

/** Percentile of an already-ascending array. */
function percentileOfSorted(sorted: long[], fraction: double): long {
    if (sorted.length === 0) {
        return 0
    }
    const idx: int = Double.toInt(fraction * (sorted.length - 1) + 0.5)
    return sorted[idx]
}

/** The `fraction`th percentile (0..1) of `values`; 0 for an empty set. */
export function percentileUs(values: long[], fraction: double): long {
    if (values.length === 0) {
        return 0
    }
    const sorted = values.slice(0)
    sorted.sort(ascendingLong)
    return percentileOfSorted(sorted, fraction)
}

function phaseStats(values: long[]): FramePhaseStats {
    let sum: long = 0
    let max: long = 0
    for (let i: int = 0; i < values.length; i++) {
        sum += values[i]
        if (values[i] > max) {
            max = values[i]
        }
    }
    // one sort shared by all three percentiles — this runs per phase per snapshot
    const sorted = values.slice(0)
    sorted.sort(ascendingLong)
    const avgUs = values.length > 0 ? sum.toDouble() / values.length.toDouble() : 0.0
    const stats: FramePhaseStats = {
        p50Us: percentileOfSorted(sorted, 0.5.toDouble()),
        p95Us: percentileOfSorted(sorted, 0.95.toDouble()),
        p99Us: percentileOfSorted(sorted, 0.99.toDouble()),
        avgUs: avgUs,
        maxUs: max,
    }
    return stats
}

/** "max / current" → the max half, in µs. */
function parseMaxUs(value: string): long {
    const slash = value.indexOf(" / ")
    const maxPart = slash < 0 ? value : value.substring(0, slash)
    return Double.parseFloat(maxPart.trim()).toLong()
}

/** Parse the stable `key: value` lines of a RuntimeProfiler report. */
export function parseRuntimeProfilerReport(report: string): RuntimeProfilerStats {
    const stats: RuntimeProfilerStats = {
        invalidations: 0,
        computes: 0,
        builds: 0,
        nodes: 0,
        realDraws: 0,
        cachedDraws: 0,
        measures: 0,
        layouts: 0,
        profilerFps: 0.0,
        updateMaxUs: 0,
        buildMaxUs: 0,
        layoutMaxUs: 0,
        drawMaxUs: 0,
    }
    if (report.length === 0) {
        return stats
    }
    const lines = report.split("\n")
    for (let i: int = 0; i < lines.length; i++) {
        const colon = lines[i].indexOf(": ")
        if (colon < 0) {
            continue
        }
        const key = lines[i].substring(0, colon)
        const value = lines[i].substring(colon + 2).trim()
        if (value.length === 0) {
            continue
        }
        if (key === "invalidations") {
            stats.invalidations = Double.parseFloat(value).toLong()
        } else if (key === "computes") {
            stats.computes = Double.parseFloat(value).toLong()
        } else if (key === "builds") {
            stats.builds = Double.parseFloat(value).toLong()
        } else if (key === "nodes") {
            stats.nodes = Double.parseFloat(value).toLong()
        } else if (key === "realDraws") {
            stats.realDraws = Double.parseFloat(value).toLong()
        } else if (key === "cachedDraws") {
            stats.cachedDraws = Double.parseFloat(value).toLong()
        } else if (key === "measures") {
            stats.measures = Double.parseFloat(value).toLong()
        } else if (key === "layouts") {
            stats.layouts = Double.parseFloat(value).toLong()
        } else if (key === "FPS") {
            stats.profilerFps = Double.parseFloat(value)
        } else if (key === "update states (mks)") {
            stats.updateMaxUs = parseMaxUs(value)
        } else if (key === "build root node (mks)") {
            stats.buildMaxUs = parseMaxUs(value)
        } else if (key === "layout view (mks)") {
            stats.layoutMaxUs = parseMaxUs(value)
        } else if (key === "draw view (mks)") {
            stats.drawMaxUs = parseMaxUs(value)
        }
    }
    return stats
}

export class FrameTimingObserver {
    private readonly ring: FrameSample[]
    private readonly capacity: int
    private readonly jankBudgetUs: long
    private head: int = 0
    private count: int = 0
    private enabled: boolean = true
    private startUs: long = 0
    private firstFrameUs: long = 0
    private lastFrameStartUs: long = 0
    private frameCount: long = 0
    private framesSinceRss: int = 0
    private lastRssKb: long = 0

    constructor(capacity: int = 512, jankBudgetUs: long = JANK_BUDGET_US) {
        this.capacity = capacity > 0 ? capacity : 1
        this.jankBudgetUs = jankBudgetUs
        this.ring = new Array<FrameSample>()
        for (let i: int = 0; i < this.capacity; i++) {
            this.ring.push(new FrameSample())
        }
        this.startUs = Libc.gettimeofday_us()
    }

    enable(enabled: boolean): void {
        this.enabled = enabled
    }

    isEnabled(): boolean {
        return this.enabled
    }

    reset(): void {
        this.head = 0
        this.count = 0
        this.firstFrameUs = 0
        this.lastFrameStartUs = 0
        this.frameCount = 0
        this.framesSinceRss = 0
        this.lastRssKb = 0
        this.startUs = Libc.gettimeofday_us()
    }

    /**
     * Record one frame. All four timings are microseconds; totalUs is derived
     * from the previous frame's start, so it is 0 on the first recorded frame.
     */
    recordFrame(frameStartUs: long, updateUs: long, recomputeUs: long, drawUs: long): void {
        if (!this.enabled) {
            return
        }
        const totalUs: long = this.lastFrameStartUs === 0 ? 0 : frameStartUs - this.lastFrameStartUs
        this.lastFrameStartUs = frameStartUs
        if (this.framesSinceRss >= RSS_SAMPLE_EVERY) {
            this.lastRssKb = Libc.getProcessMemoryRSS()
            // Desktop hosts get no OS memory-pressure callback, so the sampled RSS
            // is the pressure signal (see MemoryPressure.observeRss).
            MemoryPressure.observeRss(this.lastRssKb)
            this.framesSinceRss = 0
        }
        this.framesSinceRss++
        const slot = this.ring[this.head]
        slot.seq++
        slot.frameStartUs = frameStartUs
        slot.totalUs = totalUs
        slot.updateUs = updateUs
        slot.recomputeUs = recomputeUs
        slot.drawUs = drawUs
        slot.rssKb = this.lastRssKb
        slot.seq++
        this.head = (this.head + 1) % this.capacity
        if (this.count < this.capacity) {
            this.count++
        }
        this.frameCount++
        if (this.firstFrameUs === 0) {
            this.firstFrameUs = frameStartUs
        }
    }

    snapshot(): PerfSnapshot {
        const n = this.count
        const h = this.head
        const totals = new Array<long>()
        const updates = new Array<long>()
        const recomputes = new Array<long>()
        const draws = new Array<long>()
        const frames = new Array<FrameSample>()
        for (let i: int = 0; i < n; i++) {
            const idx = (h - n + i + this.capacity) % this.capacity
            const src = this.ring[idx]
            const seqBefore = src.seq
            if (seqBefore % 2 !== 0) {
                continue
            }
            const frameStartUs = src.frameStartUs
            const totalUs = src.totalUs
            const updateUs = src.updateUs
            const recomputeUs = src.recomputeUs
            const drawUs = src.drawUs
            const rssKb = src.rssKb
            if (src.seq !== seqBefore) {
                continue
            }
            totals.push(totalUs)
            updates.push(updateUs)
            recomputes.push(recomputeUs)
            draws.push(drawUs)
            const copy = new FrameSample()
            copy.frameStartUs = frameStartUs
            copy.totalUs = totalUs
            copy.updateUs = updateUs
            copy.recomputeUs = recomputeUs
            copy.drawUs = drawUs
            copy.rssKb = rssKb
            frames.push(copy)
        }
        let jank: long = 0
        for (let i: int = 0; i < totals.length; i++) {
            if (totals[i] > this.jankBudgetUs) {
                jank++
            }
        }
        const coldStart: long = this.firstFrameUs === 0 ? 0 : this.firstFrameUs - this.startUs
        const report = RuntimeProfiler.enabled() ? RuntimeProfiler.instance?.getReport() ?? "" : ""
        const snapshot: PerfSnapshot = {
            enabled: this.enabled,
            frameCount: this.frameCount,
            fps: this.computeFps(),
            frameTimeUs: phaseStats(totals),
            updateUs: phaseStats(updates),
            recomputeUs: phaseStats(recomputes),
            drawUs: phaseStats(draws),
            jankCount: jank,
            jankBudgetUs: this.jankBudgetUs,
            rssKb: this.lastRssKb,
            coldStartUs: coldStart,
            runtimeProfilerReport: report,
            runtimeProfiler: parseRuntimeProfilerReport(report),
            frames: frames,
        }
        return snapshot
    }

    private computeFps(): double {
        if (this.count < 2) {
            return 0.0
        }
        const newestIdx = (this.head - 1 + this.capacity) % this.capacity
        const newestUs = this.ring[newestIdx].frameStartUs
        let frames: int = 0
        let oldestUs: long = newestUs
        for (let i: int = 0; i < this.count; i++) {
            const idx = (this.head - 1 - i + this.capacity) % this.capacity
            const startUs = this.ring[idx].frameStartUs
            frames++
            oldestUs = startUs
            if (newestUs - startUs >= ONE_SECOND_US) {
                break
            }
        }
        const spanUs = newestUs - oldestUs
        if (spanUs <= 0) {
            return 0.0
        }
        return (frames - 1).toDouble() * 1000000.0 / spanUs.toDouble()
    }
}

function phaseToJson(stats: FramePhaseStats): jsonx.JsonElement {
    const el = new jsonx.JsonElement()
    el.setElement("p50Us", jsonx.JsonElement.createLong(stats.p50Us))
    el.setElement("p95Us", jsonx.JsonElement.createLong(stats.p95Us))
    el.setElement("p99Us", jsonx.JsonElement.createLong(stats.p99Us))
    el.setElement("avgUs", jsonx.JsonElement.createDouble(stats.avgUs))
    el.setElement("maxUs", jsonx.JsonElement.createLong(stats.maxUs))
    return el
}

function frameToJson(frame: FrameSample): jsonx.JsonElement {
    const el = new jsonx.JsonElement()
    el.setElement("frameStartUs", jsonx.JsonElement.createLong(frame.frameStartUs))
    el.setElement("totalUs", jsonx.JsonElement.createLong(frame.totalUs))
    el.setElement("updateUs", jsonx.JsonElement.createLong(frame.updateUs))
    el.setElement("recomputeUs", jsonx.JsonElement.createLong(frame.recomputeUs))
    el.setElement("drawUs", jsonx.JsonElement.createLong(frame.drawUs))
    el.setElement("rssKb", jsonx.JsonElement.createLong(frame.rssKb))
    return el
}

function runtimeProfilerToJson(stats: RuntimeProfilerStats): jsonx.JsonElement {
    const el = new jsonx.JsonElement()
    el.setElement("invalidations", jsonx.JsonElement.createLong(stats.invalidations))
    el.setElement("computes", jsonx.JsonElement.createLong(stats.computes))
    el.setElement("builds", jsonx.JsonElement.createLong(stats.builds))
    el.setElement("nodes", jsonx.JsonElement.createLong(stats.nodes))
    el.setElement("realDraws", jsonx.JsonElement.createLong(stats.realDraws))
    el.setElement("cachedDraws", jsonx.JsonElement.createLong(stats.cachedDraws))
    el.setElement("measures", jsonx.JsonElement.createLong(stats.measures))
    el.setElement("layouts", jsonx.JsonElement.createLong(stats.layouts))
    el.setElement("profilerFps", jsonx.JsonElement.createDouble(stats.profilerFps))
    el.setElement("updateMaxUs", jsonx.JsonElement.createLong(stats.updateMaxUs))
    el.setElement("buildMaxUs", jsonx.JsonElement.createLong(stats.buildMaxUs))
    el.setElement("layoutMaxUs", jsonx.JsonElement.createLong(stats.layoutMaxUs))
    el.setElement("drawMaxUs", jsonx.JsonElement.createLong(stats.drawMaxUs))
    return el
}

/**
 * Serialize a snapshot for the get_perf grasp command / wire transport.
 * `includeFrames: false` drops the raw frame series — by far the largest
 * part of the payload — for consumers that only read the aggregates.
 */
export function perfSnapshotToJsonElement(
    snapshot: PerfSnapshot,
    includeFrames: boolean = true
): jsonx.JsonElement {
    const el = new jsonx.JsonElement()
    el.setElement("enabled", jsonx.JsonElement.createBoolean(snapshot.enabled))
    el.setElement("frameCount", jsonx.JsonElement.createLong(snapshot.frameCount))
    el.setElement("fps", jsonx.JsonElement.createDouble(snapshot.fps))
    el.setElement("frameTimeUs", phaseToJson(snapshot.frameTimeUs))
    el.setElement("updateUs", phaseToJson(snapshot.updateUs))
    el.setElement("recomputeUs", phaseToJson(snapshot.recomputeUs))
    el.setElement("drawUs", phaseToJson(snapshot.drawUs))
    el.setElement("jankCount", jsonx.JsonElement.createLong(snapshot.jankCount))
    el.setElement("jankBudgetUs", jsonx.JsonElement.createLong(snapshot.jankBudgetUs))
    el.setElement("rssKb", jsonx.JsonElement.createLong(snapshot.rssKb))
    el.setElement("coldStartUs", jsonx.JsonElement.createLong(snapshot.coldStartUs))
    el.setElement("runtimeProfilerReport", jsonx.JsonElement.createString(snapshot.runtimeProfilerReport))
    el.setElement("runtimeProfiler", runtimeProfilerToJson(snapshot.runtimeProfiler))
    if (includeFrames) {
        const frames = new Array<jsonx.JsonElement>()
        for (let i: int = 0; i < snapshot.frames.length; i++) {
            frames.push(frameToJson(snapshot.frames[i]))
        }
        el.setElement("frames", jsonx.JsonElement.createArray(frames))
    }
    return el
}

/** String form of a snapshot (tests, logging). */
export function perfSnapshotToJson(snapshot: PerfSnapshot): string {
    return JSON.stringifyJsonElement(perfSnapshotToJsonElement(snapshot))
}
