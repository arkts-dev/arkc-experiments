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

import { XmlElement } from "./element"
import { XmlSyntaxError } from "./errors"

const CHAR_TAB: int = 9
const CHAR_LF: int = 10
const CHAR_CR: int = 13
const CHAR_SPACE: int = 32
const CHAR_HASH: int = 35
const CHAR_DOUBLE_QUOTE: int = 34
const CHAR_AMPERSAND: int = 38
const CHAR_APOSTROPHE: int = 39
const CHAR_HYPHEN: int = 45
const CHAR_PERIOD: int = 46
const CHAR_SLASH: int = 47
const CHAR_DIGIT_ZERO: int = 48
const CHAR_DIGIT_NINE: int = 57
const CHAR_COLON: int = 58
const CHAR_SEMICOLON: int = 59
const CHAR_LT: int = 60
const CHAR_EQUALS: int = 61
const CHAR_GT: int = 62
const CHAR_UPPER_A: int = 65
const CHAR_UPPER_F: int = 70
const CHAR_UPPER_Z: int = 90
const CHAR_LBRACKET: int = 91
const CHAR_RBRACKET: int = 93
const CHAR_UNDERSCORE: int = 95
const CHAR_LOWER_A: int = 97
const CHAR_LOWER_F: int = 102
const CHAR_LOWER_X: int = 120
const CHAR_LOWER_Z: int = 122
const CHAR_BOM: int = 65279
const CHAR_MAX_CODE_POINT: int = 0x10FFFF

// Guards the recursive parseElement against stack exhaustion on adversarial
// deeply-nested input; real documents never approach this depth.
const MAX_DEPTH: int = 512

/**
 * Parses a well-formed XML document and returns its root element.
 *
 * The prolog (declaration, comments, processing instructions, DOCTYPE) is
 * skipped; DTD entity declaration is not performed — only the five predefined
 * entities and numeric character references are recognized. Whitespace-only
 * text runs are dropped; CDATA sections are kept verbatim.
 *
 * @throws XmlSyntaxError with line/column on malformed input.
 */
export function parseXml(text: string): XmlElement {
    const scanner = new XmlScanner(text)
    return scanner.parseDocument()
}

class XmlScanner {
    private readonly text: string
    private position: int = 0
    private line: int = 1
    private column: int = 1

    constructor(text: string) {
        this.text = text
    }

    parseDocument(): XmlElement {
        if (this.text.length > 0 && this.text.charCodeAt(0) === CHAR_BOM) {
            this.advance()
        }
        this.skipProlog()
        if (this.atEnd()) {
            throw this.error("unexpected end of input: no root element")
        }
        const root = this.parseElement(0)
        this.skipTrailingMisc()
        if (!this.atEnd()) {
            throw this.error("content is not allowed after the root element")
        }
        return root
    }

    private skipProlog(): void {
        while (!this.atEnd()) {
            this.skipWhitespace()
            if (this.atEnd()) {
                return
            }
            if (this.peek() !== CHAR_LT) {
                throw this.error("unexpected content before the root element")
            }
            if (this.matchAhead("<?")) {
                this.skipProcessingInstruction()
            } else if (this.matchAhead("<!--")) {
                this.skipComment()
            } else if (this.matchAhead("<!DOCTYPE")) {
                this.skipDoctype()
            } else {
                return
            }
        }
    }

    private skipTrailingMisc(): void {
        while (!this.atEnd()) {
            this.skipWhitespace()
            if (this.atEnd()) {
                return
            }
            if (this.matchAhead("<!--")) {
                this.skipComment()
            } else if (this.matchAhead("<?")) {
                this.skipProcessingInstruction()
            } else {
                throw this.error("content is not allowed after the root element")
            }
        }
    }

    private parseElement(depth: int): XmlElement {
        if (depth > MAX_DEPTH) {
            throw this.error("element nesting is too deep")
        }
        this.expect(CHAR_LT, "'<'")
        if (this.matchAhead("</")) {
            throw this.error("closing tag where an element was expected")
        }
        const name = this.parseName()
        const element = new XmlElement(name)
        let selfClosing = this.parseAttributes(name, element)
        if (selfClosing) {
            return element
        }
        this.parseContent(name, element, depth)
        return element
    }

    private parseAttributes(name: string, element: XmlElement): boolean {
        while (true) {
            this.skipWhitespace()
            if (this.atEnd()) {
                throw this.error(`unexpected end of input in element '${name}'`)
            }
            const code = this.peek()
            if (code === CHAR_GT) {
                this.advance()
                return false
            }
            if (code === CHAR_SLASH) {
                this.advance()
                this.expect(CHAR_GT, "'>'")
                return true
            }
            const attributeName = this.parseName()
            this.skipWhitespace()
            this.expect(CHAR_EQUALS, "'=' in attribute '${attributeName}'")
            this.skipWhitespace()
            const value = this.parseQuotedValue()
            if (element.attributes.has(attributeName)) {
                throw this.error(`duplicate attribute '${attributeName}' in element '${name}'`)
            }
            element.setAttribute(attributeName, value)
        }
    }

    private parseContent(name: string, element: XmlElement, depth: int): void {
        while (true) {
            if (this.atEnd()) {
                throw this.error(`unexpected end of input: element '${name}' is not closed`)
            }
            const code = this.peek()
            if (code === CHAR_LT) {
                if (this.matchAhead("</")) {
                    this.parseClosingTag(name)
                    return
                }
                if (this.matchAhead("<!--")) {
                    this.skipComment()
                    continue
                }
                if (this.matchAhead("<![CDATA[")) {
                    this.parseCdata(element)
                    continue
                }
                if (this.matchAhead("<?")) {
                    this.skipProcessingInstruction()
                    continue
                }
                if (this.matchAhead("<!")) {
                    throw this.error("declaration is not allowed inside element content")
                }
                const child = this.parseElement(depth + 1)
                element.appendElement(child)
                continue
            }
            if (code === CHAR_AMPERSAND) {
                element.appendText(this.decodeReference())
                continue
            }
            this.parseLiteralRun(element)
        }
    }

    private parseClosingTag(name: string): void {
        this.skipAhead(2)
        const closingName = this.parseName()
        this.skipWhitespace()
        this.expect(CHAR_GT, `'>' after closing tag '${closingName}'`)
        if (closingName !== name) {
            throw this.error(`mismatched closing tag: expected '</${name}>' but found '</${closingName}>'`)
        }
    }

    private parseLiteralRun(element: XmlElement): void {
        const start = this.position
        while (!this.atEnd()) {
            const code = this.peek()
            if (code === CHAR_LT || code === CHAR_AMPERSAND) {
                break
            }
            this.advance()
        }
        const run = this.text.substring(start, this.position)
        if (!isAllWhitespace(run)) {
            element.appendText(run)
        }
    }

    private parseCdata(element: XmlElement): void {
        this.skipAhead(9)
        const start = this.position
        while (!this.atEnd()) {
            if (this.matchAhead("]]>")) {
                element.appendText(this.text.substring(start, this.position))
                this.skipAhead(3)
                return
            }
            this.advance()
        }
        throw this.error("unterminated CDATA section")
    }

    private parseQuotedValue(): string {
        const quote = this.peek()
        if (quote !== CHAR_DOUBLE_QUOTE && quote !== CHAR_APOSTROPHE) {
            throw this.error("expected a quoted attribute value")
        }
        this.advance()
        const parts: Array<string> = []
        while (true) {
            if (this.atEnd()) {
                throw this.error("unterminated attribute value")
            }
            const code = this.peek()
            if (code === quote) {
                this.advance()
                return parts.join("")
            }
            if (code === CHAR_AMPERSAND) {
                parts.push(this.decodeReference())
                continue
            }
            if (code === CHAR_LT) {
                throw this.error("'<' is not allowed in an attribute value")
            }
            const start = this.position
            while (!this.atEnd()) {
                const inner = this.peek()
                if (inner === quote || inner === CHAR_AMPERSAND || inner === CHAR_LT) {
                    break
                }
                this.advance()
            }
            parts.push(this.text.substring(start, this.position))
        }
    }

    private parseName(): string {
        if (this.atEnd()) {
            throw this.error("expected a name but reached end of input")
        }
        const first = this.peek()
        if (!isNameStart(first)) {
            throw this.error(`invalid character '${this.text.substring(this.position, this.position + 1)}' in name`)
        }
        const start = this.position
        this.advance()
        while (!this.atEnd()) {
            if (!isNameChar(this.peek())) {
                break
            }
            this.advance()
        }
        return this.text.substring(start, this.position)
    }

    private decodeReference(): string {
        this.advance()
        if (this.atEnd()) {
            throw this.error("unterminated entity reference")
        }
        if (this.peek() === CHAR_HASH) {
            return this.decodeCharacterReference()
        }
        const start = this.position
        while (!this.atEnd()) {
            const code = this.peek()
            if (code === CHAR_SEMICOLON || code === CHAR_LT || isXmlWhitespace(code)) {
                break
            }
            this.advance()
        }
        if (this.atEnd() || this.peek() !== CHAR_SEMICOLON) {
            throw this.error("entity reference is missing ';'")
        }
        const name = this.text.substring(start, this.position)
        this.advance()
        if (name === "amp") {
            return "&"
        }
        if (name === "lt") {
            return "<"
        }
        if (name === "gt") {
            return ">"
        }
        if (name === "quot") {
            return "\""
        }
        if (name === "apos") {
            return "'"
        }
        // Only the predefined entities exist: DTD entity declaration is not
        // performed, so anything else has no defined replacement.
        throw this.error(`unknown entity '&${name};'`)
    }

    private decodeCharacterReference(): string {
        this.advance()
        let hex = false
        if (!this.atEnd()) {
            const code = this.peek()
            if (code === CHAR_LOWER_X) {
                hex = true
                this.advance()
            }
        }
        const start = this.position
        while (!this.atEnd() && isDigitInBase(this.peek(), hex)) {
            this.advance()
        }
        const digits = this.text.substring(start, this.position)
        if (digits.length === 0) {
            throw this.error("empty character reference")
        }
        if (this.atEnd() || this.peek() !== CHAR_SEMICOLON) {
            throw this.error("character reference is missing ';'")
        }
        this.advance()
        const code = parseInt(digits, hex ? 16 : 10)
        if (code < 1 || code > CHAR_MAX_CODE_POINT) {
            throw this.error(`invalid character reference '&#${hex ? "x" : ""}${digits};'`)
        }
        if (code > 0xFFFF) {
            const offset = code.toInt() - 0x10000
            const high = 0xD800 + (offset >> 10)
            const low = 0xDC00 + (offset & 0x3FF)
            return String.fromCharCode(high.toInt()) + String.fromCharCode(low.toInt())
        }
        return String.fromCharCode(code.toInt())
    }

    private skipComment(): void {
        this.skipAhead(4)
        while (!this.atEnd()) {
            if (this.matchAhead("-->")) {
                this.skipAhead(3)
                return
            }
            this.advance()
        }
        throw this.error("unterminated comment")
    }

    private skipProcessingInstruction(): void {
        this.skipAhead(2)
        while (!this.atEnd()) {
            if (this.matchAhead("?>")) {
                this.skipAhead(2)
                return
            }
            this.advance()
        }
        throw this.error("unterminated processing instruction")
    }

    private skipDoctype(): void {
        this.skipAhead(9)
        let bracketDepth: int = 0
        while (!this.atEnd()) {
            const code = this.peek()
            if (code === CHAR_LBRACKET) {
                bracketDepth++
            } else if (code === CHAR_RBRACKET) {
                bracketDepth--
            } else if (code === CHAR_GT && bracketDepth === 0) {
                this.advance()
                return
            }
            this.advance()
        }
        throw this.error("unterminated DOCTYPE declaration")
    }

    private skipWhitespace(): void {
        while (!this.atEnd() && isXmlWhitespace(this.peek())) {
            this.advance()
        }
    }

    private matchAhead(literal: string): boolean {
        if (this.position + literal.length > this.text.length) {
            return false
        }
        for (let i: int = 0; i < literal.length; i++) {
            if (this.text.charCodeAt(this.position + i) !== literal.charCodeAt(i)) {
                return false
            }
        }
        return true
    }

    private skipAhead(count: int): void {
        for (let i: int = 0; i < count; i++) {
            this.advance()
        }
    }

    private expect(code: int, what: string): void {
        if (this.atEnd()) {
            throw this.error(`expected ${what} but reached end of input`)
        }
        if (this.peek() !== code) {
            throw this.error(`expected ${what} but found '${this.text.substring(this.position, this.position + 1)}'`)
        }
        this.advance()
    }

    private peek(): int {
        return this.text.charCodeAt(this.position)
    }

    private advance(): int {
        const code = this.text.charCodeAt(this.position)
        this.position++
        if (code === CHAR_LF) {
            this.line++
            this.column = 1
        } else {
            this.column++
        }
        return code
    }

    private atEnd(): boolean {
        return this.position >= this.text.length
    }

    private error(message: string): XmlSyntaxError {
        return new XmlSyntaxError(message, this.line, this.column)
    }
}

function isXmlWhitespace(code: int): boolean {
    return code === CHAR_SPACE || code === CHAR_TAB || code === CHAR_LF || code === CHAR_CR
}

function isAllWhitespace(text: string): boolean {
    for (let i: int = 0; i < text.length; i++) {
        if (!isXmlWhitespace(text.charCodeAt(i))) {
            return false
        }
    }
    return true
}

function isNameStart(code: int): boolean {
    return (code >= CHAR_UPPER_A && code <= CHAR_UPPER_Z) ||
        (code >= CHAR_LOWER_A && code <= CHAR_LOWER_Z) ||
        code === CHAR_UNDERSCORE ||
        code === CHAR_COLON
}

function isNameChar(code: int): boolean {
    return isNameStart(code) ||
        (code >= CHAR_DIGIT_ZERO && code <= CHAR_DIGIT_NINE) ||
        code === CHAR_HYPHEN ||
        code === CHAR_PERIOD
}

function isDigitInBase(code: int, hex: boolean): boolean {
    if (code >= CHAR_DIGIT_ZERO && code <= CHAR_DIGIT_NINE) {
        return true
    }
    if (!hex) {
        return false
    }
    return (code >= CHAR_UPPER_A && code <= CHAR_UPPER_F) ||
        (code >= CHAR_LOWER_A && code <= CHAR_LOWER_F)
}
