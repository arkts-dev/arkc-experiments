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

// Reactive model for the qa inspector: dump tree, selection, connection
// status, and the geometry the screenshot pane needs for coordinate mapping.

import { mutableState, MutableState } from 'arkui.incremental.runtime'
import { Dispatcher } from "arktsx.io"
import { ImagePainter, NodeSummary, SelectorRect, flattenDumpVersioned } from "arktsx.ui"
import { readString, tryParseJson } from "../lib/jsonx-utils"

export enum InspectorConnection {
    Offline,
    Connecting,
    Live,
    Failed
}

/** How many FPS samples the perf graph keeps (~2 min at 1s polling). */
const MAX_FPS_SAMPLES: int = 120

/** One decoded frame from the grasp `screenshot` tool. The width/height are
    the image's own pixels (device resolution): dump bounds are LOGICAL
    pixels, and the two diverge whenever the target renders at a scale factor
    (DPR). The pane derives its geometry and its click/bounds mapping from
    these dimensions, not from the dump. */
export class ScreenshotFrame {
    readonly painter: ImagePainter
    readonly width: int
    readonly height: int

    constructor(painter: ImagePainter, width: int, height: int) {
        this.painter = painter
        this.width = width
        this.height = height
    }
}

/** One node of the rebuilt dump tree (flattenDump returns a flat list; the
    `path` child-index arrays carry the hierarchy). */
export class InspectorNode {
    readonly summary: NodeSummary
    readonly depth: int
    readonly children: InspectorNode[] = []

    constructor(summary: NodeSummary, depth: int) {
        this.summary = summary
        this.depth = depth
    }
}

/** Stable identity of a node inside one dump — same formula as qa's nodeRef. */
export function inspectorNodeKey(node: InspectorNode): string {
    const b = node.summary.bounds
    return `${node.summary.testId}|${node.summary.type}|${node.summary.text}|` +
        `${b.x},${b.y},${b.width},${b.height}`
}

function isStrictPrefix(candidate: int[], path: int[]): boolean {
    if (candidate.length >= path.length) {
        return false
    }
    for (let i: int = 0; i < candidate.length; i++) {
        if (candidate[i] !== path[i]) {
            return false
        }
    }
    return true
}

/** Rebuild the parent/child structure from document order + path prefixes. */
function buildTree(nodes: NodeSummary[]): InspectorNode | undefined {
    if (nodes.length === 0) {
        return undefined
    }
    const root = new InspectorNode(nodes[0], 0)
    const stack: InspectorNode[] = [root]
    for (let i: int = 1; i < nodes.length; i++) {
        const summary = nodes[i]
        while (stack.length > 1 && !isStrictPrefix(stack[stack.length - 1].summary.path, summary.path)) {
            stack.pop()
        }
        const parent = stack[stack.length - 1]
        const node = new InspectorNode(summary, parent.depth + 1)
        parent.children.push(node)
        stack.push(node)
    }
    return root
}

function countNodes(node: InspectorNode): int {
    let count: int = 1
    for (let i: int = 0; i < node.children.length; i++) {
        count += countNodes(node.children[i])
    }
    return count
}

export class InspectorModel {
    private readonly paneDispatcher: Dispatcher

    constructor(paneDispatcher: Dispatcher) {
        this.paneDispatcher = paneDispatcher
    }

    readonly connection: MutableState<InspectorConnection> = mutableState<InspectorConnection>(InspectorConnection.Offline)
    readonly statusText: MutableState<string> = mutableState<string>("offline")
    /** Target device name as confirmed by the grasp viewer `info` message. */
    readonly targetDevice: MutableState<string> = mutableState<string>("")
    /** Device names registered on the connected grasp server (chips). */
    readonly devices: MutableState<string[]> = mutableState<string[]>([])
    readonly root: MutableState<InspectorNode | undefined> = mutableState<InspectorNode | undefined>(undefined)
    readonly selected: MutableState<InspectorNode | undefined> = mutableState<InspectorNode | undefined>(undefined)
    readonly schemaVersion: MutableState<int> = mutableState<int>(0)
    readonly nodeCount: MutableState<int> = mutableState<int>(0)
    /** Target screen extents from the dump root bounds — the coordinate space
        the screenshot pane maps clicks into. */
    readonly targetScreenWidth: MutableState<int> = mutableState<int>(0)
    readonly targetScreenHeight: MutableState<int> = mutableState<int>(0)
    /** Measured screenshot pane size (set from onResize). */
    readonly paneWidth: MutableState<int> = mutableState<int>(0)
    readonly paneHeight: MutableState<int> = mutableState<int>(0)
    /** Tree pane width in px — written by the drag divider between the tree
        and the right panes (a2ui-browser's DraggableDivider pattern). */
    readonly treeWidth: MutableState<int> = mutableState<int>(320)
    /** Decoded frame of the target (grasp `screenshot` tool, JPEG base64),
        rendered by the screenshot pane; replaced wholesale on every refresh.
        The frame's own pixel size rides along — it is the target's DEVICE
        resolution, which the dump's logical bounds can't stand in for on
        scale-factor targets. */
    readonly screenshotFrame: MutableState<ScreenshotFrame | undefined> =
        mutableState<ScreenshotFrame | undefined>(undefined)
    readonly lastClickStatus: MutableState<string> = mutableState<string>("")
    /** Aesthetics report from assess_aesthetics — axis score lines for the tab. */
    readonly aestheticsAxes: MutableState<string[]> = mutableState<string[]>([])
    /** Violation directives (claim + rule + directive), most severe first. */
    readonly aestheticsViolations: MutableState<string[]> = mutableState<string[]>([])
    /** One-line header summary (composite, profile, layer statuses). */
    readonly aestheticsSummary: MutableState<string> = mutableState<string>("no assessment yet")
    /** Selected cultural profile for the next assessment (us|eu|cn|jp). */
    readonly aestheticsProfile: MutableState<string> = mutableState<string>("us")
    /** Regional composites + target distances (us/eu/cn/jp) — the feature
        vector viewed through each cultural lens. */
    readonly aestheticsRegional: MutableState<string[]> = mutableState<string[]>([])
    /** Perf snapshot from the target (get_perf), formatted as display lines. */
    readonly perfLines: MutableState<string[]> = mutableState<string[]>([])
    /** Active right-pane tab: 0 = selected-node details, 1 = perf. */
    readonly activeTab: MutableState<int> = mutableState<int>(0)
    /** Rolling FPS samples (oldest first) feeding the perf graph. */
    readonly fpsHistory: MutableState<double[]> = mutableState<double[]>([])

    /** Parse and adopt a versioned dump; throws on schema mismatch or bad JSON. */
    applyDump(dumpJson: string): void {
        // One parse for both the nodes and the schema version — the versioned
        // variant returns what flattenDump already validated against.
        const flattened = flattenDumpVersioned(dumpJson)
        const nodes = flattened.nodes
        const treeRoot = buildTree(nodes)
        if (treeRoot === undefined) {
            throw new Error("empty dump")
        }
        this.root.value = treeRoot
        this.schemaVersion.value = flattened.version
        this.nodeCount.value = countNodes(treeRoot)
        const bounds = effectiveScreenBounds(treeRoot)
        this.targetScreenWidth.value = bounds.width
        this.targetScreenHeight.value = bounds.height
        this.selected.value = undefined
    }

    select(node: InspectorNode | undefined): void {
        this.selected.value = node
    }

    /** Append one FPS sample to the rolling history (bounded), replacing the
        array so the graph reader scope invalidates reliably. */
    recordFps(fps: double): void {
        const next = this.fpsHistory.value.slice(0)
        next.push(fps)
        if (next.length > MAX_FPS_SAMPLES) {
            next.shift()
        }
        this.fpsHistory.value = next
    }

    /** Adopt a get_perf reply (the wire JSON from perfSnapshotToJsonElement)
        and format it into the perf panel's display lines. */
    applyPerf(perfJson: string): void {
        const root = tryParseJson(perfJson)
        if (root === undefined) {
            this.perfLines.value = ["perf: no data — is the target running a perf observer?"]
            return
        }
        const error = readString(root, "error")
        if (error.length > 0) {
            this.perfLines.value = [`perf unavailable: ${error}`]
            return
        }
        const fps = root.tryGetElement("fps")?.tryAsDouble() ?? 0.0
        const jank = root.tryGetElement("jankCount")?.tryAsLong() ?? 0
        const rssKb = root.tryGetElement("rssKb")?.tryAsLong() ?? 0
        this.recordFps(fps)
        const lines: string[] = [
            `FPS ${fps.toFixed(1)}   jank ${jank}   RSS ${formatKb(rssKb)}`,
            `frame    ${phaseLabel(root, "frameTimeUs")}`,
            `recompute ${phaseLabel(root, "recomputeUs")}`,
            `draw     ${phaseLabel(root, "drawUs")}`,
        ]
        const runtimeProfiler = root.tryGetElement("runtimeProfiler")
        if (runtimeProfiler !== undefined) {
            const invalidations = runtimeProfiler.tryGetElement("invalidations")?.tryAsLong() ?? 0
            const builds = runtimeProfiler.tryGetElement("builds")?.tryAsLong() ?? 0
            const realDraws = runtimeProfiler.tryGetElement("realDraws")?.tryAsLong() ?? 0
            const cachedDraws = runtimeProfiler.tryGetElement("cachedDraws")?.tryAsLong() ?? 0
            // the counters fire only on instrumented runtime paths — hide the
            // all-zero block instead of presenting noise as signal
            if (invalidations > 0 || builds > 0 || realDraws > 0 || cachedDraws > 0) {
                lines.push(`inv ${invalidations}  builds ${builds}`)
                lines.push(`draws  real ${realDraws}  cached ${cachedDraws}`)
            }
            const buildMax = runtimeProfiler.tryGetElement("buildMaxUs")?.tryAsLong() ?? 0
            const layoutMax = runtimeProfiler.tryGetElement("layoutMaxUs")?.tryAsLong() ?? 0
            const drawMax = runtimeProfiler.tryGetElement("drawMaxUs")?.tryAsLong() ?? 0
            lines.push(`rt build ${usToMs(buildMax)}  layout ${usToMs(layoutMax)}  draw ${usToMs(drawMax)}`)
        }
        this.perfLines.value = lines
    }

    /** Keys of tree nodes whose subtree is collapsed. The array is replaced
        (never mutated) on every toggle so reader scopes invalidate reliably;
        keys survive dump refreshes (same fingerprint formula as selection). */
    readonly collapsedKeys: MutableState<string[]> = mutableState<string[]>([])

    isCollapsed(key: string): boolean {
        const keys = this.collapsedKeys.value
        for (let i: int = 0; i < keys.length; i++) {
            if (keys[i] === key) {
                return true
            }
        }
        return false
    }

    toggleCollapsed(key: string): void {
        const keys = this.collapsedKeys.value
        const next: string[] = []
        let found = false
        for (let i: int = 0; i < keys.length; i++) {
            if (keys[i] === key) {
                found = true
            } else {
                next.push(keys[i])
            }
        }
        if (!found) {
            next.push(key)
        }
        this.collapsedKeys.value = next
    }

    /** Adopt an assess_aesthetics reply's report object (judgementToJSON
        shape) and format the aesthetics tab's display lines. */
    applyAesthetics(report: jsonx.JsonElement): void {
        const profile = readString(report, "profile")
        const composite = report.tryGetElement("composite")?.tryAsDouble() ?? -1.0
        const layersElem = report.tryGetElement("layers")
        let layerText = ""
        if (layersElem !== undefined) {
            const names = ["l0", "l1", "l2", "l3"]
            for (let i: int = 0; i < names.length; i++) {
                const status = readString(layersElem, names[i])
                if (status.length > 0) {
                    layerText += (layerText.length > 0 ? " · " : "") + `${names[i]} ${status}`
                }
            }
        }
        this.aestheticsSummary.value =
            `composite ${composite.toFixed(2)} · ${profile}${layerText.length > 0 ? " · " + layerText : ""}`

        const axesElem = report.tryGetElement("axes")
        const axisLines: string[] = []
        if (axesElem !== undefined) {
            const names = ["alignment", "spacing", "contrast", "balance", "symmetry", "density", "typography",
                "consistency", "churn", "color", "hierarchy", "affordance", "fit"]
            for (let i: int = 0; i < names.length; i++) {
                const score = axesElem.tryGetElement(names[i])?.tryAsDouble() ?? -1.0
                if (score >= 0.0) {
                    axisLines.push(`${names[i].padEnd(12, " ")} ${(score * 100).toFixed(0).padStart(3, " ")}%`)
                }
            }
        }
        // Feature-vector extras complete the 15-dim vector (12 axes + these
        // three — coverage/meanSaturation from L1 pixels, neuralPrior from L2).
        appendVectorLine(axisLines, report, "coverage", "coverage")
        appendVectorLine(axisLines, report, "saturation", "meanSaturation")
        appendVectorLine(axisLines, report, "neural", "neuralPrior")
        this.aestheticsAxes.value = axisLines

        // Regional composites + distances: one screen, four cultural lenses.
        const regionalLines: string[] = []
        const composites = report.tryGetElement("regionalComposites")
        if (composites !== undefined) {
            regionalLines.push(regionalRow("composite ", composites, false))
        }
        const distances = report.tryGetElement("regionalDistances")
        if (distances !== undefined) {
            regionalLines.push(regionalRow("distance  ", distances, true))
        }
        this.aestheticsRegional.value = regionalLines

        const violationLines: string[] = []
        const violations = report.tryGetElement("violations")
        if (violations !== undefined && violations.jsonType === jsonx.JsonType.JsonArray) {
            const array = violations.asArray()
            for (let i: int = 0; i < array.length; i++) {
                const v = array[i]
                violationLines.push(
                    `[${readString(v, "severity")}] ${readString(v, "componentId")}: ${readString(v, "observed")} → ${readString(v, "directive")}`)
            }
        }
        const findings = report.tryGetElement("judgeFindings")
        if (findings !== undefined && findings.jsonType === jsonx.JsonType.JsonArray) {
            const array = findings.asArray()
            for (let i: int = 0; i < array.length; i++) {
                const f = array[i]
                violationLines.push(
                    `[judge] ${readString(f, "componentId")}: ${readString(f, "observed")} → ${readString(f, "directive")}`)
            }
        }
        this.aestheticsViolations.value = violationLines
    }

    /**
     * Pane size arrives from onResize DURING the layout pass. Writing the
     * states inline would re-run reader scopes re-entrantly mid-layout — and
     * a structural if/else swap in that re-render corrupts the component tree
     * (empty semantics offline, SIGBUS on the next full rebuild). Hop the
     * write onto the dispatcher so it applies between frames.
     */
    setPaneSize(width: int, height: int): void {
        this.paneDispatcher.setTimeout((): void => {
            this.paneWidth.value = width
            this.paneHeight.value = height
        }, 0)
    }
}

/** The dump root is an artificial 0×0 node; the first descendant in document
    order with real bounds (the window) carries the target screen size. */
function effectiveScreenBounds(root: InspectorNode): SelectorRect {
    const own = root.summary.bounds
    if (own.width > 0 && own.height > 0) {
        return own
    }
    const children = root.children
    for (let i: int = 0; i < children.length; i++) {
        const found = effectiveScreenBounds(children[i])
        if (found.width > 0 && found.height > 0) {
            return found
        }
    }
    return own
}

function usToMs(us: long): string {
    return `${(us.toDouble() / 1000.0).toFixed(1)}ms`
}

function formatKb(kb: long): string {
    if (kb < 1024) {
        return `${kb}KB`
    }
    return `${(kb.toDouble() / 1024.0).toFixed(1)}MB`
}

function phaseLabel(parent: jsonx.JsonElement, key: string): string {
    const phase = parent.tryGetElement(key)
    if (phase === undefined) {
        return "—"
    }
    const p50 = phase.tryGetElement("p50Us")?.tryAsLong() ?? 0
    const p95 = phase.tryGetElement("p95Us")?.tryAsLong() ?? 0
    const p99 = phase.tryGetElement("p99Us")?.tryAsLong() ?? 0
    const max = phase.tryGetElement("maxUs")?.tryAsLong() ?? 0
    return `p50 ${usToMs(p50)}  p95 ${usToMs(p95)}  p99 ${usToMs(p99)}  max ${usToMs(max)}`
}

/** Append one 0..1 feature-vector line (label → %), skipped when unassessed (< 0). */
function appendVectorLine(lines: string[], report: jsonx.JsonElement, label: string, field: string): void {
    const value = report.tryGetElement(field)?.tryAsDouble() ?? -1.0
    if (value < 0.0) return
    lines.push(`${label.padEnd(12, " ")} ${(value * 100).toFixed(0).padStart(3, " ")}%`)
}

/** One "us 71%  eu 68%  cn 65%  jp 63%" row over the four regional entries. */
function regionalRow(prefix: string, parent: jsonx.JsonElement, isDistance: boolean): string {
    const labels = ["us", "eu", "cn", "jp"]
    let line = prefix
    for (let i: int = 0; i < labels.length; i++) {
        const value = parent.tryGetElement(labels[i])?.tryAsDouble() ?? -1.0
        if (value < 0.0) continue
        line += isDistance
            ? `${labels[i]} ${value.toFixed(2)}  `
            : `${labels[i]} ${(value * 100).toFixed(0).padStart(3, " ")}%  `
    }
    return line
}

/** Offline fallback tree (schema v1 shape) shown until a live dump arrives. */
export const FIXTURE_DUMP: string = `{
  "schemaVersion": 1,
  "id": "n_1",
  "type": "Window",
  "visible": true,
  "clickable": false,
  "focusable": false,
  "bounds": { "x": 0, "y": 0, "width": 420, "height": 860 },
  "children": [
    {
      "id": "n_2",
      "type": "Column",
      "visible": true,
      "clickable": false,
      "focusable": false,
      "bounds": { "x": 0, "y": 0, "width": 420, "height": 860 },
      "children": [
        {
          "id": "n_3",
          "type": "Text",
          "text": "Count: 0",
          "testId": "count-label",
          "visible": true,
          "clickable": false,
          "focusable": false,
          "bounds": { "x": 24, "y": 64, "width": 220, "height": 40 }
        },
        {
          "id": "n_4",
          "type": "Button",
          "text": "Increment",
          "testId": "inc-button",
          "visible": true,
          "clickable": true,
          "focusable": true,
          "bounds": { "x": 24, "y": 120, "width": 180, "height": 56 }
        },
        {
          "id": "n_5",
          "type": "Button",
          "text": "Reset",
          "testId": "reset-button",
          "visible": true,
          "clickable": true,
          "focusable": true,
          "bounds": { "x": 24, "y": 190, "width": 180, "height": 56 }
        },
        {
          "id": "n_6",
          "type": "Button (disabled)",
          "text": "Share",
          "visible": true,
          "clickable": true,
          "focusable": false,
          "bounds": { "x": 24, "y": 260, "width": 180, "height": 56 }
        },
        {
          "id": "n_7",
          "type": "TextField",
          "hint": "type here",
          "testId": "note-field",
          "visible": true,
          "clickable": true,
          "focusable": true,
          "bounds": { "x": 24, "y": 330, "width": 372, "height": 56 }
        }
      ]
    }
  ]
}`
