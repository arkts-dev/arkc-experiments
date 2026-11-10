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

import { ExtensionError } from "./errors"

export enum TokenKind {
    Identifier,
    IntLiteral,
    LongLiteral,
    FloatLiteral,
    StringLiteral,
    Punctuation,
    End,
}

export class Token {
    kind: TokenKind = TokenKind.End
    text: string = ""
    /** Where the token starts in the source, and how long it is. */
    offset: int = 0
    length: int = 0
    intValue: int = 0
    longValue: long = 0
    floatValue: double = 0.0
    stringValue: string = ""
    line: int = 1
    column: int = 1
}

const CHAR_TAB = 9
const CHAR_LF = 10
const CHAR_CR = 13
const CHAR_SPACE = 32
const CHAR_QUOTE = 34
const CHAR_HASH = 35
const CHAR_SLASH = 47
const CHAR_ZERO = 48
const CHAR_NINE = 57
const CHAR_DOT = 46
const CHAR_UPPER_A = 65
const CHAR_UPPER_Z = 90
const CHAR_UNDERSCORE = 95
const CHAR_LOWER_A = 97
const CHAR_UPPER_L = 76
const CHAR_LOWER_L = 108
const CHAR_LOWER_Z = 122

/**
 * Single-pass scanner. It is small on purpose: every construct the parser can
 * see must be visible here, so a construct the lexer cannot spell is a construct
 * the language does not have.
 */
export class Lexer {
    private source: string
    private index: int = 0
    private line: int = 1
    private column: int = 1

    constructor(source: string) {
        this.source = source
    }

    static tokenize(source: string): Token[] {
        const lexer = new Lexer(source)
        const tokens: Token[] = []
        let token = lexer.next()
        while (token.kind !== TokenKind.End) {
            tokens.push(token)
            token = lexer.next()
        }
        tokens.push(token)
        return tokens
    }

    private atEnd(): boolean {
        return this.index >= this.source.length
    }

    private peek(offset: int = 0): int {
        const at = this.index + offset
        return at < this.source.length ? this.source.charCodeAt(at).toInt() : 0
    }

    private advance(): void {
        if (this.peek() === CHAR_LF) {
            this.line = this.line + 1
            this.column = 1
        } else {
            this.column = this.column + 1
        }
        this.index = this.index + 1
    }

    private make(kind: TokenKind, text: string, line: int, column: int): Token {
        const token = new Token()
        token.kind = kind
        token.text = text
        token.line = line
        token.column = column
        return token
    }

    /** A token, with the span it occupies in the source recorded on it. */
    private next(): Token {
        this.skipWhitespaceAndComments()
        const start = this.index
        const token = this.scanToken()
        token.offset = start
        token.length = this.index - start
        return token
    }

    private scanToken(): Token {
        const line = this.line
        const column = this.column
        if (this.atEnd()) {
            return this.make(TokenKind.End, "", line, column)
        }

        const code = this.peek()
        if (isDigit(code)) {
            return this.scanNumber(line, column)
        }
        if (isIdentifierStart(code)) {
            return this.scanIdentifier(line, column)
        }
        if (code === CHAR_QUOTE) {
            return this.scanString(line, column)
        }
        return this.scanPunctuation(line, column)
    }

    private skipWhitespaceAndComments(): void {
        while (!this.atEnd()) {
            const code = this.peek()
            if (code === CHAR_SPACE || code === CHAR_TAB || code === CHAR_LF || code === CHAR_CR) {
                this.advance()
                continue
            }
            if (code === CHAR_SLASH && this.peek(1) === CHAR_SLASH) {
                while (!this.atEnd() && this.peek() !== CHAR_LF) {
                    this.advance()
                }
                continue
            }
            // `#` is accepted as a comment too: a model that writes Python-ish
            // headers should still produce a readable error, not a syntax wall.
            if (code === CHAR_HASH) {
                while (!this.atEnd() && this.peek() !== CHAR_LF) {
                    this.advance()
                }
                continue
            }
            return
        }
    }

    private scanNumber(line: int, column: int): Token {
        let text = ""
        let whole: long = 0
        let isFloat = false
        while (!this.atEnd() && isDigit(this.peek())) {
            whole = whole * 10 + (this.peek() - CHAR_ZERO).toLong()
            text += String.fromCharCode(this.peek())
            this.advance()
        }
        if (!this.atEnd() && this.peek() === CHAR_DOT && isDigit(this.peek(1))) {
            isFloat = true
            text += "."
            this.advance()
            while (!this.atEnd() && isDigit(this.peek())) {
                text += String.fromCharCode(this.peek())
                this.advance()
            }
        }
        // A trailing `L` marks a 64-bit literal. Without it, a value past the
        // i32 range is an error the writer can fix rather than a silent wrap.
        const isLong = !isFloat && (this.peek() === CHAR_UPPER_L || this.peek() === CHAR_LOWER_L)
        if (isLong) {
            this.advance()
        }
        let kind = TokenKind.IntLiteral
        if (isFloat) {
            kind = TokenKind.FloatLiteral
        } else if (isLong) {
            kind = TokenKind.LongLiteral
        } else {
            // A value too large for i32 is a 64-bit literal, with or without the
            // suffix: DEAL has no suffix and its `int` is a long, so a front end
            // for it could not write a large constant otherwise.
            const i32Maximum: long = 2147483647
            const i32Minimum: long = -2147483647 - 1
            if (whole > i32Maximum || whole < i32Minimum) {
                kind = TokenKind.LongLiteral
            }
        }
        const token = this.make(kind, text, line, column)
        if (isFloat) {
            token.floatValue = Double.parseFloat(text)
        } else if (kind === TokenKind.LongLiteral) {
            token.longValue = whole
        } else {
            token.intValue = whole.toInt()
        }
        return token
    }

    private scanIdentifier(line: int, column: int): Token {
        let text = ""
        while (!this.atEnd() && isIdentifierPart(this.peek())) {
            text += String.fromCharCode(this.peek())
            this.advance()
        }
        return this.make(TokenKind.Identifier, text, line, column)
    }

    private scanString(line: int, column: int): Token {
        this.advance()   // opening quote
        let value = ""
        while (true) {
            if (this.atEnd()) {
                throw new ExtensionError("parse", "unterminated string literal", line, column)
            }
            const code = this.peek()
            if (code === CHAR_QUOTE) {
                this.advance()
                break
            }
            if (code === 92) {   // backslash
                this.advance()
                const escaped = this.peek()
                if (escaped === 110) value += "\n"
                else if (escaped === 116) value += "\t"
                else if (escaped === CHAR_QUOTE) value += "\""
                else if (escaped === 92) value += "\\"
                else throw new ExtensionError("parse", `unsupported escape \\${String.fromCharCode(escaped)}`, this.line, this.column)
                this.advance()
                continue
            }
            value += String.fromCharCode(code)
            this.advance()
        }
        const token = this.make(TokenKind.StringLiteral, value, line, column)
        token.stringValue = value
        return token
    }

    private scanPunctuation(line: int, column: int): Token {
        const code = this.peek()
        const nextCode = this.peek(1)
        // Longest match first: `->` must not lex as `-` then `>`.
        if (code === 45 && nextCode === 62) { return this.take(2, "->", line, column) }
        if (code === 60 && nextCode === 61) { return this.take(2, "<=", line, column) }
        if (code === 62 && nextCode === 61) { return this.take(2, ">=", line, column) }
        // `===` and `!==` are Deal's spelling; the parser reads them as `==`/`!=`.
        if (code === 61 && nextCode === 61 && this.peek(2) === 61) { return this.take(3, "===", line, column) }
        if (code === 33 && nextCode === 61 && this.peek(2) === 61) { return this.take(3, "!==", line, column) }
        if (code === 61 && nextCode === 61) { return this.take(2, "==", line, column) }
        if (code === 33 && nextCode === 61) { return this.take(2, "!=", line, column) }
        if (code === 38 && nextCode === 38) { return this.take(2, "&&", line, column) }
        if (code === 124 && nextCode === 124) { return this.take(2, "||", line, column) }
        for (const single of ["{", "}", "(", ")", "[", "]", ",", ":", ";", ".", "`", "=", "+", "-", "*", "/", "%", "<", ">", "!"]) {
            if (code === single.charCodeAt(0).toInt()) {
                return this.take(1, single, line, column)
            }
        }
        throw new ExtensionError("parse", `unexpected character '${String.fromCharCode(code)}'`, line, column)
    }

    private take(length: int, text: string, line: int, column: int): Token {
        for (let i = 0; i < length; i++) {
            this.advance()
        }
        return this.make(TokenKind.Punctuation, text, line, column)
    }
}

function isDigit(code: int): boolean {
    return code >= CHAR_ZERO && code <= CHAR_NINE
}

function isIdentifierStart(code: int): boolean {
    return (code >= CHAR_LOWER_A && code <= CHAR_LOWER_Z) || (code >= CHAR_UPPER_A && code <= CHAR_UPPER_Z) || code === CHAR_UNDERSCORE
}

function isIdentifierPart(code: int): boolean {
    return isIdentifierStart(code) || isDigit(code)
}
