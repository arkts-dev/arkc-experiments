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

import { DiagramModel, ClassRelation, ClassSpec, EndMarker } from "../model/diagram"
import { decodeLabel, readId } from "./lexer"
import { IconAssignment, applyClassIcons, parseIconLine, resolveIcon } from "./icon"

// Mermaid classDiagram: `class NAME { ... }` blocks (and `NAME : member` lines)
// plus relationship lines (`<|--`, `*--`, `o--`, `-->`, `..>`, `..|>`). Members
// are split from methods by the presence of `(`. The relationship marker sits on
// the `from` (left) end, matching mermaid's `Parent <|-- Child` reading.
class ClassOperator {
    token: string
    fromMark: EndMarker
    toMark: EndMarker
    dashed: boolean
    constructor(token: string, fromMark: EndMarker, toMark: EndMarker, dashed: boolean) {
        this.token = token
        this.fromMark = fromMark
        this.toMark = toMark
        this.dashed = dashed
    }
}

// Longest first so `<|--` wins over `--` and `..|>` over `..`. The triangle /
// diamond sits at the `from` end (mermaid's `Parent <|-- Child`); the open
// arrowhead of association/dependency points at the `to` end.
const CLASS_OPERATORS: ClassOperator[] = [
    new ClassOperator("<|--", EndMarker.HollowTriangle, EndMarker.None, false), // inheritance
    new ClassOperator("..|>", EndMarker.HollowTriangle, EndMarker.None, true),  // realization
    new ClassOperator("<|..", EndMarker.HollowTriangle, EndMarker.None, true),  // realization (reversed)
    new ClassOperator("*--", EndMarker.FilledDiamond, EndMarker.None, false),   // composition
    new ClassOperator("o--", EndMarker.HollowDiamond, EndMarker.None, false),   // aggregation
    new ClassOperator("-->", EndMarker.None, EndMarker.OpenArrow, false),       // association
    new ClassOperator("..>", EndMarker.None, EndMarker.OpenArrow, true),        // dependency
    new ClassOperator("--", EndMarker.None, EndMarker.None, false),             // link
    new ClassOperator("..", EndMarker.None, EndMarker.None, true),              // dashed link
]

export function parseClass(diagram: DiagramModel, lines: string[]): void {
    const classMap: Map<string, ClassSpec> = new Map<string, ClassSpec>()
    let current: ClassSpec | undefined = undefined
    let inBlock = false
    const iconAssignments: IconAssignment[] = []
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line.length === 0 || line.startsWith("%%")) continue
        if (line.startsWith("classDiagram")) continue
        if (line.startsWith("namespace ")) continue

        if (inBlock) {
            if (line === "}") {
                inBlock = false
                current = undefined
            } else if (current !== undefined) {
                addClassMember(current, line)
            }
            continue
        }

        if (line.startsWith("class ")) {
            const rest = line.substring(6).trim()
            if (rest.endsWith("{")) {
                const name = rest.substring(0, rest.length - 1).trim()
                current = ensureClass(classMap, name)
                inBlock = true
            } else if (rest.length > 0) {
                ensureClass(classMap, rest)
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

        const relation = parseClassRelation(line)
        if (relation !== undefined) {
            ensureClass(classMap, relation.from)
            ensureClass(classMap, relation.to)
            diagram.classRelations.push(relation)
            continue
        }

        // `NAME : member` form.
        const colon = line.indexOf(":")
        if (colon >= 0) {
            const name = line.substring(0, colon).trim()
            const member = line.substring(colon + 1).trim()
            if (isId(name) && member.length > 0) {
                addClassMember(ensureClass(classMap, name), member)
            }
        }
        // `<<interface>>` / `<<abstract>>` annotation lines are ignored.
    }

    for (const name of classMap.keys()) {
        diagram.classes.push(classMap.get(name)!)
    }
    applyClassIcons(diagram.classes, iconAssignments)
}

function isId(text: string): boolean {
    return text.length > 0 && readId(text, 0) === text.length
}

function ensureClass(classMap: Map<string, ClassSpec>, name: string): ClassSpec {
    const existing = classMap.get(name)
    if (existing !== undefined) return existing
    const spec: ClassSpec = { name: name, members: [], methods: [] }
    classMap.set(name, spec)
    return spec
}

function addClassMember(spec: ClassSpec, memberText: string): void {
    const text = memberText.trim()
    if (text.length === 0) return
    if (text.indexOf("(") >= 0) {
        spec.methods.push(text)
    } else {
        spec.members.push(text)
    }
}

function parseClassRelation(line: string): ClassRelation | undefined {
    let body = line
    let label = ""
    const colon = line.indexOf(":")
    if (colon >= 0) {
        body = line.substring(0, colon).trim()
        label = line.substring(colon + 1).trim()
    }
    for (let i = 0; i < CLASS_OPERATORS.length; i++) {
        const op = CLASS_OPERATORS[i]
        const index = body.indexOf(op.token)
        if (index < 0) continue
        const from = body.substring(0, index).trim()
        const to = body.substring(index + op.token.length).trim()
        if (from.length === 0 || to.length === 0) continue
        return { from: from, to: to, label: decodeLabel(label), fromMark: op.fromMark, toMark: op.toMark, dashed: op.dashed }
    }
    return undefined
}
