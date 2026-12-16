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
 * Offline L0: turn a serialized ComponentHierarchyDumper tree (DUMP_SCHEMA_VERSION 1 —
 * the JSON preso goldens and the grasp hierarchy dump both emit) into the same
 * [MeasuredBox] records the live [AestheticsWalker] produces, so a screenshot
 * plus its hierarchy dump can be scored with no live component tree.
 *
 * Color semantics are reproduced faithfully, including the dumper's one wart:
 * it stores a text node's *text* color in `backgroundColor` (it copies
 * `style.color` for every node, and a TextCoreNode's style.color IS its text
 * color). So a text node's `backgroundColor` is its foreground, and its
 * background is the nearest non-text ancestor's `backgroundColor`.
 */

import { Color } from "arktsx.ui"
import { AestheticThresholds, AestheticsReport, MeasuredBox } from "./types"
import { assessBoxes } from "./metrics"
import { reportFromGeometry } from "./report"

const MAX_DUMP_DEPTH: int = 64
const MAX_DUMP_NODES: int = 100000
const DISABLED_SUFFIX: string = " (disabled)"

/** Parse a "RRGGBB"/"RRGGBBAA"/"#…" color string; undefined when absent or malformed. */
export function hexToColor(hex: string): Color | undefined {
    const trimmed = hex.trim()
    if (trimmed.length === 0) return undefined
    try {
        return Color.parse(trimmed)
    } catch (_invalid) {
        return undefined
    }
}

/**
 * Parse a hierarchy-dump JSON string into laid-out boxes. The root is included
 * (its box defines the frame); invisible/zero-area boxes are kept — the metric
 * pass filters them, matching assessBoxes on a live walk.
 */
export function dumpToBoxes(jsonText: string): MeasuredBox[] {
    const root = JSON.parseJsonElement(jsonText)
    if (root.jsonType !== jsonx.JsonType.JsonObject) {
        return []
    }
    const boxes: MeasuredBox[] = []
    const rootId = readString(root, "id")
    dumpVisit(root, "", rootId.length > 0 ? rootId : "root", undefined, undefined, 0, boxes)
    return boxes
}

function dumpVisit(
    el: jsonx.JsonElement,
    parentPath: string,
    ownPath: string,
    inheritedBackground: Color | undefined,
    inheritedForeground: Color | undefined,
    depth: int,
    out: MeasuredBox[]
): void {
    if (depth > MAX_DUMP_DEPTH) return
    if (out.length >= MAX_DUMP_NODES) return

    const id = readString(el, "id")
    const type = readString(el, "type")
    const isText = isTextType(type)
    const ownBackground = hexToColor(readString(el, "backgroundColor"))
    const ownForeground = hexToColor(readString(el, "foregroundColor"))

    // Background: only non-text nodes contribute their fill; a text node's
    // `backgroundColor` is its text color (see the file doc).
    const background = isText ? inheritedBackground : (ownBackground !== undefined ? ownBackground : inheritedBackground)
    // Foreground: text nodes take their text color (their own backgroundColor),
    // falling back to the inherited foreground then black; non-text nodes carry
    // the inherited foreground down to their children.
    let foreground: Color | undefined
    if (isText) {
        foreground = ownBackground !== undefined ? ownBackground : (inheritedForeground !== undefined ? inheritedForeground : Color.Black)
    } else {
        foreground = ownForeground !== undefined ? ownForeground : inheritedForeground
    }

    // `text` is the label for every node: a text node's own content, or a
    // non-text node's ComponentInfo name (e.g. "Container"). Keep it for all
    // nodes as the semantic label; the text-content field stays text-only.
    const label = readString(el, "text")
    const text = isText ? label : ""
    let contrast: double = 0
    // @SuppressWarnings("constant-condition")
    if (isText && foreground !== undefined && background !== undefined) {
        contrast = foreground.contrastWith(background)
    }

    const rect = readBounds(el)
    out.push(new MeasuredBox(
        id,
        type,
        ownPath,
        parentPath,
        rect.x.toDouble(),
        rect.y.toDouble(),
        rect.width.toDouble(),
        rect.height.toDouble(),
        readBool(el, "visible"),
        isText,
        text,
        label,
        foreground !== undefined ? foreground.toString() : "",
        background !== undefined ? background.toString() : "",
        contrast
    ))

    const children = el.tryGetElement("children")
    if (children !== undefined && children.jsonType === jsonx.JsonType.JsonArray) {
        const arr = children.asArray()
        for (let i = 0; i < arr.length; i++) {
            const child = arr[i]
            const childId = readString(child, "id")
            const segment = childId.length > 0 ? childId : `child[${i}]`
            const childPath = ownPath.length > 0 ? `${ownPath}/${segment}` : segment
            dumpVisit(child, ownPath, childPath, background, foreground, depth + 1, out)
        }
    }
}

/** Assess a hierarchy dump directly — L0 over a serialized tree, no live nodes. */
export function assessDump(
    jsonText: string,
    screenId: string,
    spacingSteps: double[]
): AestheticsReport | undefined {
    const boxes = dumpToBoxes(jsonText)
    if (boxes.length === 0) {
        return undefined
    }
    let screenW: double = 0
    let screenH: double = 0
    for (let i = 0; i < boxes.length; i++) {
        const b = boxes[i]
        if (!b.visible) continue
        if (b.right() > screenW) screenW = b.right()
        if (b.bottom() > screenH) screenH = b.bottom()
    }
    if (screenW <= 0 || screenH <= 0) {
        return undefined
    }
    const steps = spacingSteps.length > 0 ? spacingSteps : AestheticThresholds.DEFAULT_SPACING_STEPS
    return reportFromGeometry(screenId, assessBoxes(boxes, screenW, screenH, steps))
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

function readDouble(el: jsonx.JsonElement, key: string): double {
    const v = el.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonNumber) {
        return 0
    }
    return v.asDouble()
}

function readBounds(el: jsonx.JsonElement): Bounds {
    const b = el.tryGetElement("bounds")
    const rect = new Bounds()
    if (b === undefined) {
        return rect
    }
    rect.x = readInt(b, "x")
    rect.y = readInt(b, "y")
    rect.width = readInt(b, "width")
    rect.height = readInt(b, "height")
    return rect
}

function readInt(el: jsonx.JsonElement, key: string): int {
    const v = el.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonNumber) {
        return 0
    }
    const value = v.tryAsLong()
    return value === undefined ? 0 : value.toInt()
}

/**
 * Text nodes are typed differently by the two dump producers: the semantic
 * drawer emits lowercase "text", while ComponentHierarchyDumper's live `dump`
 * emits capitalized "Text" (and may append " (disabled)"). Normalize both.
 */
function isTextType(type: string): boolean {
    let normalized = type
    if (normalized.endsWith(DISABLED_SUFFIX)) {
        normalized = normalized.substring(0, normalized.length - DISABLED_SUFFIX.length)
    }
    return normalized.toLowerCase() === "text"
}

class Bounds {
    x: int = 0
    y: int = 0
    width: int = 0
    height: int = 0
}

/**
 * Parse the compact flat boxes array carried by the renderer's
 * aesthetics.report message (see report.ets buildReportJSON): items are
 * {id, type, x, y, w, h, text?} in screen coordinates, visible-only. Colors
 * are absent in that format, so contrast stays neutral — the deep-assessment
 * pass re-derives color evidence from the frame (L1), not from these boxes.
 */
export function boxesFromReportJSON(jsonText: string): MeasuredBox[] {
    const root = JSON.parseJsonElement(jsonText)
    if (root.jsonType !== jsonx.JsonType.JsonArray) {
        return []
    }
    const arr = root.asArray()
    const out: MeasuredBox[] = []
    for (let i = 0; i < arr.length && out.length < MAX_DUMP_NODES; i++) {
        const el = arr[i]
        if (el.jsonType !== jsonx.JsonType.JsonObject) continue
        const id = readString(el, "id")
        if (id.length === 0) continue
        const type = readString(el, "type")
        const x = readDouble(el, "x")
        const y = readDouble(el, "y")
        const w = readDouble(el, "w")
        const h = readDouble(el, "h")
        if (w <= 0 || h <= 0) continue
        const text = readString(el, "text")
        const isText = text.length > 0
        // parent linkage ("pc" = the parent's stamped id, resolved report-side;
        // legacy "p"/"path" carried full framework paths). parentPath is set to
        // the parent box's own path (= its id when stamped) so the spacing
        // fix's byPath lookup finds it.
        const pc = readString(el, "pc")
        const legacyPath = readString(el, "path")
        const legacyParent = readString(el, "p")
        // compact format: "s" declares this box jsonx-stamped; "#" synthetic
        // paths keep id !== path (the metrics pass reads that as mechanically
        // addressable; boxLabel shows the id). "pc" links the stamped parent
        // by the same "#id" convention so the spacing byPath lookup resolves.
        const stamped = pc.length > 0 || readBool(el, "s")
        const path = stamped ? "#" + id : (legacyPath.length > 0 ? legacyPath : id)
        let parent = legacyParent
        if (pc.length > 0) {
            parent = "#" + pc
        }
        out.push(new MeasuredBox(
            id,
            type.length > 0 ? type : "Box",
            path,
            parent,
            x,
            y,
            w,
            h,
            true,
            isText,
            text,
            "",
            "",
            "",
            0
        ))
    }
    return out
}
