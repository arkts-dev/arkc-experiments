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

import {
    DiagramModel,
    DiagramNodeSpec,
    Direction,
    EdgeKind,
    NodeShape
} from "../model/diagram"
import {
    decodeLabel,
    findArrow,
    parseHexColor,
    parseNodeDecl,
    readId,
    splitCommaList,
    splitNodeList
} from "./lexer"
import { IconAssignment, applyNodeIcons, parseIconLine, resolveIcon } from "./icon"

// Caps keep a hostile or pasted-huge source from turning into a layout that
// runs for minutes: `&` lists expand to a cross product, so ~10 KB of input
// can otherwise produce a million edges.
export const MAX_NODES: int = 2000
export const MAX_EDGES: int = 10000
const MAX_EDGE_EXPANSION: int = 1000

interface StyleSpec {
    // @SuppressWarnings("optional-interface-property")
    fill?: int
    // @SuppressWarnings("optional-interface-property")
    stroke?: int
    // @SuppressWarnings("optional-interface-property")
    strokeWidth?: float
    // @SuppressWarnings("optional-interface-property")
    dashed?: boolean
}

class ClassAssignment {
    nodeIds: string[] = []
    className: string = ""
}

class StyleAssignment {
    nodeIds: string[] = []
    spec: StyleSpec = {}
}

export function parseFlowchart(diagram: DiagramModel, lines: string[]): void {
    const classDefs: Map<string, StyleSpec> = new Map<string, StyleSpec>()
    const classAssignments: ClassAssignment[] = []
    const styleAssignments: StyleAssignment[] = []
    const iconAssignments: IconAssignment[] = []
    const subgraphStack: string[] = []
    const nodeIds: Set<string> = new Set<string>()

    for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line.length === 0 || line.startsWith("%%")) continue

        if (line.startsWith("flowchart") || line.startsWith("graph")) {
            parseDirection(line, diagram)
        } else if (line.startsWith("subgraph")) {
            const head = parseSubgraphLine(line)
            if (head !== undefined) {
                let id = head.id
                if (id.length === 0) id = "subgraph_" + diagram.subgraphs.length
                diagram.subgraphs.push({ id: id, title: head.title })
                subgraphStack.push(id)
            }
        } else if (line === "end" || line.startsWith("end ")) {
            if (subgraphStack.length > 0) subgraphStack.pop()
        } else if (line.startsWith("classDef ")) {
            const def = parseClassDef(line)
            if (def !== undefined) classDefs.set(def.name, def.spec)
        } else if (line.startsWith("class ")) {
            const assignment = parseClassLine(line)
            if (assignment !== undefined) classAssignments.push(assignment)
        } else if (line.startsWith("style ")) {
            const assignment = parseStyleLine(line)
            if (assignment !== undefined) styleAssignments.push(assignment)
        } else if (line.startsWith("linkStyle")) {
            // edge styling is not supported yet
        } else if (line.startsWith("icon ")) {
            const parsed = parseIconLine(line)
            if (parsed !== undefined) {
                const icon = resolveIcon(parsed.spec)
                if (icon !== undefined) {
                    iconAssignments.push({ ids: parsed.ids, icon: icon, color: parsed.color })
                }
            }
        } else if (findArrow(line, 0) !== undefined) {
            parseEdgeLine(line, diagram, nodeIds, currentSubgraph(subgraphStack))
        } else {
            const decl = parseNodeDecl(line)
            if (decl !== undefined) {
                addNode(diagram, nodeIds, decl.id, decl.label, decl.shape, currentSubgraph(subgraphStack))
            }
        }
    }

    applyStyles(diagram, classDefs, classAssignments, styleAssignments)
    applyNodeIcons(diagram.nodes, iconAssignments)
}

function currentSubgraph(stack: string[]): string {
    return stack.length > 0 ? stack[stack.length - 1] : ""
}

export function parseDirection(line: string, diagram: DiagramModel): void {
    const tokens = line.split(" ")
    for (let i = 0; i < tokens.length; i++) {
        const token = tokens[i].trim()
        if (token === "LR") { diagram.direction = Direction.LeftRight; return }
        if (token === "RL") { diagram.direction = Direction.RightLeft; return }
        if (token === "TD" || token === "TB") { diagram.direction = Direction.TopDown; return }
        if (token === "BT") { diagram.direction = Direction.BottomTop; return }
    }
}

interface SubgraphHead {
    id: string
    title: string
}

function parseSubgraphLine(line: string): SubgraphHead | undefined {
    const rest = line.substring("subgraph".length).trim()
    if (rest.length === 0) return undefined
    const end = readId(rest, 0)
    const id = rest.substring(0, end)
    const tail = rest.substring(end).trim()
    let title = ""
    if (tail.startsWith("[")) {
        const close = tail.indexOf("]")
        if (close >= 0) title = decodeLabel(tail.substring(1, close))
    } else if (tail.startsWith("(")) {
        const close = tail.indexOf(")")
        if (close >= 0) title = decodeLabel(tail.substring(1, close))
    } else if (tail.length > 0) {
        title = decodeLabel(tail)
    }
    return { id: id, title: title }
}

interface ClassDef {
    name: string
    spec: StyleSpec
}

function parseClassDef(line: string): ClassDef | undefined {
    const rest = line.substring("classDef".length).trim()
    const end = readId(rest, 0)
    if (end === 0) return undefined
    const name = rest.substring(0, end)
    const specText = rest.substring(end).trim()
    return { name: name, spec: parseStyleSpec(specText) }
}

function parseClassLine(line: string): ClassAssignment | undefined {
    const rest = line.substring("class".length).trim()
    const parts = rest.split(" ")
    if (parts.length < 2) return undefined
    const className = parts[parts.length - 1].trim()
    const nodeList = rest.substring(0, rest.length - className.length).trim()
    return { nodeIds: splitCommaList(nodeList), className: className }
}

function parseStyleLine(line: string): StyleAssignment | undefined {
    const rest = line.substring("style".length).trim()
    const colon = rest.indexOf(":")
    if (colon < 0) return undefined
    let keyStart = colon
    while (keyStart > 0) {
        const prev = rest.substring(keyStart - 1, keyStart)
        if (prev === " " || prev === ",") break
        keyStart--
    }
    const idText = rest.substring(0, keyStart).trim()
    const specText = rest.substring(keyStart).trim()
    if (idText.length === 0) return undefined
    return { nodeIds: splitCommaList(idText), spec: parseStyleSpec(specText) }
}

function parseStyleSpec(text: string): StyleSpec {
    const spec: StyleSpec = {}
    const parts = text.split(",")
    for (let i = 0; i < parts.length; i++) {
        const part = parts[i].trim()
        if (part.length === 0) continue
        const colon = part.indexOf(":")
        if (colon < 0) continue
        const key = part.substring(0, colon).trim()
        const value = part.substring(colon + 1).trim()
        if (key === "fill") {
            spec.fill = parseHexColor(value)
        } else if (key === "stroke") {
            spec.stroke = parseHexColor(value)
        } else if (key === "stroke-width") {
            const cleaned = value.split("px").join("").trim()
            if (cleaned.length > 0) spec.strokeWidth = Number.parseFloat(cleaned).toFloat()
        } else if (key === "stroke-dasharray") {
            spec.dashed = true
        }
    }
    return spec
}

function parseEdgeLine(line: string, diagram: DiagramModel, nodeIds: Set<string>, subgraph: string): void {
    let rest = line
    let sources: string[] | undefined = undefined
    while (true) {
        const arrow = findArrow(rest, 0)
        if (arrow === undefined) break
        let leftRaw = rest.substring(0, arrow.index)
        let rightRaw = rest.substring(arrow.index + arrow.token.length)
        let label = ""
        if (rightRaw.startsWith("|")) {
            const close = rightRaw.indexOf("|", 1)
            if (close >= 0) {
                label = rightRaw.substring(1, close).trim()
                rightRaw = rightRaw.substring(close + 1)
            }
        }
        if (label === "" && sources === undefined) {
            const dashPosition = leftRaw.lastIndexOf(" -- ")
            if (dashPosition >= 0) {
                label = leftRaw.substring(dashPosition + 4).trim()
                leftRaw = leftRaw.substring(0, dashPosition)
            }
        }
        const fromIds: string[] = sources !== undefined ? sources : resolveEndpoints(leftRaw, diagram, nodeIds, subgraph)
        const nextArrow = findArrow(rightRaw, 0)
        let toIds: string[]
        let remaining = ""
        if (nextArrow !== undefined) {
            toIds = resolveEndpoints(rightRaw.substring(0, nextArrow.index), diagram, nodeIds, subgraph)
            remaining = rightRaw.substring(nextArrow.index)
        } else {
            toIds = resolveEndpoints(rightRaw, diagram, nodeIds, subgraph)
        }
        // A single `a&b&... --> x&y&...` line expands to the full cross
        // product; past the cap the line is dropped rather than expanded.
        if (fromIds.length * toIds.length <= MAX_EDGE_EXPANSION) {
            for (let sourceIndex = 0; sourceIndex < fromIds.length; sourceIndex++) {
                for (let targetIndex = 0; targetIndex < toIds.length; targetIndex++) {
                    addEdge(diagram, fromIds[sourceIndex], toIds[targetIndex], label, arrow.kind)
                }
            }
        }
        if (nextArrow === undefined) break
        sources = toIds
        rest = remaining
    }
}

function resolveEndpoints(raw: string, diagram: DiagramModel, nodeIds: Set<string>, subgraph: string): string[] {
    const parts = splitNodeList(raw)
    const ids: string[] = []
    for (let i = 0; i < parts.length; i++) {
        ids.push(resolveEndpoint(parts[i], diagram, nodeIds, subgraph))
    }
    return ids
}

function resolveEndpoint(raw: string, diagram: DiagramModel, nodeIds: Set<string>, subgraph: string): string {
    const trimmed = raw.trim()
    const decl = parseNodeDecl(trimmed)
    if (decl !== undefined) {
        // A bare `id` is a reference; `id[...]`/`id{...}` is a declaration that
        // must win over any earlier bare reference (forward reference).
        if (trimmed === decl.id) {
            addImplicitNode(diagram, nodeIds, decl.id, subgraph)
        } else {
            addNode(diagram, nodeIds, decl.id, decl.label, decl.shape, subgraph)
        }
        return decl.id
    }
    addImplicitNode(diagram, nodeIds, trimmed, subgraph)
    return trimmed
}

// Explicit declaration: overwrite a previously-created bare node's label/shape.
function addNode(diagram: DiagramModel, nodeIds: Set<string>, id: string, label: string, shape: NodeShape, subgraph: string): void {
    for (let i = 0; i < diagram.nodes.length; i++) {
        if (diagram.nodes[i].id === id) {
            diagram.nodes[i].label = label
            diagram.nodes[i].shape = shape
            if (subgraph.length > 0) diagram.nodes[i].subgraph = subgraph
            return
        }
    }
    if (diagram.nodes.length >= MAX_NODES) return
    nodeIds.add(id)
    diagram.nodes.push({
        id: id,
        label: label,
        shape: shape,
        subgraph: subgraph,
        fill: 0,
        stroke: 0,
        strokeWidth: 1,
        dashed: false,
    })
}

// Bare reference: create only if the node does not exist yet.
function addImplicitNode(diagram: DiagramModel, nodeIds: Set<string>, id: string, subgraph: string): void {
    if (nodeIds.has(id)) return
    if (diagram.nodes.length >= MAX_NODES) return
    nodeIds.add(id)
    diagram.nodes.push({
        id: id,
        label: id,
        shape: NodeShape.Rectangle,
        subgraph: subgraph,
        fill: 0,
        stroke: 0,
        strokeWidth: 1,
        dashed: false,
    })
}

function addEdge(diagram: DiagramModel, from: string, to: string, label: string, kind: EdgeKind): void {
    if (diagram.edges.length >= MAX_EDGES) return
    diagram.edges.push({ from: from, to: to, label: decodeLabel(label), kind: kind })
}

function applyStyles(
    diagram: DiagramModel,
    classDefs: Map<string, StyleSpec>,
    classAssignments: ClassAssignment[],
    styleAssignments: StyleAssignment[]
): void {
    const nodeMap: Map<string, DiagramNodeSpec> = new Map<string, DiagramNodeSpec>()
    for (let i = 0; i < diagram.nodes.length; i++) {
        nodeMap.set(diagram.nodes[i].id, diagram.nodes[i])
    }
    for (let i = 0; i < classAssignments.length; i++) {
        const assignment = classAssignments[i]
        const spec = classDefs.get(assignment.className)
        if (spec === undefined) continue
        for (let j = 0; j < assignment.nodeIds.length; j++) {
            const node = nodeMap.get(assignment.nodeIds[j])
            if (node !== undefined) applySpec(node, spec)
        }
    }
    for (let i = 0; i < styleAssignments.length; i++) {
        const assignment = styleAssignments[i]
        for (let j = 0; j < assignment.nodeIds.length; j++) {
            const node = nodeMap.get(assignment.nodeIds[j])
            if (node !== undefined) applySpec(node, assignment.spec)
        }
    }
}

function applySpec(node: DiagramNodeSpec, spec: StyleSpec): void {
    if (spec.fill !== undefined) node.fill = spec.fill!
    if (spec.stroke !== undefined) node.stroke = spec.stroke!
    if (spec.strokeWidth !== undefined) node.strokeWidth = spec.strokeWidth!
    if (spec.dashed !== undefined) node.dashed = spec.dashed!
}
