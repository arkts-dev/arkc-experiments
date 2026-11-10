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

import { DiagramModel, Direction, EdgeKind, NodeShape } from "../model/diagram"
import { decodeLabel, findArrow, readId } from "./lexer"
import { MAX_NODES, parseDirection } from "./flowchart"
import { IconAssignment, applyNodeIcons, parseIconLine, resolveIcon } from "./icon"

const START_ID = "__start__"
const END_ID = "__end__"

export function parseState(diagram: DiagramModel, lines: string[]): void {
    diagram.direction = Direction.TopDown
    const nodeIds: Set<string> = new Set<string>()
    const iconAssignments: IconAssignment[] = []
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line.length === 0 || line.startsWith("%%")) continue
        if (line.startsWith("stateDiagram")) continue
        if (line.startsWith("direction")) { parseDirection(line, diagram); continue }
        if (line.startsWith("note ")) continue
        if (line.startsWith("hide")) continue
        if (line.startsWith("icon ")) {
            const parsed = parseIconLine(line)
            if (parsed !== undefined) {
                const icon = resolveIcon(parsed.spec)
                if (icon !== undefined) iconAssignments.push({ ids: parsed.ids, icon: icon, color: parsed.color })
            }
            continue
        }
        if (line.startsWith("state ")) {
            parseStateDecl(line, diagram, nodeIds)
            continue
        }
        const arrow = findArrow(line, 0)
        if (arrow !== undefined) {
            parseStateTransition(line, diagram, nodeIds, arrow.index, arrow.token.length, arrow.kind)
            continue
        }
        parseBareState(line, diagram, nodeIds)
    }
    ensureStateEndpoints(diagram, nodeIds)
    applyNodeIcons(diagram.nodes, iconAssignments)
}

function addStateNode(diagram: DiagramModel, nodeIds: Set<string>, id: string, label: string, shape: NodeShape): void {
    if (nodeIds.has(id)) return
    if (diagram.nodes.length >= MAX_NODES) return
    nodeIds.add(id)
    diagram.nodes.push({
        id: id,
        label: label,
        shape: shape,
        subgraph: "",
        fill: 0,
        stroke: 0,
        strokeWidth: 1,
        dashed: false,
    })
}

function parseStateDecl(line: string, diagram: DiagramModel, nodeIds: Set<string>): void {
    let rest = line.substring("state".length).trim()
    if (rest.endsWith("{")) {
        rest = rest.substring(0, rest.length - 1).trim()
        const end = readId(rest, 0)
        if (end > 0) addStateNode(diagram, nodeIds, rest.substring(0, end), rest.substring(0, end), NodeShape.Rounded)
        return
    }
    if (rest.startsWith("\"")) {
        const close = rest.indexOf("\"", 1)
        if (close >= 0) {
            const description = rest.substring(1, close)
            const after = rest.substring(close + 1).trim()
            if (after.startsWith("as ")) {
                const id = after.substring(3).trim()
                if (id.length > 0) addStateNode(diagram, nodeIds, id, decodeLabel(description), NodeShape.Rounded)
            }
            return
        }
    }
    const end = readId(rest, 0)
    if (end > 0) {
        const id = rest.substring(0, end)
        const tail = rest.substring(end).trim()
        let label = id
        if (tail.startsWith(":")) label = decodeLabel(tail.substring(1).trim())
        addStateNode(diagram, nodeIds, id, label, NodeShape.Rounded)
    }
}

function parseBareState(line: string, diagram: DiagramModel, nodeIds: Set<string>): void {
    const end = readId(line, 0)
    if (end === 0) return
    const id = line.substring(0, end)
    const tail = line.substring(end).trim()
    let label = id
    if (tail.startsWith(":")) label = decodeLabel(tail.substring(1).trim())
    addStateNode(diagram, nodeIds, id, label, NodeShape.Rounded)
}

function parseStateTransition(
    line: string,
    diagram: DiagramModel,
    nodeIds: Set<string>,
    arrowIndex: int,
    arrowLength: int,
    kind: EdgeKind
): void {
    const leftRaw = line.substring(0, arrowIndex).trim()
    let rightRaw = line.substring(arrowIndex + arrowLength).trim()
    let label = ""
    const colon = rightRaw.indexOf(":")
    if (colon >= 0) {
        label = rightRaw.substring(colon + 1).trim()
        rightRaw = rightRaw.substring(0, colon).trim()
    }
    const from = leftRaw === "[*]" ? START_ID : leftRaw
    const to = rightRaw === "[*]" ? END_ID : rightRaw
    if (from === START_ID) addStateNode(diagram, nodeIds, START_ID, "", NodeShape.Circle)
    if (to === END_ID) addStateNode(diagram, nodeIds, END_ID, "", NodeShape.Circle)
    if (from.length > 0) addStateNode(diagram, nodeIds, from, from, NodeShape.Rounded)
    if (to.length > 0) addStateNode(diagram, nodeIds, to, to, NodeShape.Rounded)
    diagram.edges.push({ from: from, to: to, label: decodeLabel(label), kind: kind })
}

function ensureStateEndpoints(diagram: DiagramModel, nodeIds: Set<string>): void {
    for (let i = 0; i < diagram.edges.length; i++) {
        const edge = diagram.edges[i]
        if (edge.from === START_ID) addStateNode(diagram, nodeIds, START_ID, "", NodeShape.Circle)
        if (edge.to === END_ID) addStateNode(diagram, nodeIds, END_ID, "", NodeShape.Circle)
    }
}
