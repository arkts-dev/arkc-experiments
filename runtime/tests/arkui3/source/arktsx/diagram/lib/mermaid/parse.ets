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

import { DiagramModel, DiagramKind } from "../model/diagram"
import { parseFlowchart } from "./flowchart"
import { parseSequence } from "./sequence"
import { parseState } from "./state"
import { parseGantt } from "./gantt"
import { parsePie } from "./pie"
import { parseEr } from "./er"
import { parseClass } from "./class"

// Parse Mermaid source into a normalized DiagramModel. Accepts a fenced
// (```mermaid ... ```) or bare block.
export function parseMermaid(source: string): DiagramModel {
    const lines = stripFences(source)
    const diagram = new DiagramModel()
    diagram.kind = detectKind(lines)
    if (diagram.kind === DiagramKind.Sequence) {
        parseSequence(diagram, lines)
    } else if (diagram.kind === DiagramKind.State) {
        parseState(diagram, lines)
    } else if (diagram.kind === DiagramKind.Gantt) {
        parseGantt(diagram, lines)
    } else if (diagram.kind === DiagramKind.Pie) {
        parsePie(diagram, lines)
    } else if (diagram.kind === DiagramKind.Er) {
        parseEr(diagram, lines)
    } else if (diagram.kind === DiagramKind.Class) {
        parseClass(diagram, lines)
    } else {
        parseFlowchart(diagram, lines)
    }
    return diagram
}

function detectKind(lines: string[]): DiagramKind {
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line.length === 0 || line.startsWith("%%")) continue
        if (line.startsWith("sequenceDiagram")) return DiagramKind.Sequence
        if (line.startsWith("stateDiagram")) return DiagramKind.State
        if (line.startsWith("gantt")) return DiagramKind.Gantt
        if (line.startsWith("pie")) return DiagramKind.Pie
        if (line.startsWith("erDiagram")) return DiagramKind.Er
        if (line.startsWith("classDiagram")) return DiagramKind.Class
        if (line.startsWith("flowchart") || line.startsWith("graph")) return DiagramKind.Flowchart
    }
    return DiagramKind.Flowchart
}

// Extract every ```mermaid ... ``` block from a Markdown document.
export function extractMermaidBlocks(markdown: string): string[] {
    const lines = markdown.split("\n")
    const blocks: string[] = []
    let inBlock = false
    let current: string[] = []
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line.startsWith("```mermaid")) {
            inBlock = true
            current = []
        } else if (line === "```" && inBlock) {
            inBlock = false
            blocks.push(current.join("\n"))
        } else if (inBlock) {
            current.push(lines[i])
        }
    }
    return blocks
}

function stripFences(source: string): string[] {
    const raw = source.split("\n")
    let start = 0
    let end = raw.length
    if (raw.length > 0 && raw[0].trim().startsWith("```")) start = 1
    if (end > start && raw[end - 1].trim() === "```") end = end - 1
    const result: string[] = []
    for (let i = start; i < end; i++) {
        result.push(raw[i])
    }
    return result
}
