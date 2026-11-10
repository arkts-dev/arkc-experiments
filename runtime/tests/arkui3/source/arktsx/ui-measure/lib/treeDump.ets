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
 * Generic tree-dump input for the harness — the same shape `grasp screen`
 * (and ComponentHierarchyDumper.dumpHierarchy) emits: a root node with
 * id/type/text/bounds/children. Converted into the cascade's MeasuredBox
 * vocabulary for an L0 (geometry-only) assessment. Contrast stays 0 because
 * the dump carries color *strings*, not resolved Color objects, so the
 * contrast axis is left unassessed rather than guessed.
 */

import { MeasuredBox } from "arktsx.aesthetics"

export class TreeDump {
    readonly boxes: MeasuredBox[]
    readonly screenW: double
    readonly screenH: double

    constructor(boxes: MeasuredBox[], screenW: double, screenH: double) {
        this.boxes = boxes
        this.screenW = screenW
        this.screenH = screenH
    }
}

export class TreeDumpError extends Error {
    constructor(message: string) {
        super(message)
    }
}

const ROOT_PATH: string = "Root"

/** Nesting cap so a hostile/deeply-nested tree dump cannot overflow the stack. */
const MAX_TREE_DEPTH: int = 256

/** Parse a grasp-style tree dump into cascade boxes. Throws TreeDumpError on malformed input. */
export function parseTreeDump(text: string): TreeDump {
    let root: jsonx.JsonElement
    try {
        root = JSON.parseJsonElement(text)
    } catch (_notJson) {
        throw new TreeDumpError("tree: not valid JSON")
    }
    if (root.jsonType !== jsonx.JsonType.JsonObject) {
        throw new TreeDumpError("tree: top level must be an object")
    }
    const rootBounds = boundsOf(root)
    if (rootBounds === undefined) {
        throw new TreeDumpError("tree: root has no bounds")
    }
    const boxes: MeasuredBox[] = []
    const originX = rootBounds[0].toDouble()
    const originY = rootBounds[1].toDouble()
    collectNode(root, ROOT_PATH, "", originX, originY, boxes)
    if (boxes.length === 0) {
        throw new TreeDumpError("tree: no measurable nodes")
    }
    return new TreeDump(boxes, rootBounds[2].toDouble(), rootBounds[3].toDouble())
}

function collectNode(
    node: jsonx.JsonElement,
    ownPath: string,
    parentPath: string,
    originX: double,
    originY: double,
    out: MeasuredBox[]
): void {
    collectNodeDepth(node, ownPath, parentPath, originX, originY, out, 0)
}

function collectNodeDepth(
    node: jsonx.JsonElement,
    ownPath: string,
    parentPath: string,
    originX: double,
    originY: double,
    out: MeasuredBox[],
    depth: int
): void {
    if (depth > MAX_TREE_DEPTH) return
    const box = nodeBox(node, ownPath, parentPath, originX, originY)
    if (box !== undefined) {
        out.push(box)
    }
    const children = node.tryGetElement("children")
    if (children !== undefined && children.jsonType === jsonx.JsonType.JsonArray) {
        for (const child of children.asArray()) {
            if (child.jsonType !== jsonx.JsonType.JsonObject) continue
            const childId = stringField(child, "id") ?? "node"
            collectNodeDepth(child, `${ownPath}/${childId}`, ownPath, originX, originY, out, depth + 1)
        }
    }
}

function nodeBox(
    node: jsonx.JsonElement,
    ownPath: string,
    parentPath: string,
    originX: double,
    originY: double
): MeasuredBox | undefined {
    const bounds = boundsOf(node)
    if (bounds === undefined) return undefined
    const id = stringField(node, "id") ?? ownPath
    const type = stringField(node, "type") ?? "Component"
    const text = stringField(node, "text") ?? ""
    const hint = stringField(node, "hint") ?? ""
    const textContent = text.length > 0 ? text : hint
    return new MeasuredBox(
        id,
        type,
        ownPath,
        parentPath,
        bounds[0].toDouble() - originX,
        bounds[1].toDouble() - originY,
        bounds[2].toDouble(),
        bounds[3].toDouble(),
        boolField(node, "visible") ?? true,
        textContent.length > 0,
        textContent,
        type,
        stringField(node, "foregroundColor") ?? "",
        stringField(node, "backgroundColor") ?? "",
        0.0)
}

function boundsOf(node: jsonx.JsonElement): int[] | undefined {
    const b = node.tryGetElement("bounds")
    if (b === undefined || b.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const x = intField(b, "x")
    const y = intField(b, "y")
    const width = intField(b, "width")
    const height = intField(b, "height")
    if (x === undefined || y === undefined || width === undefined || height === undefined) return undefined
    return [x, y, width, height]
}

function intField(el: jsonx.JsonElement, key: string): int | undefined {
    const value = el.tryGetElement(key)
    if (value === undefined || value.jsonType !== jsonx.JsonType.JsonNumber) return undefined
    const parsed = value.tryAsLong()
    return parsed === undefined ? undefined : parsed.toInt()
}

function stringField(el: jsonx.JsonElement, key: string): string | undefined {
    const value = el.tryGetElement(key)
    if (value === undefined || value.jsonType !== jsonx.JsonType.JsonString) return undefined
    return value.asString()
}

function boolField(el: jsonx.JsonElement, key: string): boolean | undefined {
    const value = el.tryGetElement(key)
    if (value === undefined) return undefined
    if (value.jsonType === jsonx.JsonType.JsonTrue) return true
    if (value.jsonType === jsonx.JsonType.JsonFalse) return false
    return undefined
}
