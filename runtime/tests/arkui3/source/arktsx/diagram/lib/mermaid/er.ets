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

import { DiagramModel, EndMarker, ErEntity, ErRelation } from "../model/diagram"
import { decodeLabel } from "./lexer"
import { IconAssignment, applyErIcons, parseIconLine, resolveIcon } from "./icon"

// Mermaid erDiagram: entity blocks (`NAME { ... }`) with attribute lines, and
// relationship lines `LEFT ||--o{ RIGHT : "label"`. Cardinality markers map to
// crow's-foot endpoint glyphs; `--` is identifying (solid), `..` non-identifying
// (dashed).
const ER_MARKERS: string[] = ["||", "|o", "o|", "}|", "|{", "}o", "o{"]

export function parseEr(diagram: DiagramModel, lines: string[]): void {
    let entityName = ""
    let inBlock = false
    const iconAssignments: IconAssignment[] = []
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line.length === 0 || line.startsWith("%%")) continue
        if (line.startsWith("erDiagram")) continue
        if (inBlock) {
            if (line === "}") {
                inBlock = false
                entityName = ""
            } else {
                const entity = findErEntity(diagram, entityName)
                if (entity !== undefined) entity.attributes.push(line)
            }
            continue
        }
        if (line.startsWith("icon ")) {
            const parsed = parseIconLine(line)
            if (parsed !== undefined) {
                const icon = resolveIcon(parsed.spec)
                if (icon !== undefined) iconAssignments.push({ ids: parsed.ids, icon: icon, color: parsed.color })
            }
            continue
        }
        // Relationship before entity block: a cardinality marker (`o{`) also
        // contains `{`, so the relationship must win over the brace scan.
        const relation = parseErRelation(line)
        if (relation !== undefined) {
            diagram.erRelations.push(relation)
            continue
        }
        const brace = line.indexOf("{")
        if (brace >= 0) {
            const name = line.substring(0, brace).trim()
            if (name.length > 0) {
                ensureErEntity(diagram, name)
                entityName = name
                inBlock = true
            }
        }
    }
    applyErIcons(diagram.erEntities, iconAssignments)
}

function ensureErEntity(diagram: DiagramModel, name: string): ErEntity {
    for (let i = 0; i < diagram.erEntities.length; i++) {
        if (diagram.erEntities[i].name === name) return diagram.erEntities[i]
    }
    const entity: ErEntity = { name: name, attributes: [] }
    diagram.erEntities.push(entity)
    return entity
}

function findErEntity(diagram: DiagramModel, name: string): ErEntity | undefined {
    for (let i = 0; i < diagram.erEntities.length; i++) {
        if (diagram.erEntities[i].name === name) return diagram.erEntities[i]
    }
    return undefined
}

interface ErRelationRaw {
    from: string
    to: string
    fromMark: EndMarker
    toMark: EndMarker
    fromCard: string
    toCard: string
    identifying: boolean
}

function parseErRelation(line: string): ErRelation | undefined {
    let body = line
    let label = ""
    const colon = line.indexOf(":")
    if (colon >= 0) {
        body = line.substring(0, colon).trim()
        label = line.substring(colon + 1).trim()
    }
    const raw = splitErBody(body)
    if (raw === undefined) return undefined
    return {
        from: raw.from,
        to: raw.to,
        label: decodeLabel(label),
        fromMark: raw.fromMark,
        toMark: raw.toMark,
        fromCard: raw.fromCard,
        toCard: raw.toCard,
        identifying: raw.identifying,
    }
}

function splitErBody(body: string): ErRelationRaw | undefined {
    const text = body.trim()
    // Marker (2) + dash (2) + marker (2) = a 6-char operator core.
    for (let i = 0; i <= text.length - 6; i++) {
        for (let m1 = 0; m1 < ER_MARKERS.length; m1++) {
            const marker1 = ER_MARKERS[m1]
            if (text.substring(i, i + 2) !== marker1) continue
            const dashStart = i + 2
            let identifying = false
            if (text.substring(dashStart, dashStart + 2) === "--") {
                identifying = true
            } else if (text.substring(dashStart, dashStart + 2) === "..") {
                identifying = false
            } else {
                continue
            }
            const m2Start = dashStart + 2
            for (let m2 = 0; m2 < ER_MARKERS.length; m2++) {
                const marker2 = ER_MARKERS[m2]
                if (text.substring(m2Start, m2Start + 2) !== marker2) continue
                const from = text.substring(0, i).trim()
                const to = text.substring(m2Start + 2).trim()
                if (from.length === 0 || to.length === 0) continue
                return {
                    from: from,
                    to: to,
                    fromMark: markerKind(marker1),
                    toMark: markerKind(marker2),
                    fromCard: cardLabel(marker1),
                    toCard: cardLabel(marker2),
                    identifying: identifying,
                }
            }
        }
    }
    return undefined
}

function markerKind(marker: string): EndMarker {
    if (marker === "||") return EndMarker.One
    if (marker === "|o" || marker === "o|") return EndMarker.ZeroOrOne
    if (marker === "}|" || marker === "|{") return EndMarker.OneOrMany
    return EndMarker.Many
}

function cardLabel(marker: string): string {
    if (marker === "||") return "1"
    if (marker === "|o" || marker === "o|") return "0..1"
    if (marker === "}|" || marker === "|{") return "1..*"
    return "0..*"
}
