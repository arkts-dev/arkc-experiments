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

// Persist benchmark results to the host filesystem (arkui3 runs on Linux desktop -> direct disk writes).
// Each run gets its OWN subfolder under OUT_BASE, named by timestamp, containing:
//   benchmark_results.csv     — one row per case (metrics), appended live as each case finishes
//   dfx_llm_responses.jsonl   — one line per case (full raw response), appended live
// The JSONL is compatible with scripts/extract_responses.py from genui_evaluation.
import { readFileSync, writeFileSync, ensureDirSync } from "arktsx.io"
import {
    BenchCase
} from "./cases"
import {
    expectedToolFor,
} from "./tools"
import {
    Suite,
    OutputMode,
    LLMProvider,
} from "./types"
import { outputDir } from "./config"
import { CaseMetrics } from "./metrics"

// Base output directory. Each run writes to OUT_BASE/<timestamp>/.
// Loaded from bench_config.json (see lib/config.ets).
const OUT_BASE: string = outputDir()

// A useful subset of genui's columns (full 32-col fidelity can come later).
const CSV_HEADER: string =
    "timestamp,batchId,set,mode,provider,round,caseId,name,category,expectedTool,success,outputChars,firstTokenMs,firstUiElementMs,e2eMs,promptTokensApprox,promptTokensPerCall,completionTokensApprox,totalTokensApprox,chunkCount,contentDeltaCount,llmCallCount,toolCallCount,intermediateExpressionChars,a2uiJsonChars,skipLines,danglingRefs,selfRefs,componentCount,thinkingDetected,thinkingChunks,malformed,toolNames,toolAccuracy,errorText"

export function outBase(): string { return OUT_BASE }

// ─── Result data classes ────────────────────────────────────────────────────

// Run-level context — constant across all cases in a run. Created once before the loop.
export class BenchRunContext {
    outDir: string
    batchId: string
    suite: Suite
    outputMode: OutputMode
    provider: LLMProvider

    constructor(outDir: string, batchId: string, suite: Suite, outputMode: OutputMode, provider: LLMProvider) {
        this.outDir = outDir
        this.batchId = batchId
        this.suite = suite
        this.outputMode = outputMode
        this.provider = provider
    }
}

// ─── BenchLogger ────────────────────────────────────────────────────────────

// High-level logger for a benchmark run. Creates the output directory, initialises
// CSV/JSONL files, and saves per-case results. Takes CaseMetrics (build up during the run)
// instead of a separate result class — adding a metric means adding a field there, then one
// column in CSV_HEADER and one line here.
export class BenchLogger {
    outDir: string
    batchId: string
    private _started: boolean = false
    private ctx: BenchRunContext

    constructor(suite: Suite, outputMode: OutputMode, provider: LLMProvider) {
        this.batchId = "run_" + Date.now().toString()
        this.outDir = OUT_BASE + "/" + this.batchId
        // Lazy init: the output directory is not created until the first case result
        // is saved. No side effects in the constructor — safe to create a logger for
        // dry-run, testing, or headless mode without touching the filesystem.
        this.ctx = new BenchRunContext(this.outDir, this.batchId, suite, outputMode, provider)
    }

    saveCaseResult(benchCase: BenchCase, caseMetrics: CaseMetrics): void {
        if (!this._started) {
            initRun(this.outDir)
            this._started = true
        }
        const modeStr: string = this.ctx.outputMode.valueOf()
        const providerStr: string = this.ctx.provider.valueOf()
        const e2e: number = Date.now().toDouble() - caseMetrics.t0
        const ts: string = caseMetrics.t0.toString()
        // Per-mode metrics.
        let compCount: int = 0
        let malformed: int = 0
        let skipLines: int = 0
        let intermediateChars: int = 0
        let a2uiChars: int = 0
        let danglingRefs: int = 0
        let selfRefs: int = 0
        if (modeStr == "compact_dsl") {
            compCount = countDslComponents(caseMetrics.resp)
            malformed = countDslErrors(caseMetrics.resp)
            skipLines = malformed
            intermediateChars = countCharsAfterA2ui(caseMetrics.resp)
        } else {
            compCount = countOccurrences(caseMetrics.resp, "\"component\"")
            malformed = countMalformedLines(caseMetrics.resp)
            if (modeStr == "direct_json") {
                a2uiChars = countCharsAfterA2ui(caseMetrics.resp)
                const [dr, sr]: [int, int] = countTreeErrors(caseMetrics.resp)
                danglingRefs = dr
                selfRefs = sr
            }
        }
        const thinking: [boolean, int] = detectThinking(caseMetrics.resp)
        const thinkDetected: boolean = thinking[0]
        const thinkChunks: int = thinking[1]
        const promptPerCall: int = caseMetrics.llmCallCount > 0
            ? caseMetrics.promptTokensApprox / caseMetrics.llmCallCount : 0
        const setName: string = this.ctx.suite + "-" + modeStr
        const expected: string = expectedToolFor(benchCase.id)
        const toolAccuracy: string = expected == "none" ? "n/a" : (caseMetrics.toolNamesStr.indexOf(expected) >= 0 ? "1" : "0")
        const ok: boolean = caseMetrics.resp.length > 0 && (caseMetrics.resp.indexOf("[A2UI]") >= 0 || caseMetrics.resp.indexOf("[TEXT]") >= 0 || caseMetrics.resp.indexOf("[TOOL_CALL]") >= 0 || caseMetrics.resp.indexOf("createSurface") >= 0 || caseMetrics.resp.indexOf("updateComponents") >= 0)
        const row: string = ts + "," + this.ctx.batchId + "," + csvField(setName) + "," + modeStr + "," + providerStr + "," + caseMetrics.round.toString() + ","
            + csvField(benchCase.id) + "," + csvField(benchCase.name) + "," + csvField(benchCase.category) + "," + csvField(benchCase.expectedTool) + ","
            + (ok ? "1" : "0") + ","
            + caseMetrics.resp.length.toString() + "," + caseMetrics.firstTokenMs.toString() + "," + caseMetrics.firstUiElementMs.toString() + "," + e2e.toString() + ","
            + caseMetrics.promptTokensApprox.toString() + "," + promptPerCall.toString() + "," + caseMetrics.completionTokensApprox.toString() + "," + caseMetrics.totalTokensApprox.toString() + ","
            + caseMetrics.chunkCount.toString() + "," + caseMetrics.contentDeltaCount.toString() + ","
            + caseMetrics.llmCallCount.toString() + "," + caseMetrics.toolCallCount.toString() + ","
            + intermediateChars.toString() + "," + a2uiChars.toString() + "," + skipLines.toString() + ","
            + danglingRefs.toString() + "," + selfRefs.toString() + "," + compCount.toString() + ","
            + (thinkDetected ? "1" : "0") + "," + thinkChunks.toString() + "," + malformed.toString() + ","
            + csvField(caseMetrics.toolNamesStr) + "," + toolAccuracy + ","
            + csvField(caseMetrics.errText)
        const lineElement: jsonx.JsonElement = new jsonx.JsonElement()
        lineElement.setElement("ts", jsonx.JsonElement.createString(ts))
        lineElement.setElement("provider", jsonx.JsonElement.createString(providerStr))
        lineElement.setElement("mode", jsonx.JsonElement.createString(modeStr))
        lineElement.setElement("caseId", jsonx.JsonElement.createString(benchCase.id))
        lineElement.setElement("round", jsonx.JsonElement.createInteger(caseMetrics.round.toInt()))
        lineElement.setElement("content", jsonx.JsonElement.createString(caseMetrics.resp))
        const line: string = JSON.stringifyJsonElement(lineElement)

        appendCase(this.ctx.outDir, row, line)

        console.log("[bench] case " + benchCase.id + " DONE e2e=" + e2e.toString() + "ms chars=" + caseMetrics.resp.length.toString() + " components=" + compCount.toString() + " malformed=" + malformed.toString() + " tools=" + caseMetrics.toolCallCount.toString() + " rounds=" + caseMetrics.llmCallCount.toString())
    }
}

// RFC4186-ish: quote a CSV field if it contains comma/quote/newline.
export function csvField(s: string): string {
    if (s.indexOf(",") >= 0 || s.indexOf("\"") >= 0 || s.indexOf("\n") >= 0) {
        return "\"" + s.replaceAll("\"", "\"\"") + "\""
    }
    return s
}

// Create the per-run subfolder and write the CSV header. Call once at run start.
function initRun(outDir: string): void {
    try { ensureDirSync(outDir, 0o755) } catch (e) { console.log("[bench] failed to create output dir: " + outDir) }
    try { writeFileSync(outDir + "/benchmark_results.csv", CSV_HEADER + "\n") } catch (e) { console.log("[bench] failed to write CSV header") }
    try { writeFileSync(outDir + "/dfx_llm_responses.jsonl", "") } catch (e) { console.log("[bench] failed to init JSONL file") }
}

// Append one case's CSV row + response JSONL line. arktsx.io has no append mode, so we
// read-existing + concat + rewrite (fine for ~tens of cases per run).
export function appendCase(outDir: string, csvRow: string, respLine: string): void {
    const csvPath: string = outDir + "/benchmark_results.csv"
    let csvExisting: string = ""
    try { csvExisting = readFileSync(csvPath) } catch (e) { console.log("[bench] failed to read CSV for append: " + csvPath) }
    if (!csvExisting.endsWith("\n")) {
        csvExisting = csvExisting + "\n"
    }
    try { writeFileSync(csvPath, csvExisting + csvRow + "\n") } catch (e) { console.log("[bench] failed to append CSV row") }

    const respPath: string = outDir + "/dfx_llm_responses.jsonl"
    let respExisting: string = ""
    try { respExisting = readFileSync(respPath) } catch (e) { console.log("[bench] failed to read JSONL for append: " + respPath) }
    if (respExisting.length > 0 && !respExisting.endsWith("\n")) {
        respExisting = respExisting + "\n"
    }
    try { writeFileSync(respPath, respExisting + respLine + "\n") } catch (e) { console.log("[bench] failed to append JSONL line") }
}

// Count non-overlapping occurrences of needle in haystack (a rough componentCount from the raw response).
function countOccurrences(haystack: string, needle: string): int {
    let count: int = 0
    let idx: int = 0
    while (true) {
        const found: int = haystack.indexOf(needle, idx)
        if (found < 0) {
            break
        }
        count = count + 1
        idx = found + needle.length
    }
    return count
}

// Count response lines that start with '{' but fail strict JSON.parse — envelopes the model emitted
// with malformed JSON. arkui3's A2UIParser is strict and drops them -> missing components on the card.
function countMalformedLines(resp: string): int {
    let bad: int = 0
    const lines: string[] = resp.split("\n")
    for (let i: int = 0; i < lines.length; i++) {
        const ln: string = lines[i].trim()
        if (ln.length == 0 || !ln.startsWith("{")) {
            continue
        }
        try {
            JSON.parseJsonElement(ln)
        } catch (e) {
            bad = bad + 1
        }
    }
    return bad
}

// ─── DSL metrics (compact_dsl mode) ─────────────────────────────────────────

const DSL_COMPONENTS: string[] = [
    "Column", "Row", "List", "Grid", "Stack",
    "Text", "Button", "Image", "Divider",
    "Select", "TextInput", "Toggle", "Checkbox", "Progress",
]

/** Check if a line is a DSL component declaration: varName = Component(parent, ...) or bare Component(...) */
function isDslComponent(line: string): boolean {
    const eq: int = line.indexOf("=")
    const openParen: int = line.indexOf("(")
    if (openParen < 0) { return false }
    // Assignment form: varName = Component(...)
    if (eq >= 0 && eq < openParen) {
        const afterEq: string = line.substring(eq + 1, openParen).trim()
        for (let i: int = 0; i < DSL_COMPONENTS.length; i++) {
            if (afterEq.startsWith(DSL_COMPONENTS[i])) { return true }
        }
    }
    // Bare form: Component(...) — no '=' before '('.
    if (eq < 0 || eq > openParen) {
        const before: string = line.substring(0, openParen).trim()
        for (let i: int = 0; i < DSL_COMPONENTS.length; i++) {
            if (before == DSL_COMPONENTS[i]) { return true }
        }
    }
    return false
}

/** Check if a line is a DSL event: onClick/onAppear. */
function isDslEvent(line: string): boolean {
    return line.indexOf("onClick(") >= 0 || line.indexOf("onAppear(") >= 0
}

/** Count DSL component + event lines in a compact_dsl response. */
function countDslComponents(resp: string): int {
    let count: int = 0
    const lines: string[] = resp.split("\n")
    for (let i: int = 0; i < lines.length; i++) {
        const ln: string = lines[i].trim()
        if (ln.length == 0 || ln.startsWith("//") || ln.startsWith("-----")) { continue }
        if (isDslComponent(ln) || isDslEvent(ln)) { count = count + 1 }
    }
    return count
}

/** Count non-empty/non-comment DSL lines that don't match any known pattern. */
function countDslErrors(resp: string): int {
    let bad: int = 0
    const lines: string[] = resp.split("\n")
    for (let i: int = 0; i < lines.length; i++) {
        const ln: string = lines[i].trim()
        if (ln.length == 0 || ln.startsWith("//") || ln.startsWith("-----")) { continue }
        // Known patterns: component declaration, event, @data block, marker, text.
        if (isDslComponent(ln)) { continue }
        if (isDslEvent(ln)) { continue }
        if (ln.startsWith("@data")) { continue }
        if (ln.startsWith("[A2UI]") || ln.startsWith("[TEXT]") || ln.startsWith("[TOOL_CALL]") || ln.startsWith("[ASK_USER]")) { continue }
        // Anything else is unparseable in the DSL grammar.
        bad = bad + 1
    }
    return bad
}

// ─── A2UI JSON tree integrity (danglingRefs / selfRefs) ─────────────────────

/**
 * Count children references pointing to non-existent component ids (dangling refs)
 * or to the component itself (self refs) in a genui/arkui3 JSON array response.
 * Returns [danglingCount, selfCount].
 */
function countTreeErrors(resp: string): [int, int] {
    // Extract the outermost JSON array.
    let jsonStr: string = resp
    const lb: int = jsonStr.indexOf("[")
    if (lb < 0) { return [0, 0] }
    let depth: int = 0
    let inStr: boolean = false
    let rb: int = -1
    for (let i: int = lb; i < jsonStr.length; i++) {
        const ch: string = jsonStr.substring(i, i + 1)
        if (inStr) { if (ch == "\\") { i = i + 1 } else if (ch == "\"") { inStr = false } }
        else { if (ch == "\"") { inStr = true } else if (ch == "[") { depth = depth + 1 } else if (ch == "]") { depth = depth - 1; if (depth == 0) { rb = i; break } } }
    }
    if (rb < 0) { return [0, 0] }
    jsonStr = jsonStr.substring(lb, rb + 1)

    // Parse and collect all ids.
    const allIds: string[] = []
    // Walk the JSON array string extracting "id":"value" pairs.
    let pos: int = 1  // after opening [
    while (pos < jsonStr.length) {
        const idIdx: int = jsonStr.indexOf("\"id\"", pos)
        if (idIdx < 0) { break }
        // Find the colon and the quoted value.
        let p: int = idIdx + "\"id\"".length
        while (p < jsonStr.length) { if (jsonStr.substring(p, p + 1) == ":") { break }; p = p + 1 }
        p = p + 1
        while (p < jsonStr.length && jsonStr.substring(p, p + 1) != "\"") { p = p + 1 }
        if (p >= jsonStr.length) { break }
        const valStart: int = p + 1
        const valEnd: int = jsonStr.indexOf("\"", valStart)
        if (valEnd < 0) { break }
        allIds.push(jsonStr.substring(valStart, valEnd))
        pos = valEnd + 1
    }

    // Collect all children references and check.
    let dangling: int = 0
    let selfRef: int = 0
    pos = 1
    while (pos < jsonStr.length) {
        const childIdx: int = jsonStr.indexOf("\"children\"", pos)
        if (childIdx < 0) { break }
        // Find the array [ ... ] after "children":
        let p: int = childIdx + "\"children\"".length
        while (p < jsonStr.length) { if (jsonStr.substring(p, p + 1) == "[") { break }; p = p + 1 }
        if (p >= jsonStr.length) { break }
        const arrEnd: int = findBracketClose(jsonStr, p)
        if (arrEnd < 0) { break }
        const arrStr: string = jsonStr.substring(p + 1, arrEnd)
        // Extract quoted ids from the array.
        let ap: int = 0
        while (ap < arrStr.length) {
            const q1: int = arrStr.indexOf("\"", ap)
            if (q1 < 0) { break }
            const q2: int = arrStr.indexOf("\"", q1 + 1)
            if (q2 < 0) { break }
            if (q2 > q1 + 1) {
                const childId: string = arrStr.substring(q1 + 1, q2)
                // Find what component this children array belongs to.
                // The parent is the most recent "id" before this children array.
                let parentId: string = ""
                for (let i: int = allIds.length - 1; i >= 0; i = i - 1) {
                    const pidIdx: int = jsonStr.indexOf("\"id\":\"" + allIds[i] + "\"", 0)
                    if (pidIdx >= 0 && pidIdx < childIdx) { parentId = allIds[i]; break }
                }
                if (childId == parentId) { selfRef = selfRef + 1 }
                let found: boolean = false
                for (let i: int = 0; i < allIds.length; i++) { if (allIds[i] == childId) { found = true; break } }
                if (!found) { dangling = dangling + 1 }
            }
            ap = q2 + 1
        }
        pos = arrEnd + 1
    }
    return [dangling, selfRef]
}

/** Find matching ] from pos (which must point at [). Returns index or -1. */
function findBracketClose(json: string, pos: int): int {
    let depth: int = 1
    let inStr: boolean = false
    for (let i: int = pos + 1; i < json.length; i++) {
        const ch: string = json.substring(i, i + 1)
        if (inStr) { if (ch == "\\") { i = i + 1 } else if (ch == "\"") { inStr = false } }
        else { if (ch == "\"") { inStr = true } else if (ch == "[") { depth = depth + 1 } else if (ch == "]") { depth = depth - 1; if (depth == 0) { return i } } }
    }
    return -1
}

// ─── Thinking detection ─────────────────────────────────────────────────────

/**
 * Detect if the response contains thinking/reasoning markers and count blocks.
 * Returns [detected, chunkCount].
 */
function detectThinking(resp: string): [boolean, int] {
    // OpenAI-style: "reasoning_content"
    if (resp.indexOf("reasoning_content") >= 0) { return [true, 1] }
    // Qwen-style: <think>...</think> blocks.
    let thinkCount: int = 0
    let pos: int = 0
    while (true) {
        const ti: int = resp.indexOf("<think>", pos)
        if (ti < 0) { break }
        thinkCount = thinkCount + 1
        pos = ti + "<think>".length
    }
    if (thinkCount > 0) { return [true, thinkCount] }
    return [false, 0]
}

// ─── A2UI/DSL char counting ─────────────────────────────────────────────────

/**
 * Count characters after [A2UI] marker up to the next marker or end of response.
 * Returns the character count of the A2UI/DSL portion.
 */
function countCharsAfterA2ui(resp: string): int {
    const marker: int = resp.indexOf("[A2UI]")
    if (marker < 0) { return 0 }
    let start: int = marker + "[A2UI]".length
    // Skip whitespace/newlines after marker.
    while (start < resp.length) {
        const ch: string = resp.substring(start, start + 1)
        if (ch != " " && ch != "\n" && ch != "\r" && ch != "\t") { break }
        start = start + 1
    }
    // Find the next known marker.
    const markers: string[] = ["[TEXT]", "[TOOL_CALL]", "[ASK_USER]"]
    let end: int = resp.length
    for (let i: int = 0; i < markers.length; i++) {
        const mi: int = resp.indexOf(markers[i], start)
        if (mi >= 0 && mi < end) { end = mi }
    }
    const count: int = end - start
    return count > 0 ? count : 0
}
