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

import { readFileSync } from "arktsx.io"

/**
 * Loads one A2UI case file and turns it into the per-message strings the streaming
 * pipeline consumes.
 *
 * The corpus has two shapes:
 *   1. plain JSON array of A2UI commands (e.g. app_demo.json);
 *   2. templated case file with a `===CASE_DESCRIPTION_START/END===` metadata block
 *      and a `===CASE_JSON_START/END===` block holding the command array.
 *
 * The A2UI wire stream is concatenated JSON *objects*; a top-level JSON array is
 * emitted by `JsonAccumulatingReader` as a single value and silently ignored by the
 * command reader. So we flatten the array into one message string per top-level
 * object via brace tracking (no JSON.stringify needed — preserves exact bytes).
 */

const MARK_JSON_START = "===CASE_JSON_START==="
const MARK_JSON_END = "===CASE_JSON_END==="
const MARK_DESC_START = "===CASE_DESCRIPTION_START==="
const MARK_DESC_END = "===CASE_DESCRIPTION_END==="

export interface CaseLoadResult {
    ok: boolean
    messages: string[]
    /** Count of messages before the first `deleteSurface` (the UI-building prefix).
     *  Renderers capture/preview this prefix; the full `messages` array is still
     *  replayed faithfully by the sweep so nothing is dropped. */
    peakCount: int
    surfaceIds: string[]
    description: string
    bytes: int
    error: string
}

function fail(msg: string): CaseLoadResult {
    return { ok: false, messages: [], peakCount: 0, surfaceIds: [], description: "", bytes: 0, error: msg }
}

export function loadCase(path: string): CaseLoadResult {
    let raw: string
    try {
        raw = readFileSync(path)
    } catch (e) {
        return fail("read: " + e)
    }
    // Strip a leading UTF-8 BOM (U+FEFF) — several corpus files start with one and
    // JSON.parseJsonElement rejects it.
    if (raw.length > 0 && raw.charCodeAt(0) === 65279) raw = raw.substring(1)
    const bytes: int = raw.length

    // Description (best-effort, for the GUI).
    let description = ""
    const dStart = raw.indexOf(MARK_DESC_START)
    const dEnd = raw.indexOf(MARK_DESC_END)
    if (dStart >= 0 && dEnd > dStart) {
        description = raw.substring(dStart + MARK_DESC_START.length, dEnd)
    }

    // JSON payload: slice between markers, else the whole file.
    let payload: string
    const jStart = raw.indexOf(MARK_JSON_START)
    const jEnd = raw.indexOf(MARK_JSON_END)
    if (jStart >= 0 && jEnd > jStart) {
        payload = raw.substring(jStart + MARK_JSON_START.length, jEnd)
    } else {
        payload = raw
    }
    if (payload.length === 0) return fail("empty payload")

    // Validate JSON + collect surfaceIds from createSurface commands.
    // Handle single JSON objects, JSON arrays, JSONL, NDJSON (.dat), and phase format.
    const surfaceIds: string[] = []
    let parseOk = false
    let phaseMessages: string[] | undefined = undefined
    let jsonlMessages: string[] | undefined = undefined
    try {
        const root = JSON.parseJsonElement(payload)
        parseOk = true

        // Phase format: {"phases": [{"name": "...", "dsl": [...]}, ...]}
        // Build messages directly from DSL elements — no need for splitTopLevelObjects.
        if (root.jsonType === jsonx.JsonType.JsonObject) {
            const phasesElem = root.tryGetElement("phases")
            if (phasesElem !== undefined && phasesElem.jsonType === jsonx.JsonType.JsonArray) {
                const msgs: string[] = []
                for (const phase of phasesElem.asArray()) {
                    if (phase.jsonType !== jsonx.JsonType.JsonObject) continue
                    const dslElem = phase.tryGetElement("dsl")
                    if (dslElem === undefined || dslElem.jsonType !== jsonx.JsonType.JsonArray) continue
                    for (const msg of dslElem.asArray()) {
                        msgs.push(JSON.stringifyJsonElement(msg))
                        const sid = extractSurfaceId(msg)
                        if (sid.length > 0) surfaceIds.push(sid)
                    }
                }
                if (msgs.length > 0) phaseMessages = msgs
            }
        }

        // If not phase format, extract surfaceIds from root.
        if (phaseMessages === undefined) {
            if (root.jsonType === jsonx.JsonType.JsonArray) {
                for (const el of root.asArray()) {
                    const sid = extractSurfaceId(el)
                    if (sid.length > 0) surfaceIds.push(sid)
                }
            } else {
                const sid = extractSurfaceId(root)
                if (sid.length > 0) surfaceIds.push(sid)
            }
        }
    } catch (_e) {
        // JSON parse failed — try JSONL / NDJSON format (one object per line).
        // Also supports .dat files which use NDJSON as their native format.
        const lines: string[] = payload.split("\n")
        const msgs: string[] = []
        for (const line of lines) {
            const trimmed: string = line.trim()
            if (trimmed.length === 0) continue
            try {
                const el = JSON.parseJsonElement(trimmed)
                parseOk = true
                const sid = extractSurfaceId(el)
                if (sid.length > 0) surfaceIds.push(sid)
                msgs.push(trimmed)
            } catch (_) {}
        }
        if (msgs.length > 0) jsonlMessages = msgs
    }
    if (!parseOk) return fail("parse: not valid JSON or JSONL")

    // Build messages: from phase extraction, JSONL/NDJSON fallback, or via splitTopLevelObjects.
    let messages: string[]
    if (phaseMessages !== undefined) {
        messages = phaseMessages
    } else if (jsonlMessages !== undefined) {
        messages = jsonlMessages
    } else {
        messages = splitTopLevelObjects(payload)
        if (messages.length === 0) return fail("no top-level objects")
    }
    // The UI is built by the prefix before the first `deleteSurface` (test cleanup).
    // Renderers capture/preview that prefix; the sweep still replays the whole stream.
    let peakCount = messages.length
    for (let i = 0; i < messages.length; i++) {
        if (messages[i].indexOf("\"deleteSurface\":") >= 0) {
            peakCount = i
            break
        }
    }
    return { ok: true, messages, peakCount, surfaceIds, description, bytes, error: "" }
}

function extractSurfaceId(el: jsonx.JsonElement): string {
    if (el.jsonType !== jsonx.JsonType.JsonObject) return ""
    const cs = el.tryGetElement("createSurface")
    if (cs === undefined || cs.jsonType !== jsonx.JsonType.JsonObject) return ""
    const sid = cs.tryGetElement("surfaceId")
    if (sid === undefined || sid.jsonType !== jsonx.JsonType.JsonString) return ""
    return sid.asString()
}

const CHAR_LBRACE = 123
const CHAR_RBRACE = 125
const CHAR_LBRACKET = 91
const CHAR_COMMA = 44
const CHAR_QUOTE = 34
const CHAR_BS = 92
const CHAR_SPACE = 32
const CHAR_TAB = 9
const CHAR_NL = 10
const CHAR_CR = 13

function isWs(c: int): boolean {
    return c === CHAR_SPACE || c === CHAR_TAB || c === CHAR_NL || c === CHAR_CR
}

/**
 * Split a JSON payload into its top-level object strings.
 *  - a single leading `{...}` → [whole string];
 *  - a leading `[...]` → one entry per element object (commas/whitespace skipped);
 *  - anything else → [whole string] (let the pipeline report it).
 * Brace/string-aware so braces inside string literals do not confuse depth tracking.
 */
function splitTopLevelObjects(s: string): string[] {
    const out: string[] = []
    const n: int = s.length
    let i = 0
    while (i < n && isWs(s.charCodeAt(i))) i++
    if (i >= n) return out
    const first = s.charCodeAt(i)
    if (first === CHAR_LBRACE) {
        out.push(s.substring(i))
        return out
    }
    if (first !== CHAR_LBRACKET) {
        out.push(s.substring(i))
        return out
    }
    i++ // consume '['
    while (i < n) {
        while (i < n && (isWs(s.charCodeAt(i)) || s.charCodeAt(i) === CHAR_COMMA)) i++
        if (i >= n) break
        if (s.charCodeAt(i) !== CHAR_LBRACE) {
            i++
            continue
        }
        const start = i
        let depth = 0
        let inStr = false
        let esc = false
        while (i < n) {
            const c = s.charCodeAt(i)
            if (inStr) {
                if (esc) {
                    esc = false
                } else if (c === CHAR_BS) {
                    esc = true
                } else if (c === CHAR_QUOTE) {
                    inStr = false
                }
            } else {
                if (c === CHAR_QUOTE) {
                    inStr = true
                } else if (c === CHAR_LBRACE) {
                    depth++
                } else if (c === CHAR_RBRACE) {
                    depth--
                }
            }
            i++
            if (depth === 0 && !inStr) break
        }
        out.push(s.substring(start, i))
    }
    return out
}
