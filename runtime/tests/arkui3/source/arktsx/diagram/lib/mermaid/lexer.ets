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

import { EdgeKind, NodeShape } from "../model/diagram"

export interface ArrowToken {
    index: int
    token: string
    kind: EdgeKind
}

export interface NodeDecl {
    id: string
    label: string
    shape: NodeShape
}

class ArrowDef {
    token: string
    kind: EdgeKind
    constructor(token: string, kind: EdgeKind) {
        this.token = token
        this.kind = kind
    }
}

// Longest first so `--->` wins over `-->`/`---` at the same index. The
// bidirectional `<-->`/`<-->` tokens must precede `-->`/`---` in length so a
// `<-->` line is not mistaken for `-->` with a stray `<` glued to the source.
const ARROWS: ArrowDef[] = [
    new ArrowDef("-.->", EdgeKind.DottedArrow),
    new ArrowDef("-.-", EdgeKind.DottedLine),
    new ArrowDef("--->", EdgeKind.ThickArrow),
    new ArrowDef("==>", EdgeKind.ThickArrow),
    new ArrowDef("===", EdgeKind.ThickLine),
    new ArrowDef("--o", EdgeKind.CircleArrow),
    new ArrowDef("--x", EdgeKind.CrossArrow),
    new ArrowDef("<--->", EdgeKind.BidirectionalLine),
    new ArrowDef("<-->", EdgeKind.BidirectionalArrow),
    new ArrowDef("-->", EdgeKind.SolidArrow),
    new ArrowDef("---", EdgeKind.SolidLine),
]

export function findArrow(text: string, fromIndex: int): ArrowToken | undefined {
    let bestIndex = -1
    let bestToken = ""
    let bestKind = EdgeKind.SolidArrow
    let found = false
    for (let i = 0; i < ARROWS.length; i++) {
        const def = ARROWS[i]
        const position = text.indexOf(def.token, fromIndex)
        if (position < 0) continue
        if (!found || position < bestIndex || (position == bestIndex && def.token.length > bestToken.length)) {
            bestIndex = position
            bestToken = def.token
            bestKind = def.kind
            found = true
        }
    }
    if (!found) return undefined
    return { index: bestIndex, token: bestToken, kind: bestKind }
}

function replaceAll(text: string, find: string, replacement: string): string {
    return text.split(find).join(replacement)
}

function stripHtmlTags(text: string): string {
    const segments: string[] = []
    let start = 0
    let index = 0
    while (index < text.length) {
        if (text.substring(index, index + 1) === "<") {
            const close = text.indexOf(">", index)
            if (close < 0) break
            segments.push(text.substring(start, index))
            index = close + 1
            start = index
        } else {
            index++
        }
    }
    segments.push(text.substring(start))
    return segments.join("")
}

// Decode a Mermaid label: HTML entities, `<br/>` line breaks, then drop any
// remaining inline markup tags.
export function decodeLabel(raw: string): string {
    let label = raw.trim()
    label = replaceAll(label, "#quot;", "\"")
    label = replaceAll(label, "#35;", "#")
    label = replaceAll(label, "#39;", "'")
    label = replaceAll(label, "&lt;", "<")
    label = replaceAll(label, "&gt;", ">")
    label = replaceAll(label, "&amp;", "&")
    label = replaceAll(label, "<br/>", "\n")
    label = replaceAll(label, "<br />", "\n")
    label = replaceAll(label, "<br>", "\n")
    label = stripHtmlTags(label)
    label = label.trim()
    if (label.length >= 2 && label.substring(0, 1) === "\"" && label.substring(label.length - 1) === "\"") {
        label = label.substring(1, label.length - 1)
    }
    return label
}

const ID_CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-"

function isIdChar(character: string): boolean {
    return character.length === 1 && ID_CHARS.indexOf(character) >= 0
}

export function readId(text: string, start: int): int {
    let index = start
    while (index < text.length && isIdChar(text.substring(index, index + 1))) index++
    return index
}

export function splitNodeList(text: string): string[] {
    return splitTopLevel(text, "&")
}

export function splitCommaList(text: string): string[] {
    return splitTopLevel(text, ",")
}

// Split on a separator only at delimiter depth zero, so a `&` or `,` inside a
// node label (`A["x & y"]`, `B{"c, d"}`) is not mistaken for a node separator.
function splitTopLevel(text: string, separator: string): string[] {
    const result: string[] = []
    const stack: string[] = []
    let current = ""
    let i = 0
    while (i < text.length) {
        const c = text.substring(i, i + 1)
        if (c === "[" || c === "{" || c === "(") {
            stack.push(c)
            current += c
        } else if (c === "]") {
            if (stack.length > 0 && stack[stack.length - 1] === "[") stack.pop()
            current += c
        } else if (c === "}") {
            if (stack.length > 0 && stack[stack.length - 1] === "{") stack.pop()
            current += c
        } else if (c === ")") {
            if (stack.length > 0 && stack[stack.length - 1] === "(") stack.pop()
            current += c
        } else if (c === "\"") {
            if (stack.length > 0 && stack[stack.length - 1] === "\"") {
                stack.pop()
            } else {
                stack.push("\"")
            }
            current += c
        } else if (c === separator && stack.length === 0) {
            const part = current.trim()
            if (part.length > 0) result.push(part)
            current = ""
        } else {
            current += c
        }
        i++
    }
    const tail = current.trim()
    if (tail.length > 0) result.push(tail)
    return result
}

// Parse `id`, `id[label]`, `id(label)`, `id{...}`, `id[[...]]`, etc. Returns
// undefined when the trimmed line is not a node declaration.
export function parseNodeDecl(line: string): NodeDecl | undefined {
    const trimmed = line.trim()
    if (trimmed.length === 0) return undefined
    const end = readId(trimmed, 0)
    if (end === 0) return undefined
    const id = trimmed.substring(0, end)
    const rest = trimmed.substring(end).trim()
    if (rest.length === 0) {
        return { id: id, label: id, shape: NodeShape.Rectangle }
    }
    const first = rest.substring(0, 1)
    const second = rest.substring(1, 2)

    if (first === "[") {
        if (second === "[") return finishNode(id, rest, "[[", "]]", NodeShape.Subroutine)
        if (second === "(") return finishNode(id, rest, "[(", ")]", NodeShape.Cylinder)
        if (second === "/") return finishTrapezoid(id, rest, "/", NodeShape.Parallelogram, NodeShape.Trapezoid)
        if (second === "\\") return finishTrapezoid(id, rest, "\\", NodeShape.ParallelogramAlt, NodeShape.Trapezoid)
        return finishNode(id, rest, "[", "]", NodeShape.Rectangle)
    }
    if (first === "(") {
        if (second === "(") return finishNode(id, rest, "((", "))", NodeShape.Circle)
        if (second === "[") return finishNode(id, rest, "([", "])", NodeShape.Stadium)
        return finishNode(id, rest, "(", ")", NodeShape.Rounded)
    }
    if (first === "{") {
        return finishNode(id, rest, "{", "}", NodeShape.Diamond)
    }
    if (first === ">") {
        return finishNode(id, rest, ">", "]", NodeShape.Flag)
    }
    return undefined
}

function finishNode(id: string, rest: string, open: string, close: string, shape: NodeShape): NodeDecl | undefined {
    const body = rest.substring(open.length)
    // A quoted label may contain the closing bracket (`A["a[]b"]`), so match the
    // closing quote first and take the terminator that follows it.
    if (body.length > 0 && (body.startsWith("\"") || body.startsWith("'"))) {
        const quote = body.substring(0, 1)
        const quoteEnd = findClosingQuote(body, quote)
        if (quoteEnd < 0) return undefined
        if (body.substring(quoteEnd + 1, quoteEnd + 1 + close.length) !== close) return undefined
        return { id: id, label: decodeLabel(body.substring(1, quoteEnd)), shape: shape }
    }
    const closeIndex = rest.indexOf(close)
    if (closeIndex < 0) return undefined
    return { id: id, label: decodeLabel(rest.substring(open.length, closeIndex)), shape: shape }
}

// Index of the closing quote matching the opening quote at position 0, skipping
// backslash-escaped quotes; -1 when the label is unterminated.
function findClosingQuote(body: string, quote: string): int {
    let index = 1
    while (index < body.length) {
        if (body.substring(index, index + 1) === "\\") {
            index += 2
            continue
        }
        if (body.substring(index, index + 1) === quote) return index
        index++
    }
    return -1
}

// `[/x/]` `[/x\]` `[\x\]` `[\x/]` — shape depends on the closing slant.
function finishTrapezoid(id: string, rest: string, openSlant: string, sameShape: NodeShape, altShape: NodeShape): NodeDecl | undefined {
    const closeIndex = rest.indexOf("]")
    if (closeIndex < 2) return undefined
    const before = rest.substring(closeIndex - 1, closeIndex)
    const raw = rest.substring(2, closeIndex - 1)
    const shape = (before === openSlant) ? sameShape : altShape
    return { id: id, label: decodeLabel(raw), shape: shape }
}

const HEX_DIGITS = "0123456789abcdefABCDEF"

function hexDigit(character: string): int {
    if (character.length !== 1) return 0
    const position = HEX_DIGITS.indexOf(character)
    if (position < 0) return 0
    if (position < 16) return position
    return position - 6
}

export function parseHexColor(text: string): int {
    let hex = text.trim()
    if (hex.startsWith("#")) hex = hex.substring(1)
    if (hex.length === 3) {
        const red = hexDigit(hex.substring(0, 1)) * 17
        const green = hexDigit(hex.substring(1, 2)) * 17
        const blue = hexDigit(hex.substring(2, 3)) * 17
        return packArgb(255, red, green, blue)
    }
    if (hex.length !== 6 && hex.length !== 8) return 0
    let index = 0
    let alpha = 255
    if (hex.length === 8) {
        alpha = hexDigit(hex.substring(0, 1)) * 16 + hexDigit(hex.substring(1, 2))
        index = 2
    }
    const red = hexDigit(hex.substring(index, index + 1)) * 16 + hexDigit(hex.substring(index + 1, index + 2))
    const green = hexDigit(hex.substring(index + 2, index + 3)) * 16 + hexDigit(hex.substring(index + 3, index + 4))
    const blue = hexDigit(hex.substring(index + 4, index + 5)) * 16 + hexDigit(hex.substring(index + 5, index + 6))
    return packArgb(alpha, red, green, blue)
}

function packArgb(alpha: int, red: int, green: int, blue: int): int {
    return ((alpha & 0xFF) << 24) | ((red & 0xFF) << 16) | ((green & 0xFF) << 8) | (blue & 0xFF)
}
