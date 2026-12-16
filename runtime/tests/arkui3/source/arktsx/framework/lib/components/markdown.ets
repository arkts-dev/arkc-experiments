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

import { Runtime } from "arkruntime";

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    RepeatByArray,
    memoize,
} from 'arkui.incremental.runtime'
import { FontStyle } from 'arktsx.graphics'
import { Text } from './text'
import { TextFragment, ImageFragment } from './fragments'
import { Column } from '../layout/flow'
import { HorizontalAlignment } from '../layout/alignment'
import { Image } from './image'
import { Divider } from './divider'
import { Blockquote } from './blockquote'
import { Color } from '../graphics/color'
import { AmbientTheme } from '../theme'
import { SizePolicy } from '../layout/policy'
import { indents } from '../layout/indents'
import { Style } from './style'

/**
 * Style configuration for {@link Markdown} components.
 */
export interface MarkdownStyle extends Style {
    /** Vertical gap between blocks, in pixels. Default 6. */
    // @SuppressWarnings("optional-interface-property")
    contentGap?: int
    /** Color of heading text. Defaults to the theme's primary foreground. */
    // @SuppressWarnings("optional-interface-property")
    headingColor?: Color
    /** Color of inline code and fenced code text. Defaults to the theme's primary. */
    // @SuppressWarnings("optional-interface-property")
    codeColor?: Color
    /** Background of fenced code blocks. Defaults to the theme's surface color. */
    // @SuppressWarnings("optional-interface-property")
    codeBackgroundColor?: Color
    /** Font size of fenced code text, in pixels. Default 13. */
    // @SuppressWarnings("optional-interface-property")
    codeFontSize?: int
    /** Color of TypeScript keywords in highlighted code blocks. */
    // @SuppressWarnings("optional-interface-property")
    keywordColor?: Color
    /** Color of string literals in highlighted code blocks. */
    // @SuppressWarnings("optional-interface-property")
    stringColor?: Color
    /** Color of comments in highlighted code blocks. */
    // @SuppressWarnings("optional-interface-property")
    commentColor?: Color
    /** Color of numeric literals in highlighted code blocks. */
    // @SuppressWarnings("optional-interface-property")
    numberColor?: Color
    /** Size of inline images, in pixels. Default 20. */
    // @SuppressWarnings("optional-interface-property")
    imageSize?: int
    /** Maximum rendered width of a standalone (block) image. Unset fills the column width. */
    // @SuppressWarnings("optional-interface-property")
    blockImageMaxWidth?: int
    /** Maximum rendered height of a standalone (block) image. */
    // @SuppressWarnings("optional-interface-property")
    blockImageMaxHeight?: int
    /** Allow remote https:// images. Default false — markdown from an LLM is
        untrusted, and fetching a bare https:// URL is a tracking/SSRF vector. */
    // @SuppressWarnings("optional-interface-property")
    allowRemoteImages?: boolean
}

enum MarkdownBlockKind {
    Paragraph = 0,
    Heading = 1,
    Bullet = 2,
    Numbered = 3,
    Blockquote = 4,
    Code = 5,
    Rule = 6,
    Blank = 7,
    Image = 8,
}

enum InlineStyle {
    Plain = 0,
    Bold = 1,
    Italic = 2,
    Code = 3,
    Image = 4,
}

class MarkdownBlock {
    kind: MarkdownBlockKind = MarkdownBlockKind.Paragraph
    level: int = 1
    text: string = ""
    url: string = ""
    width: int = 0
    height: int = 0
    language: string = ""
}

class InlineSegment {
    style: InlineStyle = InlineStyle.Plain
    text: string = ""
    url: string = ""
    width: int = 0
    height: int = 0
}

class ImageRef {
    url: string = ""
    width: int = 0
    height: int = 0
}

export enum CodeTokenKind {
    Plain = 0,
    Keyword = 1,
    StringLiteral = 2,
    Comment = 3,
    NumberLiteral = 4,
}

export class CodeToken {
    kind: CodeTokenKind = CodeTokenKind.Plain
    text: string = ""
}

/** Renders Markdown (headings, lists, quotes, fenced code, images, inline formatting) as ArkUI components. */
@memo
export function Markdown(markdown: string, style?: MarkdownStyle): void {
    const blocks = memoize((): MarkdownBlock[] => parseBlocks(markdown, style?.allowRemoteImages ?? false))
    MarkdownContent(blocks, style)
}

@memo
function MarkdownContent(blocks: MarkdownBlock[], style: MarkdownStyle | undefined): void {
    Column({
        contentGap: (style?.contentGap ?? 6).toDouble(),
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Start,
    }) {
        RepeatByArray(blocks,
            (block: MarkdownBlock, index: int): int => blockKey(block, index),
            (block: MarkdownBlock, _: int): void => {
                MarkdownBlockView(block, style)
            })
    }
}

@memo
function MarkdownBlockView(block: MarkdownBlock, style: MarkdownStyle | undefined): void {
    if (block.kind === MarkdownBlockKind.Blank) {
        return
    }
    if (block.kind === MarkdownBlockKind.Rule) {
        Divider({})
        return
    }
    if (block.kind === MarkdownBlockKind.Heading) {
        Text(block.text, {
            fontSize: headingFontSize(block.level).toDouble(),
            fontStyle: FontStyle.BOLD,
            textColor: style?.headingColor ?? AmbientTheme().colors.foreground.level1,
            horizontalAlignment: HorizontalAlignment.Start,
        })
        return
    }
    if (block.kind === MarkdownBlockKind.Blockquote) {
        Blockquote(block.text)
        return
    }
    if (block.kind === MarkdownBlockKind.Image) {
        if (block.width > 0 && block.height > 0) {
            Image(block.url, {
                width: block.width.toDouble(),
                height: block.height.toDouble(),
            })
        } else {
            Image(block.url, {
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                maxWidth: style?.blockImageMaxWidth?.toDouble(),
                maxHeight: style?.blockImageMaxHeight?.toDouble(),
            })
        }
        return
    }
    if (block.kind === MarkdownBlockKind.Code) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentHorizontalAlignment: HorizontalAlignment.Start,
            backgroundColor: style?.codeBackgroundColor ?? AmbientTheme().colors.background.surface,
            padding: indents(8, 6),
        }) {
            if (isTypeScriptLanguage(block.language)) {
                TypeScriptCode(block.text, style)
            } else {
                Text(block.text, {
                    fontSize: style?.codeFontSize ?? 13,
                    textColor: style?.codeColor ?? AmbientTheme().colors.base.primary,
                    horizontalAlignment: HorizontalAlignment.Start,
                })
            }
        }
        return
    }
    if (block.kind === MarkdownBlockKind.Bullet) {
        InlineMarkdown(`•  ${block.text}`, style)
        return
    }
    InlineMarkdown(block.text, style)
}

@memo
function InlineMarkdown(text: string, style: MarkdownStyle | undefined): void {
    // Plain text keeps a single Text node, so screen readers and semantics
    // see the full string; only marked-up runs fragment into styled spans.
    if (!hasInlineMarkers(text)) {
        Text(text, { horizontalAlignment: HorizontalAlignment.Start })
        return
    }
    const segments = memoize((): InlineSegment[] => parseInline(text, style?.allowRemoteImages ?? false))
    InlineSegments(segments, style)
}

@memo
function InlineSegments(segments: InlineSegment[], style: MarkdownStyle | undefined): void {
    Text("", { horizontalAlignment: HorizontalAlignment.Start }) {
        RepeatByArray(segments,
            (segment: InlineSegment, index: int): int => segmentKey(segment, index),
            (segment: InlineSegment, _: int): void => {
                InlineSegmentView(segment, style)
            })
    }
}

function hasInlineMarkers(text: string): boolean {
    return text.indexOf("**") >= 0 || text.indexOf("*") >= 0
        || text.indexOf("`") >= 0 || text.indexOf("![") >= 0
}

@memo
function InlineSegmentView(segment: InlineSegment, style: MarkdownStyle | undefined): void {
    if (segment.style === InlineStyle.Bold) {
        TextFragment(segment.text, { fontStyle: FontStyle.BOLD })
    } else if (segment.style === InlineStyle.Italic) {
        TextFragment(segment.text, { fontStyle: FontStyle.ITALIC })
    } else if (segment.style === InlineStyle.Code) {
        TextFragment(segment.text, { color: style?.codeColor ?? AmbientTheme().colors.base.primary })
    } else if (segment.style === InlineStyle.Image) {
        ImageFragment(segment.url, {
            width: (segment.width > 0 ? segment.width : (style?.imageSize ?? 20)).toDouble(),
            height: (segment.height > 0 ? segment.height : (style?.imageSize ?? 20)).toDouble(),
        })
    } else {
        TextFragment(segment.text)
    }
}

/** Splits tokenized code into per-line token arrays (a newline ends the current line). */
function splitTokensByLine(tokens: CodeToken[]): CodeToken[][] {
    const lines: CodeToken[][] = []
    let current: CodeToken[] = []
    for (const token of tokens) {
        const parts = token.text.split("\n")
        for (let i = 0; i < parts.length; i++) {
            const part = parts[i]
            if (part.length > 0) {
                const t = new CodeToken()
                t.kind = token.kind
                t.text = part
                current.push(t)
            }
            if (i < parts.length - 1) {
                lines.push(current)
                current = []
            }
        }
    }
    if (current.length > 0) {
        lines.push(current)
    }
    return lines
}

/** Renders TypeScript source with syntax highlighting (keywords, strings, comments, numbers). */
@memo
export function TypeScriptCode(code: string, style?: MarkdownStyle): void {
    const tokens = memoize((): CodeToken[] => tokenizeTypeScript(code))
    const plainColor = AmbientTheme().colors.foreground.level1
    CodeTokens(tokens, style, plainColor)
}

@memo
function CodeTokens(tokens: CodeToken[], style: MarkdownStyle | undefined, plainColor: Color): void {
    // One Text per line: a single Text with dozens of fragments (including the
    // newline-carrying plain runs) under-measures and clips the block, so split
    // the token stream on newlines and stack one Text per line instead.
    const lines = memoize((): CodeToken[][] => splitTokensByLine(tokens))
    CodeLines(lines, style, plainColor)
}

@memo
function CodeLines(lines: CodeToken[][], style: MarkdownStyle | undefined, plainColor: Color): void {
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
        RepeatByArray(lines,
            (_line: CodeToken[], index: int): int => index,
            (line: CodeToken[], _: int): void => {
                CodeLine(line, style, plainColor)
            })
    }
}

@memo
function CodeLine(line: CodeToken[], style: MarkdownStyle | undefined, plainColor: Color): void {
    Text("", { horizontalAlignment: HorizontalAlignment.Start }) {
        RepeatByArray(line,
            codeTokenKey,
            (token: CodeToken, _: int): void => {
                CodeTokenView(token, style, plainColor)
            })
    }
}

@memo
function CodeTokenView(token: CodeToken, style: MarkdownStyle | undefined, plainColor: Color): void {
    TextFragment(token.text, { color: codeTokenColor(token, style, plainColor), fontSize: style?.codeFontSize ?? 13 })
}

function isTypeScriptLanguage(language: string): boolean {
    // An unlabelled code block has no language to normalize. This also avoids
    // the runtime empty-string case-conversion fast path, which writes beyond
    // its allocation on amd64.
    if (language.length === 0) return false
    const normalized = language.toLowerCase()
    return normalized === "ts" || normalized === "typescript" || normalized === "tsx"
}

const KEYWORD_COLOR: Color = Color.rgb(166, 38, 164)
const STRING_COLOR: Color = Color.rgb(80, 161, 79)
const COMMENT_COLOR: Color = Color.rgb(160, 161, 167)
const NUMBER_COLOR: Color = Color.rgb(152, 104, 1)

function codeTokenColor(token: CodeToken, style: MarkdownStyle | undefined, plainColor: Color): Color {
    if (token.kind === CodeTokenKind.Keyword) {
        return style?.keywordColor ?? KEYWORD_COLOR
    }
    if (token.kind === CodeTokenKind.StringLiteral) {
        return style?.stringColor ?? STRING_COLOR
    }
    if (token.kind === CodeTokenKind.Comment) {
        return style?.commentColor ?? COMMENT_COLOR
    }
    if (token.kind === CodeTokenKind.NumberLiteral) {
        return style?.numberColor ?? NUMBER_COLOR
    }
    return plainColor
}

const TS_KEYWORDS: string[] = [
    "any", "as", "async", "await", "boolean", "break", "case", "catch", "class", "const",
    "continue", "default", "delete", "do", "else", "enum", "export", "extends", "false",
    "finally", "for", "from", "function", "if", "implements", "import", "in", "instanceof",
    "interface", "keyof", "let", "new", "null", "number", "of", "private", "protected",
    "public", "readonly", "return", "static", "string", "super", "switch", "this", "throw",
    "true", "try", "type", "typeof", "undefined", "var", "void", "while", "yield",
]

export function tokenizeTypeScript(code: string): CodeToken[] {
    const tokens: CodeToken[] = []
    let i = 0
    const len = code.length
    while (i < len) {
        const ch = code.substring(i, i + 1)
        if (ch === "/" && i + 1 < len && code.substring(i + 1, i + 2) === "/") {
            const newline = code.indexOf("\n", i + 2)
            const stop = newline < 0 ? len : newline
            appendCodeToken(tokens, code.substring(i, stop), CodeTokenKind.Comment)
            i = stop
            continue
        }
        if (ch === "/" && i + 1 < len && code.substring(i + 1, i + 2) === "*") {
            const close = code.indexOf("*/", i + 2)
            if (close >= 0) {
                appendCodeToken(tokens, code.substring(i, close + 2), CodeTokenKind.Comment)
                i = close + 2
            } else {
                appendCodeToken(tokens, code.substring(i), CodeTokenKind.Comment)
                i = len
            }
            continue
        }
        if (ch === "'" || ch === "\"" || ch === "`") {
            const close = code.indexOf(ch, i + 1)
            if (close >= 0) {
                appendCodeToken(tokens, code.substring(i, close + 1), CodeTokenKind.StringLiteral)
                i = close + 1
            } else {
                appendCodeToken(tokens, code.substring(i), CodeTokenKind.StringLiteral)
                i = len
            }
            continue
        }
        if (isDigit(ch)) {
            let j = i + 1
            while (j < len && isNumberPart(code.substring(j, j + 1))) {
                j++
            }
            appendCodeToken(tokens, code.substring(i, j), CodeTokenKind.NumberLiteral)
            i = j
            continue
        }
        if (isIdentifierStart(ch)) {
            let j = i + 1
            while (j < len && isIdentifierPart(code.substring(j, j + 1))) {
                j++
            }
            const word = code.substring(i, j)
            appendCodeToken(tokens, word, isTypeScriptKeyword(word) ? CodeTokenKind.Keyword : CodeTokenKind.Plain)
            i = j
            continue
        }
        // Plain character — coalesce a run of consecutive non-special chars so a
        // code block renders one TextFragment per run, not one per character.
        let plainEnd = i + 1
        while (plainEnd < len && isPlainRunChar(code.substring(plainEnd, plainEnd + 1))) {
            plainEnd++
        }
        appendCodeToken(tokens, code.substring(i, plainEnd), CodeTokenKind.Plain)
        i = plainEnd
    }
    return tokens
}

function isPlainRunChar(ch: string): boolean {
    return ch !== "/" && ch !== "'" && ch !== "\"" && ch !== "`"
        && !isDigit(ch) && !isIdentifierStart(ch)
}

function appendCodeToken(tokens: CodeToken[], text: string, kind: CodeTokenKind): void {
    if (text.length === 0) {
        return
    }
    const token = new CodeToken()
    token.text = text
    token.kind = kind
    tokens.push(token)
}

function isTypeScriptKeyword(word: string): boolean {
    return TS_KEYWORDS.indexOf(word) >= 0
}

function isIdentifierStart(ch: string): boolean {
    return isLetter(ch) || ch === "_" || ch === "$"
}

function isIdentifierPart(ch: string): boolean {
    return isLetter(ch) || isDigit(ch) || ch === "_" || ch === "$"
}

function isNumberPart(ch: string): boolean {
    return isDigit(ch) || ch === "." || ch === "_"
}

function isLetter(ch: string): boolean {
    const code = ch.charCodeAt(0).toInt()
    return (code >= 65 && code <= 90) || (code >= 97 && code <= 122)
}

function parseBlocks(markdown: string, allowRemote: boolean): MarkdownBlock[] {
    const lines = markdown.split("\n")
    const blocks: MarkdownBlock[] = []
    let inFence = false
    let fenceLines: string[] = []
    let fenceLanguage = ""
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i]
        const trimmed = line.trim()
        if (trimmed.startsWith("```")) {
            if (inFence) {
                inFence = false
                blocks.push(codeBlock(fenceLines, fenceLanguage))
                fenceLines = []
            } else {
                inFence = true
                fenceLines = []
                fenceLanguage = trimmed.substring(3).trim()
            }
            continue
        }
        if (inFence) {
            fenceLines.push(line)
            continue
        }
        blocks.push(classifyLine(line, trimmed, allowRemote))
    }
    if (inFence) {
        blocks.push(codeBlock(fenceLines, fenceLanguage))
    }
    return blocks
}

function codeBlock(lines: string[], language: string): MarkdownBlock {
    const block = new MarkdownBlock()
    block.kind = MarkdownBlockKind.Code
    block.text = lines.join("\n")
    block.language = language
    return block
}

function classifyLine(line: string, trimmed: string, allowRemote: boolean): MarkdownBlock {
    const block = new MarkdownBlock()
    if (trimmed.length === 0) {
        block.kind = MarkdownBlockKind.Blank
        return block
    }
    const level = headingLevel(trimmed)
    if (level > 0) {
        block.kind = MarkdownBlockKind.Heading
        block.level = level
        block.text = trimmed.substring(level).trim()
        return block
    }
    if (isHorizontalRule(trimmed)) {
        block.kind = MarkdownBlockKind.Rule
        return block
    }
    if (trimmed.startsWith("> ")) {
        block.kind = MarkdownBlockKind.Blockquote
        block.text = trimmed.substring(2)
        return block
    }
    if (tryStandaloneImage(trimmed, block, allowRemote)) {
        return block
    }
    if (trimmed.startsWith("- ") || trimmed.startsWith("* ") || trimmed.startsWith("+ ")) {
        block.kind = MarkdownBlockKind.Bullet
        block.text = trimmed.substring(2)
        return block
    }
    if (isNumberedPrefix(trimmed)) {
        block.kind = MarkdownBlockKind.Numbered
        block.text = trimmed
        return block
    }
    block.kind = MarkdownBlockKind.Paragraph
    block.text = line
    return block
}

function headingLevel(line: string): int {
    let level = 0
    while (level < 6 && level < line.length && line.substring(level, level + 1) === "#") {
        level++
    }
    if (level === 0 || level >= line.length || line.substring(level, level + 1) !== " ") {
        return 0
    }
    return level
}

function isHorizontalRule(line: string): boolean {
    let marker = ""
    let count = 0
    for (let i = 0; i < line.length; i++) {
        const ch = line.substring(i, i + 1)
        if (ch === " " || ch === "\t") {
            continue
        }
        if (marker === "") {
            marker = ch
        } else if (ch !== marker) {
            return false
        }
        count++
    }
    return count >= 3 && (marker === "-" || marker === "*" || marker === "_")
}

function isNumberedPrefix(line: string): boolean {
    let i = 0
    while (i < line.length && isDigit(line.substring(i, i + 1))) {
        i++
    }
    return i > 0 && i + 1 < line.length && line.substring(i, i + 1) === "." && line.substring(i + 1, i + 2) === " "
}

function isDigit(ch: string): boolean {
    return ch === "0" || ch === "1" || ch === "2" || ch === "3" || ch === "4"
        || ch === "5" || ch === "6" || ch === "7" || ch === "8" || ch === "9"
}

function tryStandaloneImage(line: string, block: MarkdownBlock, allowRemote: boolean): boolean {
    if (!line.startsWith("![")) {
        return false
    }
    const bracket = line.indexOf("](")
    if (bracket < 0 || !line.endsWith(")")) {
        return false
    }
    const ref = parseImageRef(line.substring(bracket + 2, line.length - 1), allowRemote)
    if (ref.url.length === 0) {
        return false
    }
    block.kind = MarkdownBlockKind.Image
    block.text = line.substring(2, bracket)
    block.url = ref.url
    block.width = ref.width
    block.height = ref.height
    return true
}

function parseImageRef(source: string, allowRemote: boolean): ImageRef {
    const ref = new ImageRef()
    if (source.startsWith("<svg")) {
        ref.url = source
        return ref
    }
    const space = source.indexOf(" ")
    if (space < 0) {
        ref.url = source.trim()
        if (!isSafeImageUrl(ref.url, allowRemote)) {
            ref.url = ""
        }
        return ref
    }
    ref.url = source.substring(0, space).trim()
    const title = source.substring(space + 1).trim()
    if (title.length >= 2 && title.startsWith("\"") && title.endsWith("\"")) {
        parseImageSize(title.substring(1, title.length - 1), ref)
    }
    if (!isSafeImageUrl(ref.url, allowRemote)) {
        ref.url = ""
    }
    return ref
}

// LLM-generated markdown is untrusted: only asset://, an opted-in remote https://,
// or a scheme-less relative path (resolved to asset:// by DataLoader, which also
// blocks ".." traversal) is fetched. Absolute filesystem paths and any colon-
// bearing scheme — including single-colon forms like javascript:, data:, file:,
// http: — are rejected outright.
function isSafeImageUrl(url: string, allowRemote: boolean): boolean {
    if (url.startsWith("asset://")) {
        return true
    }
    if (allowRemote && url.startsWith("https://")) {
        return true
    }
    return url.indexOf(":") < 0 && !url.startsWith("/") && !url.startsWith("\\")
}

function parseImageSize(spec: string, ref: ImageRef): void {
    const separator = spec.indexOf("x")
    if (separator < 0) {
        const size = parseDimension(spec)
        if (size > 0) {
            ref.width = size
            ref.height = size
        }
        return
    }
    const width = parseDimension(spec.substring(0, separator))
    const height = parseDimension(spec.substring(separator + 1))
    if (width > 0 && height > 0) {
        ref.width = width
        ref.height = height
    }
}

function parseDimension(value: string): int {
    if (value.length === 0) {
        return 0
    }
    let result: int = 0
    for (let i = 0; i < value.length; i++) {
        const ch = value.substring(i, i + 1)
        if (!isDigit(ch)) {
            return 0
        }
        result = result * 10 + digitValue(ch)
    }
    return result
}

function digitValue(ch: string): int {
    if (ch === "0") return 0
    if (ch === "1") return 1
    if (ch === "2") return 2
    if (ch === "3") return 3
    if (ch === "4") return 4
    if (ch === "5") return 5
    if (ch === "6") return 6
    if (ch === "7") return 7
    if (ch === "8") return 8
    return 9
}

function parseInline(text: string, allowRemote: boolean): InlineSegment[] {
    const segments: InlineSegment[] = []
    const len = text.length
    let i = 0
    let plainStart = 0
    while (i < len) {
        const rest = text.substring(i)
        if (rest.startsWith("![")) {
            const bracket = text.indexOf("](", i + 2)
            if (bracket >= 0) {
                const closeParen = text.indexOf(")", bracket + 2)
                if (closeParen >= 0) {
                    appendPlain(segments, text, plainStart, i)
                    appendImage(segments, text.substring(bracket + 2, closeParen), text.substring(i + 2, bracket), allowRemote)
                    i = closeParen + 1
                    plainStart = i
                    continue
                }
            }
        } else if (rest.startsWith("**")) {
            const close = text.indexOf("**", i + 2)
            if (close >= 0) {
                appendPlain(segments, text, plainStart, i)
                appendSegment(segments, text.substring(i + 2, close), InlineStyle.Bold)
                i = close + 2
                plainStart = i
                continue
            }
        } else if (rest.startsWith("`")) {
            const close = text.indexOf("`", i + 1)
            if (close >= 0) {
                appendPlain(segments, text, plainStart, i)
                appendSegment(segments, text.substring(i + 1, close), InlineStyle.Code)
                i = close + 1
                plainStart = i
                continue
            }
        } else if (rest.startsWith("*")) {
            const close = text.indexOf("*", i + 1)
            if (close >= 0) {
                appendPlain(segments, text, plainStart, i)
                appendSegment(segments, text.substring(i + 1, close), InlineStyle.Italic)
                i = close + 1
                plainStart = i
                continue
            }
        }
        i++
    }
    appendPlain(segments, text, plainStart, len)
    return segments
}

function appendPlain(segments: InlineSegment[], text: string, start: int, end: int): void {
    if (end > start) {
        appendSegment(segments, text.substring(start, end), InlineStyle.Plain)
    }
}

function appendImage(segments: InlineSegment[], source: string, alt: string, allowRemote: boolean): void {
    const ref = parseImageRef(source, allowRemote)
    if (ref.url.length === 0) {
        return
    }
    const segment = new InlineSegment()
    segment.style = InlineStyle.Image
    segment.text = alt
    segment.url = ref.url
    segment.width = ref.width
    segment.height = ref.height
    segments.push(segment)
}

function appendSegment(segments: InlineSegment[], text: string, style: InlineStyle): void {
    if (text.length === 0) {
        return
    }
    const segment = new InlineSegment()
    segment.text = text
    segment.style = style
    segments.push(segment)
}

function headingFontSize(level: int): int {
    if (level === 1) {
        return 22
    }
    if (level === 2) {
        return 18
    }
    if (level === 3) {
        return 16
    }
    return 14
}

function blockKey(_block: MarkdownBlock, index: int): int {
    // Positional key: two identical adjacent blocks (common in LLM output) would
    // otherwise collide on a content-only hash and one would be dropped.
    return index
}

function segmentKey(_segment: InlineSegment, index: int): int {
    // Positional key (like blockKey): segments are re-parsed into a fresh array
    // whenever the markdown changes, and index is already unique — hashing the
    // full text/url per segment was pure per-render allocation.
    return index
}

function codeTokenKey(token: CodeToken, index: int): int {
    // Content-based key, unlike blockKey/segmentKey: a code line's tokens grow in
    // place as the LLM streams (a positional index reuses the @memo CodeTokenView
    // at that slot and freezes its trailing tokens, clipping the tail of a line).
    // Hash the token so a changed token re-keys and re-renders; xor the index to
    // keep adjacent identical tokens (e.g. two spaces) distinct.
    return Runtime.getHashCodeByValue(token).toInt() ^ index
}
