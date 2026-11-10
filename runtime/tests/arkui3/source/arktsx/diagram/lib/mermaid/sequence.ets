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

import { DiagramModel, EdgeKind, SequenceFrame, SequenceMessage } from "../model/diagram"
import { decodeLabel } from "./lexer"
import { IconAssignment, applyParticipantIcons, parseIconLine, resolveIcon } from "./icon"

interface SequenceArrow {
    index: int
    token: string
    kind: EdgeKind
    openHead: boolean
}

class SequenceArrowDef {
    token: string
    kind: EdgeKind
    openHead: boolean
    constructor(token: string, kind: EdgeKind, openHead: boolean) {
        this.token = token
        this.kind = kind
        this.openHead = openHead
    }
}

// Longest first so `-->>` wins over `-->` and `->>` over `->`.
const SEQUENCE_ARROWS: SequenceArrowDef[] = [
    new SequenceArrowDef("-->>", EdgeKind.DottedArrow, true),
    new SequenceArrowDef("->>", EdgeKind.SolidArrow, true),
    new SequenceArrowDef("--)", EdgeKind.DottedArrow, true),
    new SequenceArrowDef("-->", EdgeKind.DottedArrow, false),
    new SequenceArrowDef("->", EdgeKind.SolidLine, false),
    new SequenceArrowDef("-)", EdgeKind.SolidArrow, true),
]

function findSequenceArrow(text: string): SequenceArrow | undefined {
    let bestIndex = -1
    let bestToken = ""
    let bestKind = EdgeKind.SolidArrow
    let bestOpen = false
    let found = false
    for (let i = 0; i < SEQUENCE_ARROWS.length; i++) {
        const def = SEQUENCE_ARROWS[i]
        const position = text.indexOf(def.token)
        if (position < 0) continue
        if (!found || position < bestIndex || (position == bestIndex && def.token.length > bestToken.length)) {
            bestIndex = position
            bestToken = def.token
            bestKind = def.kind
            bestOpen = def.openHead
            found = true
        }
    }
    if (!found) return undefined
    return { index: bestIndex, token: bestToken, kind: bestKind, openHead: bestOpen }
}

interface MessageParseResult {
    message: SequenceMessage
    activateTarget: string
    deactivateSource: string
}

export function parseSequence(diagram: DiagramModel, lines: string[]): void {
    let lastFrom = ""
    let lastTo = ""
    const frameStack: SequenceFrame[] = []
    const activationStart: Map<string, int> = new Map<string, int>()
    const iconAssignments: IconAssignment[] = []
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line.length === 0 || line.startsWith("%%")) continue
        if (line.startsWith("sequenceDiagram")) continue
        if (line.startsWith("autonumber")) continue
        if (line.startsWith("icon ")) {
            const parsed = parseIconLine(line)
            if (parsed !== undefined) {
                const icon = resolveIcon(parsed.spec)
                if (icon !== undefined) iconAssignments.push({ ids: parsed.ids, icon: icon, color: parsed.color })
            }
            continue
        }
        if (line.startsWith("participant ") || line.startsWith("actor ")) {
            parseParticipant(line, diagram)
            continue
        }
        if (line.startsWith("Note ") || line.startsWith("note ")) {
            parseNote(line, diagram)
            continue
        }
        if (line.startsWith("activate") || line.startsWith("deactivate")) {
            const isDeactivate = line.startsWith("deactivate")
            const keyword = isDeactivate ? "deactivate" : "activate"
            const target = line.substring(keyword.length).trim()
            if (target.length > 0) {
                if (isDeactivate) {
                    closeActivation(diagram, activationStart, target, diagram.messages.length - 1)
                } else if (activationStart.get(target) === undefined) {
                    activationStart.set(target, diagram.messages.length)
                }
            }
            continue
        }
        const frame = parseFrameLine(line, diagram.messages.length)
        if (frame !== undefined) {
            if (frame.isEnd) {
                if (frameStack.length > 0) {
                    const top = frameStack[frameStack.length - 1]
                    frameStack.pop()
                    top.endMsg = diagram.messages.length - 1
                    if (top.endMsg >= top.startMsg) diagram.frames.push(top)
                }
            } else {
                frameStack.push({ kind: frame.kind, text: frame.text, startMsg: frame.startMsg, endMsg: -1 })
            }
            continue
        }
        const arrow = findSequenceArrow(line)
        if (arrow !== undefined) {
            const result = parseMessage(line, arrow, lastFrom, lastTo)
            if (result !== undefined) {
                diagram.messages.push(result.message)
                lastFrom = result.message.from
                lastTo = result.message.to
                const index = diagram.messages.length - 1
                if (result.activateTarget.length > 0 && activationStart.get(result.activateTarget) === undefined) {
                    activationStart.set(result.activateTarget, index)
                }
                if (result.deactivateSource.length > 0) {
                    closeActivation(diagram, activationStart, result.deactivateSource, index)
                }
            }
            continue
        }
        if (line.startsWith(":")) {
            // continuation message on the previous pair
            if (lastFrom.length > 0 && lastTo.length > 0) {
                diagram.messages.push({
                    from: lastFrom,
                    to: lastTo,
                    text: decodeLabel(line.substring(1).trim()),
                    kind: EdgeKind.SolidArrow,
                    openHead: true,
                })
            }
        }
    }
    // Activations still open at end-of-block span to the last message.
    for (const key of activationStart.keys()) {
        const start = activationStart.get(key)!
        if (diagram.messages.length - 1 >= start) {
            diagram.activations.push({ participant: key, startMsg: start, endMsg: diagram.messages.length - 1 })
        }
    }
    applyParticipantIcons(diagram.participants, iconAssignments)
}

interface FrameLine {
    kind: string
    text: string
    startMsg: int
    isEnd: boolean
}

// Frames: `loop X`, `alt X`, `opt X`, `par X`, `critical X`, `break X`,
// `rect <color>` open a region; `end` closes it; `else` is an ignored branch
// marker that does not change nesting.
function parseFrameLine(line: string, startMsg: int): FrameLine | undefined {
    if (line === "end" || line.startsWith("end ")) {
        return { kind: "", text: "", startMsg: startMsg, isEnd: true }
    }
    if (line.startsWith("else")) return undefined
    const kinds = ["loop", "alt", "opt", "par", "critical", "break", "rect"]
    for (let i = 0; i < kinds.length; i++) {
        const kind = kinds[i]
        if (line.startsWith(kind + " ")) {
            return { kind: kind, text: decodeLabel(line.substring(kind.length).trim()), startMsg: startMsg, isEnd: false }
        }
    }
    return undefined
}

function closeActivation(diagram: DiagramModel, activationStart: Map<string, int>, participant: string, endMsg: int): void {
    const start = activationStart.get(participant)
    if (start === undefined) return
    activationStart.delete(participant)
    if (endMsg >= start) {
        diagram.activations.push({ participant: participant, startMsg: start, endMsg: endMsg })
    }
}

function parseParticipant(line: string, diagram: DiagramModel): void {
    const space = line.indexOf(" ")
    if (space < 0) return
    const rest = line.substring(space).trim()
    const asIndex = rest.indexOf(" as ")
    let id = rest
    let label = rest
    if (asIndex >= 0) {
        id = rest.substring(0, asIndex).trim()
        label = rest.substring(asIndex + 4).trim()
    }
    if (id.length === 0) return
    diagram.participants.push({ id: id, label: decodeLabel(label) })
}

function parseMessage(line: string, arrow: SequenceArrow, lastFrom: string, lastTo: string): MessageParseResult | undefined {
    const leftRaw = line.substring(0, arrow.index).trim()
    let rightRaw = line.substring(arrow.index + arrow.token.length).trim()
    let text = ""
    const colon = rightRaw.indexOf(":")
    if (colon >= 0) {
        text = rightRaw.substring(colon + 1).trim()
        rightRaw = rightRaw.substring(0, colon).trim()
    }
    let from = leftRaw
    let to = rightRaw
    if (from.length === 0) from = lastFrom
    if (to.length === 0) to = lastTo
    // Activation suffixes are prefixes on the target side: `A->>+B` activates
    // the target, `B-->>-A` deactivates the source (the `-` rides on the right
    // of the arrow but names the source).
    let activateTarget = ""
    let deactivateSource = ""
    if (to.startsWith("+")) {
        to = to.substring(1).trim()
        activateTarget = to
    } else if (to.startsWith("-")) {
        to = to.substring(1).trim()
        deactivateSource = from
    }
    return {
        message: { from: from, to: to, text: decodeLabel(text), kind: arrow.kind, openHead: arrow.openHead },
        activateTarget: activateTarget,
        deactivateSource: deactivateSource,
    }
}

function parseNote(line: string, diagram: DiagramModel): void {
    const rest = line.substring(5).trim()
    let overLeft = ""
    let overRight = ""
    let text = ""
    if (rest.startsWith("over ")) {
        const body = rest.substring(5).trim()
        const colon = body.indexOf(":")
        const actorsPart = colon >= 0 ? body.substring(0, colon).trim() : body.trim()
        text = colon >= 0 ? body.substring(colon + 1).trim() : ""
        const actors = actorsPart.split(",")
        overLeft = actors[0].trim()
        overRight = actors.length > 1 ? actors[1].trim() : actors[0].trim()
    } else if (rest.startsWith("left of ") || rest.startsWith("right of ")) {
        const ofIndex = rest.indexOf("of ")
        const body = rest.substring(ofIndex + 3).trim()
        const colon = body.indexOf(":")
        const actor = colon >= 0 ? body.substring(0, colon).trim() : body.trim()
        text = colon >= 0 ? body.substring(colon + 1).trim() : ""
        overLeft = actor
        overRight = actor
    }
    if (overLeft.length > 0) {
        diagram.notes.push({ text: decodeLabel(text), overLeft: overLeft, overRight: overRight })
    }
}
