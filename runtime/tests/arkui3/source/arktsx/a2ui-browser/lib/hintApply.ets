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
 * Logical a2ui hint application: turns estimator `AestheticFix` records into
 * schema-valid edits of a case's wire messages, so the browser can Apply a
 * hint and re-render it. Fixes are expressed purely at the jsonx level —
 * set a field on a component by id — and are only offered when the case's
 * own catalog defines the field (extended catalog), never by inventing
 * properties the basic catalog would silently ignore.
 */

import { AestheticViolation } from "arktsx.aesthetics"

/** Minimal per-component facts needed to judge fix expressibility. */
export class ComponentInfoLite {
    component: string
    justify: string

    constructor(component: string, justify: string) {
        this.component = component
        this.justify = justify
    }
}

/** Per-case index: extended-catalog flag + component lookup by jsonx id. */
export class CaseComponentIndex {
    readonly extended: boolean
    readonly byId: Map<string, ComponentInfoLite>

    constructor(extended: boolean, byId: Map<string, ComponentInfoLite>) {
        this.extended = extended
        this.byId = byId
    }
}

const EXTENDED_CATALOG_MARKER: string = "ohos.a2ui.extended.catalog"

/** Stable identity of a hint across re-assessments (indices are not stable). */
export function hintKey(v: AestheticViolation): string {
    return v.rule + ":" + v.componentId
}

/**
 * Build the component index from a case's messages: which catalog the case
 * declared (createSurface) and the component type + justify of every
 * id-stamped component (updateComponents). Unparseable messages are skipped
 * — the index is advisory, the stream itself is untouched.
 */
export function buildCaseComponentIndex(messages: string[]): CaseComponentIndex {
    const byId = new Map<string, ComponentInfoLite>()
    let extended = false
    for (let i = 0; i < messages.length; i++) {
        const m = messages[i]
        if (!extended && m.indexOf(EXTENDED_CATALOG_MARKER) >= 0) extended = true
        let root: jsonx.JsonElement
        try {
            root = JSON.parseJsonElement(m)
        } catch (_e) {
            continue
        }
        if (root.jsonType !== jsonx.JsonType.JsonObject) continue
        const uc = root.tryGetElement("updateComponents")
        if (uc === undefined) continue
        const comps = uc.tryGetElement("components")
        if (comps === undefined || comps.jsonType !== jsonx.JsonType.JsonArray) continue
        for (const c of comps.asArray()) {
            const idEl = c.tryGetElement("id")
            const typeEl = c.tryGetElement("component")
            if (idEl === undefined || typeEl === undefined) continue
            if (idEl.jsonType !== jsonx.JsonType.JsonString ||
                typeEl.jsonType !== jsonx.JsonType.JsonString) continue
            let justify = ""
            const justifyEl = c.tryGetElement("justify")
            if (justifyEl !== undefined && justifyEl.jsonType === jsonx.JsonType.JsonString) {
                justify = justifyEl.asString()
            }
            byId.set(idEl.asString(), new ComponentInfoLite(typeEl.asString(), justify))
        }
    }
    return new CaseComponentIndex(extended, byId)
}

/**
 * Can this hint be applied as a VALID a2ui change for the indexed case?
 * The estimator states intent; here it meets the case's reality: the catalog
 * must define the field and the target component must be of the type the
 * field belongs to. itemMargin is additionally inert under space-distributed
 * justify, so those containers are excluded too.
 */
export function isHintExpressible(v: AestheticViolation, idx: CaseComponentIndex): boolean {
    const fix = v.fix
    if (fix === undefined || !idx.extended) return false
    const info = idx.byId.get(fix.targetId)
    if (info === undefined) return false
    if (fix.field === "itemMargin") {
        if (info.component !== "Row" && info.component !== "Column") return false
        const j = info.justify.toLowerCase()
        return j !== "spacearound" && j !== "spacebetween" && j !== "spaceevenly"
    }
    if (fix.field === "fontColor") return info.component === "Text"
    return false
}

/**
 * Apply fixes to one wire message. Only updateComponents payloads carrying a
 * targeted component id are touched; everything else passes through byte for
 * byte — edits are brace-matched string surgery on the original text, not a
 * parse-and-reserialize round trip, so the panel keeps the case's authored
 * formatting and shows a minimal diff. Returns the original string when
 * nothing changed.
 */
export function applyHintFixesToMessage(m: string, fixes: AestheticViolation[]): string {
    if (fixes.length === 0) return m
    if (m.indexOf("\"updateComponents\"") < 0) return m
    let out = m
    let changed = false
    for (let i = 0; i < fixes.length; i++) {
        const fix = fixes[i].fix
        if (fix === undefined) continue
        const next = applyFixToText(out, fix.targetId, fix.field, fix.value)
        if (next !== out) {
            out = next
            changed = true
        }
    }
    return changed ? out : m
}

// ---- brace-matched text surgery -------------------------------------------

const CH_LBRACE: int = 123
const CH_RBRACE: int = 125
const CH_QUOTE: int = 34
const CH_COLON: int = 58
const CH_BACKSLASH: int = 92
const CH_COMMA: int = 44

function isWs(code: int): boolean {
    return code === 32 || code === 9 || code === 10 || code === 13
}

function skipWs(s: string, i: int, end: int): int {
    while (i < end && isWs(s.charCodeAt(i))) i++
    return i
}

/** Index of the closing quote of the string opening at `i`, escape-aware. */
function scanStringEnd(s: string, i: int, end: int): int {
    i++ // past opening quote
    while (i < end) {
        const c = s.charCodeAt(i)
        if (c === CH_BACKSLASH) { i += 2; continue }
        if (c === CH_QUOTE) return i
        i++
    }
    return -1
}

/** Index of the `}` matching the `{` at `open`, or -1. */
function matchBrace(s: string, open: int): int {
    let depth = 0
    let i = open
    const end = s.length
    while (i < end) {
        const c = s.charCodeAt(i)
        if (c === CH_QUOTE) {
            i = scanStringEnd(s, i, end)
            if (i < 0) return -1
            i++
            continue
        }
        if (c === CH_LBRACE) depth++
        else if (c === CH_RBRACE) {
            depth--
            if (depth === 0) return i
        }
        i++
    }
    return -1
}

/**
 * Find the `{...}` span that has `"id":"<id>"` as its OWN key (keys belong to
 * the innermost open object). Returns [openIndex, closeIndex] or undefined.
 */
function findObjectWithId(s: string, id: string): int[] | undefined {
    const end = s.length
    const stack: int[] = []
    let i = 0
    while (i < end) {
        const c = s.charCodeAt(i)
        if (c === CH_QUOTE) {
            const strEnd = scanStringEnd(s, i, end)
            if (strEnd < 0) return undefined
            // a string is a key of the innermost object when a colon follows
            let j = skipWs(s, strEnd + 1, end)
            if (j < end && s.charCodeAt(j) === CH_COLON && stack.length > 0) {
                const content = s.substring(i + 1, strEnd)
                if (content === "id") {
                    j = skipWs(s, j + 1, end)
                    if (j < end && s.charCodeAt(j) === CH_QUOTE) {
                        const vEnd = scanStringEnd(s, j, end)
                        if (vEnd > 0 && s.substring(j + 1, vEnd) === id) {
                            const open = stack[stack.length - 1]
                            const close = matchBrace(s, open)
                            if (close > 0) return [open, close]
                        }
                    }
                }
            }
            i = strEnd + 1
            continue
        }
        if (c === CH_LBRACE) stack.push(i)
        else if (c === CH_RBRACE && stack.length > 0) stack.pop()
        i++
    }
    return undefined
}

/**
 * Within the object span [open, close], find top-level key `key` and replace
 * its scalar value with `valueLiteral`, or append `,"key":valueLiteral` when
 * absent. Returns the edited string, or the input when nothing applies.
 */
function setTopLevelField(s: string, open: int, close: int, key: string, valueLiteral: string): string {
    let i = open + 1
    const limit = close
    while (i < limit) {
        const c = s.charCodeAt(i)
        if (c === CH_QUOTE) {
            const strEnd = scanStringEnd(s, i, limit)
            if (strEnd < 0) break
            let j = skipWs(s, strEnd + 1, limit)
            if (j < limit && s.charCodeAt(j) === CH_COLON) {
                const content = s.substring(i + 1, strEnd)
                // value extent: string to its closing quote, scalar to , or }
                j = skipWs(s, j + 1, limit)
                let vEnd = j
                if (j < limit && s.charCodeAt(j) === CH_QUOTE) {
                    vEnd = scanStringEnd(s, j, limit)
                    if (vEnd < 0) break
                    vEnd++
                } else {
                    while (vEnd < limit && s.charCodeAt(vEnd) !== CH_COMMA && s.charCodeAt(vEnd) !== CH_RBRACE) vEnd++
                }
                if (content === key) {
                    return s.substring(0, j) + valueLiteral + s.substring(vEnd)
                }
                i = vEnd
                continue
            }
            i = strEnd + 1
            continue
        }
        i++
    }
    // key absent: append before the closing brace (object always holds "id", so a comma is due)
    return s.substring(0, close) + ", \"" + key + "\": " + valueLiteral + s.substring(close)
}

/** One fix: locate the component object by id and edit the field in place. */
function applyFixToText(msg: string, targetId: string, field: string, value: string): string {
    const span = findObjectWithId(msg, targetId)
    if (span === undefined) return msg
    const open = span[0]
    const close = span[1]
    if (field === "itemMargin") {
        const px = parseInt(value)
        if (Number.isNaN(px)) return msg
        return setTopLevelField(msg, open, close, "itemMargin", px.toFixed(0))
    }
    if (field === "fontColor") {
        const literal = "\"" + value + "\""
        // fontColor lives inside the component's styles object; find it
        let i = open + 1
        const limit = close
        while (i < limit) {
            const c = msg.charCodeAt(i)
            if (c === CH_QUOTE) {
                const strEnd = scanStringEnd(msg, i, limit)
                if (strEnd < 0) break
                let j = skipWs(msg, strEnd + 1, limit)
                if (j < limit && msg.charCodeAt(j) === CH_COLON && msg.substring(i + 1, strEnd) === "styles") {
                    j = skipWs(msg, j + 1, limit)
                    if (j < limit && msg.charCodeAt(j) === CH_LBRACE) {
                        const stylesClose = matchBrace(msg, j)
                        if (stylesClose > 0) {
                            return setTopLevelField(msg, j, stylesClose, "fontColor", literal)
                        }
                    }
                    return msg
                }
                i = strEnd + 1
                continue
            }
            i++
        }
        // no styles object: add one
        return msg.substring(0, close) + ", \"styles\": {\"fontColor\": " + literal + "}" + msg.substring(close)
    }
    return msg
}

/** Transform a whole message list (helper for building the panel view too). */
export function transformCaseMessages(messages: string[], fixes: AestheticViolation[]): string[] {
    const out: string[] = []
    for (let i = 0; i < messages.length; i++) {
        out.push(applyHintFixesToMessage(messages[i], fixes))
    }
    return out
}
