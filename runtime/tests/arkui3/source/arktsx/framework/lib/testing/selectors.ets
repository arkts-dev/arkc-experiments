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
 * Pure selector engine over the versioned component-hierarchy dump
 * (see ComponentHierarchyDumper / DUMP_SCHEMA_VERSION).
 *
 * Lives in the framework because GraspAdaptor needs it (the framework cannot
 * import @arktsx/qa — dependency cycle). Fluent selector builders and the
 * session/locator layer live in @arktsx/qa; this module is the single
 * matching implementation both sides share.
 *
 * flattenDump is the single normalization point for dump quirks:
 *  - disabled nodes carry a " (disabled)" suffix on `type` (stripped here,
 *    surfaced as `enabled: false`)
 *  - `text` falls back to `hint`
 *  - node ids ("n_<id>") are unstable across runs — never used; identity is
 *    the `path` (child indexes from the dump root)
 */

import { DUMP_SCHEMA_VERSION } from "../grasp/component-hierarchy"

export interface SelectorRect {
    x: int
    y: int
    width: int
    height: int
}

/** Selector case kinds — sealed set, mirrored to wire strings. */
export enum SelectorKind {
    TestId,
    Role,
    Text,
    Bounds,
    And,
    Or,
    Not,
}

/** How a bounds selector compares the node rect against the filter rect. */
export enum BoundsMode {
    Contains,
    Center,
    Intersects,
}

export interface SelectorFilter {
    kind: SelectorKind
    /** testId / role / text value to match. */
    // @SuppressWarnings("optional-interface-property")
    value?: string
    /** text selectors only: exact match instead of substring. */
    // @SuppressWarnings("optional-interface-property")
    exact?: boolean
    /** bounds selectors only. */
    // @SuppressWarnings("optional-interface-property")
    rect?: SelectorRect
    /** bounds selectors only; default Contains. */
    // @SuppressWarnings("optional-interface-property")
    boundsMode?: BoundsMode
    /** and / or / not children. */
    // @SuppressWarnings("optional-interface-property")
    children?: SelectorFilter[]
}

/** Normalized, flattened dump node — everything selectors can match on. */
export interface NodeSummary {
    testId: string
    /** Normalized type/role (disabled suffix stripped). */
    type: string
    text: string
    visible: boolean
    clickable: boolean
    focusable: boolean
    enabled: boolean
    bounds: SelectorRect
    /** Child indexes from the dump root — stable identity within one dump. */
    path: int[]
}

const DISABLED_SUFFIX: string = " (disabled)"

export function selectorKindToString(kind: SelectorKind): string {
    switch (kind) {
        case SelectorKind.TestId:
            return "testId"
        case SelectorKind.Role:
            return "role"
        case SelectorKind.Text:
            return "text"
        case SelectorKind.Bounds:
            return "bounds"
        case SelectorKind.And:
            return "and"
        case SelectorKind.Or:
            return "or"
        case SelectorKind.Not:
            return "not"
        default:
            return "unknown"
    }
}

export function parseSelectorKind(value: string): SelectorKind {
    if (value === "testId") {
        return SelectorKind.TestId
    }
    if (value === "role") {
        return SelectorKind.Role
    }
    if (value === "text") {
        return SelectorKind.Text
    }
    if (value === "bounds") {
        return SelectorKind.Bounds
    }
    if (value === "and") {
        return SelectorKind.And
    }
    if (value === "or") {
        return SelectorKind.Or
    }
    if (value === "not") {
        return SelectorKind.Not
    }
    throw new Error(`unknown selector kind '${value}'`)
}

export function boundsModeToString(mode: BoundsMode): string {
    switch (mode) {
        case BoundsMode.Contains:
            return "contains"
        case BoundsMode.Center:
            return "center"
        case BoundsMode.Intersects:
            return "intersects"
        default:
            return "unknown"
    }
}

export function parseBoundsMode(value: string): BoundsMode {
    if (value === "contains") {
        return BoundsMode.Contains
    }
    if (value === "center") {
        return BoundsMode.Center
    }
    if (value === "intersects") {
        return BoundsMode.Intersects
    }
    throw new Error(`unknown bounds mode '${value}'`)
}

/** Schema version of an already-parsed dump root; 0 when absent. */
function rootVersion(root: jsonx.JsonElement): int {
    const version = root.tryGetElement("schemaVersion")
    if (version !== undefined) {
        return Double.toInt(version.asDouble())
    }
    return 0
}

/** Schema version of a dump JSON string; 0 when absent or unparseable. */
export function dumpRootVersion(dumpJson: string): int {
    try {
        return rootVersion(JSON.parseJsonElement(dumpJson))
    } catch (_) {
        return 0
    }
}

/** Flatten result with the schema version it was validated against — for
 *  consumers that need both, so they don't re-parse the document just to
 *  read the version (the inspector's per-refresh display, e.g.). */
export interface DumpFlattenResult {
    version: int
    nodes: NodeSummary[]
}

/**
 * Flatten a dump into normalized NodeSummary list (document order).
 * Refuses dumps whose schema version differs from DUMP_SCHEMA_VERSION.
 */
export function flattenDump(dumpJson: string): NodeSummary[] {
    return flattenDumpVersioned(dumpJson).nodes
}

export function flattenDumpVersioned(dumpJson: string): DumpFlattenResult {
    // Parse the document exactly once — the version check and the flatten
    // walk share the same root. (A separate dumpRootVersion() probe here
    // doubled the full-document parse on every ingest, and this is the
    // hottest QA path: one call per wait frame and per query.)
    const root = JSON.parseJsonElement(dumpJson)
    const version = rootVersion(root)
    if (version !== DUMP_SCHEMA_VERSION) {
        throw new Error(
            `dump schema version ${version} is not supported (expected ${DUMP_SCHEMA_VERSION}); ` +
            "re-capture the dump with the current framework build"
        )
    }
    const out: NodeSummary[] = []
    const emptyPath: int[] = []
    flattenInto(root, emptyPath, out)
    return { version: version, nodes: out }
}

function flattenInto(el: jsonx.JsonElement, path: int[], out: NodeSummary[]): void {
    flattenIntoAtDepth(el, path, out, 0)
}

function flattenIntoAtDepth(el: jsonx.JsonElement, path: int[], out: NodeSummary[], depth: int): void {
    if (depth > MAX_DUMP_DEPTH) {
        throw new Error(`dump: tree deeper than ${MAX_DUMP_DEPTH} levels`)
    }
    const summary = summarize(el, path)
    if (summary !== undefined) {
        out.push(summary)
    }
    const children = el.tryGetElement("children")
    if (children !== undefined && children.jsonType === jsonx.JsonType.JsonArray) {
        const arr = children.asArray()
        for (let i: int = 0; i < arr.length; i++) {
            flattenIntoAtDepth(arr[i], childPath(path, i), out, depth + 1)
        }
    }
}

function childPath(path: int[], index: int): int[] {
    const out: int[] = []
    for (let i: int = 0; i < path.length; i++) {
        out.push(path[i])
    }
    out.push(index)
    return out
}

function summarize(el: jsonx.JsonElement, path: int[]): NodeSummary | undefined {
    const typeEl = el.tryGetElement("type")
    if (typeEl === undefined || typeEl.jsonType !== jsonx.JsonType.JsonString) {
        return undefined
    }
    const rawType = typeEl.asString()
    const text = readString(el, "text")
    const summary: NodeSummary = {
        testId: readString(el, "testId"),
        type: stripDisabledSuffix(rawType),
        text: text.length > 0 ? text : readString(el, "hint"),
        visible: readBool(el, "visible"),
        clickable: readBool(el, "clickable"),
        focusable: readBool(el, "focusable"),
        enabled: !rawType.endsWith(DISABLED_SUFFIX),
        bounds: readRect(el.tryGetElement("bounds")),
        path: path,
    }
    return summary
}

function stripDisabledSuffix(type: string): string {
    if (type.endsWith(DISABLED_SUFFIX)) {
        return type.substring(0, type.length - DISABLED_SUFFIX.length)
    }
    return type
}

function readString(el: jsonx.JsonElement, key: string): string {
    const v = el.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonString) {
        return ""
    }
    return v.asString()
}

function readBool(el: jsonx.JsonElement, key: string): boolean {
    const v = el.tryGetElement(key)
    return v !== undefined && v.jsonType === jsonx.JsonType.JsonTrue
}

function readRect(el: jsonx.JsonElement | undefined): SelectorRect {
    const rect: SelectorRect = { x: 0, y: 0, width: 0, height: 0 }
    if (el === undefined) {
        return rect
    }
    rect.x = readInt(el, "x")
    rect.y = readInt(el, "y")
    rect.width = readInt(el, "width")
    rect.height = readInt(el, "height")
    return rect
}

function readInt(el: jsonx.JsonElement, key: string): int {
    const v = el.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonNumber) {
        return 0
    }
    return Double.toInt(v.asDouble())
}

export function matchNode(filter: SelectorFilter, node: NodeSummary): boolean {
    switch (filter.kind) {
        case SelectorKind.TestId:
            return filter.value !== undefined && node.testId === filter.value
        case SelectorKind.Role:
            return filter.value !== undefined && node.type === filter.value
        case SelectorKind.Text:
            if (filter.value === undefined) {
                return false
            }
            return filter.exact === true
                ? node.text === filter.value!
                : node.text.indexOf(filter.value!) >= 0
        case SelectorKind.Bounds:
            if (filter.rect === undefined) {
                return false
            }
            return rectMatches(
                filter.rect!,
                filter.boundsMode !== undefined ? filter.boundsMode! : BoundsMode.Contains,
                node.bounds
            )
        case SelectorKind.And:
            if (filter.children === undefined) {
                return false
            }
            for (let i: int = 0; i < filter.children!.length; i++) {
                if (!matchNode(filter.children![i], node)) {
                    return false
                }
            }
            return true
        case SelectorKind.Or:
            if (filter.children === undefined) {
                return false
            }
            for (let i: int = 0; i < filter.children!.length; i++) {
                if (matchNode(filter.children![i], node)) {
                    return true
                }
            }
            return false
        case SelectorKind.Not:
            if (filter.children === undefined || filter.children!.length !== 1) {
                return false
            }
            return !matchNode(filter.children![0], node)
        default:
            return false
    }
}

function rectMatches(rect: SelectorRect, mode: BoundsMode, node: SelectorRect): boolean {
    if (mode === BoundsMode.Center) {
        const cx: int = node.x + node.width / 2
        const cy: int = node.y + node.height / 2
        return cx >= rect.x && cx <= rect.x + rect.width && cy >= rect.y && cy <= rect.y + rect.height
    }
    if (mode === BoundsMode.Intersects) {
        return node.x < rect.x + rect.width
            && rect.x < node.x + node.width
            && node.y < rect.y + rect.height
            && rect.y < node.y + node.height
    }
    // Contains (default)
    return node.x >= rect.x
        && node.y >= rect.y
        && node.x + node.width <= rect.x + rect.width
        && node.y + node.height <= rect.y + rect.height
}

export function queryDump(dumpJson: string, filter: SelectorFilter): NodeSummary[] {
    const nodes = flattenDump(dumpJson)
    const out: NodeSummary[] = []
    for (let i: int = 0; i < nodes.length; i++) {
        if (matchNode(filter, nodes[i])) {
            out.push(nodes[i])
        }
    }
    return out
}

// ---------------------------------------------------------------------------
// Wire format (JSON) — parse and serialize. Shared by grasp `query`, the qa
// spec format, and the grasp channel; there is exactly one wire shape.
// ---------------------------------------------------------------------------

interface SelectorWireObject {
    kind: string
    // @SuppressWarnings("optional-interface-property")
    value?: string
    // @SuppressWarnings("optional-interface-property")
    exact?: boolean
    // @SuppressWarnings("optional-interface-property")
    rect?: SelectorRect
    // @SuppressWarnings("optional-interface-property")
    boundsMode?: string
    // @SuppressWarnings("optional-interface-property")
    children?: SelectorWireObject[]
}

/** Selector nesting cap: selectors can arrive from specs over the network
 *  (qa_run / grasp query), and unbounded recursion here is a stack-overflow
 *  crash the caller cannot catch — validate the limit with a throw instead. */
const MAX_SELECTOR_DEPTH: int = 32
/** Dump trees come from the inspected app; real trees are shallow, so this
 *  only rejects hostile/degenerate dumps. */
const MAX_DUMP_DEPTH: int = 512

/** Parse one selector object; throws Error with a human message on malformed input. */
export function parseSelector(el: jsonx.JsonElement): SelectorFilter {
    return parseSelectorAtDepth(el, 0)
}

function parseSelectorAtDepth(el: jsonx.JsonElement, depth: int): SelectorFilter {
    if (depth > MAX_SELECTOR_DEPTH) {
        throw new Error(`selector: nesting deeper than ${MAX_SELECTOR_DEPTH} levels`)
    }
    const kindEl = el.tryGetElement("kind")
    if (kindEl === undefined || kindEl.jsonType !== jsonx.JsonType.JsonString) {
        throw new Error("selector: 'kind' string is required")
    }
    const filter: SelectorFilter = { kind: parseSelectorKind(kindEl.asString()) }

    const value = readString(el, "value")
    if (value.length > 0) {
        filter.value = value
    }
    const exactEl = el.tryGetElement("exact")
    if (exactEl !== undefined) {
        if (exactEl.jsonType === jsonx.JsonType.JsonTrue || exactEl.jsonType === jsonx.JsonType.JsonFalse) {
            filter.exact = exactEl.asBoolean()
        }
    }
    const rectEl = el.tryGetElement("rect")
    if (rectEl !== undefined) {
        filter.rect = readRect(rectEl)
    }
    const modeStr = readString(el, "boundsMode")
    if (modeStr.length > 0) {
        filter.boundsMode = parseBoundsMode(modeStr)
    }
    const childrenEl = el.tryGetElement("children")
    if (childrenEl !== undefined && childrenEl.jsonType === jsonx.JsonType.JsonArray) {
        const arr = childrenEl.asArray()
        const children: SelectorFilter[] = []
        for (let i: int = 0; i < arr.length; i++) {
            children.push(parseSelectorAtDepth(arr[i], depth + 1))
        }
        filter.children = children
    }
    validateSelector(filter)
    return filter
}

export function selectorFromJson(text: string): SelectorFilter {
    return parseSelector(JSON.parseJsonElement(text))
}

function validateSelector(filter: SelectorFilter): void {
    const kindName = selectorKindToString(filter.kind)
    if (filter.kind === SelectorKind.TestId || filter.kind === SelectorKind.Role || filter.kind === SelectorKind.Text) {
        if (filter.value === undefined || filter.value!.length === 0) {
            throw new Error(`selector '${kindName}' requires a non-empty 'value'`)
        }
    }
    if (filter.kind === SelectorKind.Bounds && filter.rect === undefined) {
        throw new Error("selector 'bounds' requires 'rect' {x, y, width, height}")
    }
    if (filter.kind === SelectorKind.And || filter.kind === SelectorKind.Or) {
        if (filter.children === undefined || filter.children!.length === 0) {
            throw new Error(`selector '${kindName}' requires at least one child selector`)
        }
    }
    if (filter.kind === SelectorKind.Not && (filter.children === undefined || filter.children!.length !== 1)) {
        throw new Error("selector 'not' requires exactly one child selector")
    }
}

function selectorToWire(filter: SelectorFilter): SelectorWireObject {
    const wire: SelectorWireObject = { kind: selectorKindToString(filter.kind) }
    if (filter.value !== undefined) {
        wire.value = filter.value!
    }
    if (filter.exact !== undefined) {
        wire.exact = filter.exact!
    }
    if (filter.rect !== undefined) {
        wire.rect = filter.rect!
    }
    if (filter.boundsMode !== undefined) {
        wire.boundsMode = boundsModeToString(filter.boundsMode!)
    }
    if (filter.children !== undefined) {
        const children: SelectorWireObject[] = []
        for (let i: int = 0; i < filter.children!.length; i++) {
            children.push(selectorToWire(filter.children![i]))
        }
        wire.children = children
    }
    return wire
}

/** Serialize a selector to the shared wire JSON (compact). */
export function selectorToJson(filter: SelectorFilter): string {
    return JSON.stringify(selectorToWire(filter))
}

// ---------------------------------------------------------------------------
// Query result JSON — the grasp `query` response and qa's machine-readable
// match report share this shape.
// ---------------------------------------------------------------------------

interface QueryNodeObject {
    // @SuppressWarnings("optional-interface-property")
    testId?: string
    type: string
    text: string
    visible: boolean
    clickable: boolean
    focusable: boolean
    enabled: boolean
    bounds: SelectorRect
    path: int[]
}

interface QueryResultObject {
    schemaVersion: int
    selector: SelectorWireObject
    count: int
    nodes: QueryNodeObject[]
    /** Echoed when the caller narrowed the matches (runQueryDump only). */
    // @SuppressWarnings("optional-interface-property")
    state?: string
}

function queryResultJsonFromMatches(filter: SelectorFilter, matches: NodeSummary[], state: string): string {
    const result: QueryResultObject = {
        schemaVersion: DUMP_SCHEMA_VERSION,
        selector: selectorToWire(filter),
        count: matches.length,
        nodes: [],
    }
    for (let i: int = 0; i < matches.length; i++) {
        const node = matches[i]
        const obj: QueryNodeObject = {
            type: node.type,
            text: node.text,
            visible: node.visible,
            clickable: node.clickable,
            focusable: node.focusable,
            enabled: node.enabled,
            bounds: node.bounds,
            path: node.path,
        }
        if (node.testId.length > 0) {
            obj.testId = node.testId
        }
        result.nodes.push(obj)
    }
    if (state.length > 0) {
        result.state = state
    }
    return JSON.stringify(result, undefined, 2)
}

export function queryResultJson(dumpJson: string, filter: SelectorFilter): string {
    return queryResultJsonFromMatches(filter, queryDump(dumpJson, filter), "")
}

/**
 * Pure core of the grasp `query` command: `{selector, state?}` params applied
 * to a semantics dump. `state` narrows the matches — "attached" (default)
 * keeps everything the selector matched, "visible" keeps only visible nodes
 * (meaningful against includeInvisible dumps). Throws Error with a plain
 * message on malformed params/selector; the grasp layer turns that into its
 * error envelope.
 */
export function runQueryDump(dumpJson: string, params: jsonx.JsonElement): string {
    if (params.jsonType !== jsonx.JsonType.JsonObject) {
        throw new Error("query params must be an object: {selector, state?, includeInvisible?}")
    }
    const selectorEl = params.tryGetElement("selector")
    if (selectorEl === undefined || selectorEl.jsonType !== jsonx.JsonType.JsonObject) {
        throw new Error("query needs a 'selector' object, e.g. {\"kind\":\"testId\",\"value\":\"submit\"}")
    }
    const filter = parseSelector(selectorEl)
    let state: string = "attached"
    const stateEl = params.tryGetElement("state")
    if (stateEl !== undefined) {
        state = stateEl.asString()
    }
    if (state !== "attached" && state !== "visible") {
        throw new Error(`unsupported query state '${state}' (use attached or visible)`)
    }
    let matches = queryDump(dumpJson, filter)
    if (state === "visible") {
        const kept: NodeSummary[] = []
        for (let i: int = 0; i < matches.length; i++) {
            if (matches[i].visible) {
                kept.push(matches[i])
            }
        }
        matches = kept
    }
    return queryResultJsonFromMatches(filter, matches, state)
}
