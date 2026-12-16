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

import { svgIconByName } from "arktsx.ui"
import { ClassSpec, DiagramNodeSpec, ErEntity, SequenceParticipant } from "../model/diagram"
import { splitCommaList } from "./lexer"

export interface IconLine {
    ids: string[]
    spec: string
    // @SuppressWarnings("optional-interface-property")
    color?: int
}

// A resolved icon directive, ready to apply to nodes once the whole source has
// been scanned (so forward references to nodes declared later still resolve).
export interface IconAssignment {
    ids: string[]
    icon: string
    // @SuppressWarnings("optional-interface-property")
    color?: int
}

export function applyNodeIcons(nodes: DiagramNodeSpec[], assignments: IconAssignment[]): void {
    const nodeMap: Map<string, DiagramNodeSpec> = new Map<string, DiagramNodeSpec>()
    for (let i = 0; i < nodes.length; i++) {
        nodeMap.set(nodes[i].id, nodes[i])
    }
    for (let i = 0; i < assignments.length; i++) {
        const assignment = assignments[i]
        for (let j = 0; j < assignment.ids.length; j++) {
            const node = nodeMap.get(assignment.ids[j])
            if (node !== undefined) applyIcon(node, assignment)
        }
    }
}

export function applyParticipantIcons(participants: SequenceParticipant[], assignments: IconAssignment[]): void {
    const map: Map<string, SequenceParticipant> = new Map<string, SequenceParticipant>()
    for (let i = 0; i < participants.length; i++) {
        map.set(participants[i].id, participants[i])
    }
    for (let i = 0; i < assignments.length; i++) {
        const assignment = assignments[i]
        for (let j = 0; j < assignment.ids.length; j++) {
            const participant = map.get(assignment.ids[j])
            if (participant !== undefined) {
                participant.icon = assignment.icon
                if (assignment.color !== undefined) participant.iconColor = assignment.color!
            }
        }
    }
}

export function applyClassIcons(classes: ClassSpec[], assignments: IconAssignment[]): void {
    const map: Map<string, ClassSpec> = new Map<string, ClassSpec>()
    for (let i = 0; i < classes.length; i++) {
        map.set(classes[i].name, classes[i])
    }
    for (let i = 0; i < assignments.length; i++) {
        const assignment = assignments[i]
        for (let j = 0; j < assignment.ids.length; j++) {
            const spec = map.get(assignment.ids[j])
            if (spec !== undefined) {
                spec.icon = assignment.icon
                if (assignment.color !== undefined) spec.iconColor = assignment.color!
            }
        }
    }
}

export function applyErIcons(entities: ErEntity[], assignments: IconAssignment[]): void {
    const map: Map<string, ErEntity> = new Map<string, ErEntity>()
    for (let i = 0; i < entities.length; i++) {
        map.set(entities[i].name, entities[i])
    }
    for (let i = 0; i < assignments.length; i++) {
        const assignment = assignments[i]
        for (let j = 0; j < assignment.ids.length; j++) {
            const entity = map.get(assignment.ids[j])
            if (entity !== undefined) {
                entity.icon = assignment.icon
                if (assignment.color !== undefined) entity.iconColor = assignment.color!
            }
        }
    }
}

function applyIcon(node: DiagramNodeSpec, assignment: IconAssignment): void {
    node.icon = assignment.icon
    if (assignment.color !== undefined) node.iconColor = assignment.color!
}

// Parse `icon A,B Lock`, `icon A,B "M0 0 …"` or `icon A,B Lock #RRGGBB` into a
// node-id list, an icon spec (a single name token or a quoted SVG path string)
// and an optional trailing hex color for the icon glyph.
export function parseIconLine(line: string): IconLine | undefined {
    let rest = line.substring("icon".length).trim()
    if (rest.length === 0) return undefined
    let color: int | undefined = undefined
    // A trailing #hex token (6 or 8 digits) colors the glyph; strip it before
    // the id/spec split so it is never mistaken for the icon name.
    const lastSpace = rest.lastIndexOf(" ")
    if (lastSpace >= 0) {
        const candidate = rest.substring(lastSpace + 1).trim()
        const parsed = parseHexColor(candidate)
        if (parsed !== undefined) {
            color = parsed
            rest = rest.substring(0, lastSpace).trim()
            if (rest.length === 0) return undefined
        }
    }
    let spec = ""
    let idsText = rest
    const firstQuote = rest.indexOf("\"")
    if (firstQuote >= 0) {
        const closeQuote = rest.indexOf("\"", firstQuote + 1)
        if (closeQuote < 0) return undefined
        spec = rest.substring(firstQuote + 1, closeQuote)
        idsText = rest.substring(0, firstQuote).trim()
    } else {
        const split = rest.lastIndexOf(" ")
        if (split < 0) return undefined
        spec = rest.substring(split + 1).trim()
        idsText = rest.substring(0, split).trim()
    }
    if (spec.length === 0 || idsText.length === 0) return undefined
    const ids = splitCommaList(idsText)
    if (ids.length === 0) return undefined
    return { ids: ids, spec: spec, color: color }
}

// `#RRGGBB` or `#AARRGGBB` to ARGB int; `undefined` for anything else.
export function parseHexColor(text: string): int | undefined {
    if (text.length !== 7 && text.length !== 9) return undefined
    if (text.substring(0, 1) !== "#") return undefined
    for (let i = 1; i < text.length; i++) {
        if (!isHexDigit(text.charCodeAt(i).toInt())) return undefined
    }
    if (text.length === 7) {
        const rgb = parseInt(text.substring(1), 16)
        return (0xFF000000 | rgb.toLong()).toInt()
    }
    // #AARRGGBB: reorder the pairs — the source reads alpha-first, the color
    // int is ARGB already, so a plain parse of the 8 digits is the value.
    return parseInt(text.substring(1), 16).toInt()
}

function isHexDigit(code: int): boolean {
    return (code >= 0x30 && code <= 0x39) // 0-9
        || (code >= 0x41 && code <= 0x46) // A-F
        || (code >= 0x61 && code <= 0x66) // a-f
}

// Resolve an icon spec to an SVG path string: a SvgIcons member name first,
// else the spec itself when it is a raw path (starts with a move command).
export function resolveIcon(spec: string): string | undefined {
    const byName = svgIconByName(spec)
    if (byName !== undefined) return byName
    const trimmed = spec.trim()
    if (trimmed.length > 0) {
        const first = trimmed.substring(0, 1)
        if (first === "M" || first === "m") return trimmed
    }
    return undefined
}
