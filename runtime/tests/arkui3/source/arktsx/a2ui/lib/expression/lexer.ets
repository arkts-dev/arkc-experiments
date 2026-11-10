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

/**
 * Lexical tokenizer for A2UI {{ }} expression language.
 */

export enum TokenType {
    // Literals
    NUMBER,
    STRING,
    TRUE,
    FALSE,
    NULL,
    IDENTIFIER,       // a-z, A-Z, 0-9, _, also $var names

    // Arithmetic
    PLUS,             // +
    MINUS,            // -
    STAR,             // *
    SLASH,            // /
    PERCENT,          // %

    // Logical
    AMPERSAND2,       // &&
    PIPE2,            // ||
    BANG,             // !

    // Comparison
    EQ2,              // ==
    BANG_EQ,          // !=
    LT,               // <
    GT,               // >
    LT_EQ,            // <=
    GT_EQ,            // >=

    // Ternary
    QUESTION,         // ?
    COLON,            // :

    // Delimiters
    DOT,              // .
    LBRACKET,         // [
    RBRACKET,         // ]
    LPAREN,           // (
    RPAREN,           // )
    COMMA,            // ,

    // Template literal
    BACKTICK_STRING,

    // Special
    EOF,
    ERROR,
}

export class Token {
    readonly type: TokenType
    readonly lexeme: string
    readonly value: number | string | boolean | undefined

    constructor(type: TokenType, lexeme: string = "", value?: number | string | boolean) {
        this.type = type
        this.lexeme = lexeme
        this.value = value
    }

    toString(): string {
        return `Token(${this.type}, "${this.lexeme}")`
    }
}

export class Lexer {
    private source: string
    private start: int = 0
    private current: int = 0
    private tokens: Token[] = []
    private errorMessage: string = ""

    constructor(source: string) {
        this.source = source
    }

    /** Tokenize the full source string. Returns tokens array. On error, returns [ERROR] token. */
    tokenize(): Token[] {
        this.tokens = []
        this.errorMessage = ""

        while (!this.isAtEnd()) {
            this.start = this.current
            const ch = this.advance()
            switch (ch) {
                case ' ':
                case '\t':
                case '\r':
                case '\n':
                    // Skip whitespace
                    break

                // Single-character operators
                case '+': this.addToken(TokenType.PLUS); break
                case '-': this.addToken(TokenType.MINUS); break
                case '*': this.addToken(TokenType.STAR); break
                case '/': this.addToken(TokenType.SLASH); break
                case '%': this.addToken(TokenType.PERCENT); break
                case '(': this.addToken(TokenType.LPAREN); break
                case ')': this.addToken(TokenType.RPAREN); break
                case '[': this.addToken(TokenType.LBRACKET); break
                case ']': this.addToken(TokenType.RBRACKET); break
                case ',': this.addToken(TokenType.COMMA); break
                case '.': this.addToken(TokenType.DOT); break
                case '?': this.addToken(TokenType.QUESTION); break
                case ':': this.addToken(TokenType.COLON); break

                // Bang != or !
                case '!':
                    if (this.match('=')) {
                        this.addToken(TokenType.BANG_EQ)
                    } else {
                        this.addToken(TokenType.BANG)
                    }
                    break

                // Equality == or =
                case '=':
                    if (this.match('=')) {
                        this.addToken(TokenType.EQ2)
                    } else {
                        this.errorMessage = "Unexpected '=' — did you mean '=='?"
                        return [new Token(TokenType.ERROR, this.errorMessage)]
                    }
                    break

                // < <=
                case '<':
                    this.addToken(this.match('=') ? TokenType.LT_EQ : TokenType.LT)
                    break

                // > >=
                case '>':
                    this.addToken(this.match('=') ? TokenType.GT_EQ : TokenType.GT)
                    break

                // & &&
                case '&':
                    if (this.match('&')) {
                        this.addToken(TokenType.AMPERSAND2)
                    } else {
                        this.errorMessage = "Unexpected '&' — did you mean '&&'?"
                        return [new Token(TokenType.ERROR, this.errorMessage)]
                    }
                    break

                // | ||
                case '|':
                    if (this.match('|')) {
                        this.addToken(TokenType.PIPE2)
                    } else {
                        this.errorMessage = "Unexpected '|' — did you mean '||'?"
                        return [new Token(TokenType.ERROR, this.errorMessage)]
                    }
                    break

                // String literal (single-quoted per spec)
                case '\'':
                    this.stringLiteral()
                    if (this.errorMessage !== "") {
                        return [new Token(TokenType.ERROR, this.errorMessage)]
                    }
                    break

                // Template literal (backtick-quoted)
                case '`':
                    this.templateLiteral()
                    if (this.errorMessage !== "") {
                        return [new Token(TokenType.ERROR, this.errorMessage)]
                    }
                    break

                default:
                    // Number
                    if (this.isDigit(ch)) {
                        this.numberLiteral()
                    } else if (this.isAlpha(ch) || ch === '$' || ch === '_') {
                        this.identifierOrKeyword()
                    } else {
                        this.errorMessage = `Unexpected character: '${ch}'`
                        return [new Token(TokenType.ERROR, this.errorMessage)]
                    }
                    break
            }
        }

        this.tokens.push(new Token(TokenType.EOF))
        return this.tokens
    }

    /** Maximum expression length */
    checkLength(limit: int): boolean {
        return this.source.length <= limit
    }

    getError(): string {
        return this.errorMessage
    }

    // --- Private helpers ---

    private isAtEnd(): boolean {
        return this.current >= this.source.length
    }

    private advance(): string {
        const ch = this.source[this.current]
        this.current++
        return ch
    }

    private peek(): string {
        if (this.isAtEnd()) return '\0'
        return this.source[this.current]
    }

    private peekNext(): string {
        if (this.current + 1 >= this.source.length) return '\0'
        return this.source[this.current + 1]
    }

    private match(expected: string): boolean {
        if (this.isAtEnd()) return false
        if (this.source[this.current] !== expected) return false
        this.current++
        return true
    }

    private addToken(type: TokenType, value?: number | string | boolean): void {
        const lexeme = this.source.substring(this.start, this.current)
        this.tokens.push(new Token(type, lexeme, value))
    }

    private isDigit(ch: string): boolean {
        return ch >= '0' && ch <= '9'
    }

    private isAlpha(ch: string): boolean {
        return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
    }

    private isAlphaNumeric(ch: string): boolean {
        return this.isAlpha(ch) || this.isDigit(ch) || ch === '_' || ch === '$'
    }

    private stringLiteral(): void {
        // Already consumed opening '
        // Build string value handling escape sequences: \\ ', \\ n, \\ t, \\\\
        let escaped = false
        const chars: string[] = []
        while (!this.isAtEnd()) {
            const ch = this.peek()
            if (escaped) {
                if (ch === 'n') { chars.push('\n') }
                else if (ch === 't') { chars.push('\t') }
                else if (ch === '\\') { chars.push('\\') }
                else if (ch === '\'') { chars.push('\'') }
                else { chars.push('\\'); chars.push(ch) }
                escaped = false
                this.advance()
                continue
            }
            if (ch === '\\') {
                escaped = true
                this.advance()
                continue
            }
            if (ch === '\'') break
            chars.push(ch)
            this.advance()
        }

        if (this.isAtEnd()) {
            this.errorMessage = "Unterminated string literal"
            return
        }

        // Consume closing '
        this.advance()

        const value = chars.join("")
        this.addToken(TokenType.STRING, value)
    }

    private numberLiteral(): void {
        while (this.isDigit(this.peek())) {
            this.advance()
        }

        // Look for fractional part
        let isFloat = false
        if (this.peek() === '.' && this.isDigit(this.peekNext())) {
            isFloat = true
            this.advance() // consume '.'
            while (this.isDigit(this.peek())) {
                this.advance()
            }
        }

        const numStr = this.source.substring(this.start, this.current)
        this.addToken(TokenType.NUMBER, Number.parseFloat(numStr))
    }

    private identifierOrKeyword(): void {
        while (this.isAlphaNumeric(this.peek())) {
            this.advance()
        }

        const text = this.source.substring(this.start, this.current)

        // Check for boolean keywords
        if (text === "true") {
            this.addToken(TokenType.TRUE, true)
        } else if (text === "false") {
            this.addToken(TokenType.FALSE, false)
        } else if (text === "null") {
            this.addToken(TokenType.NULL)
        } else {
            this.addToken(TokenType.IDENTIFIER, text)
        }
    }

    private templateLiteral(): void {
        // Already consumed opening backtick
        const parts: string[] = []
        while (!this.isAtEnd()) {
            const ch = this.peek()
            if (ch === '`') {
                this.advance()
                const value = parts.join("")
                this.addToken(TokenType.BACKTICK_STRING, value)
                return
            }
            if (ch === '$' && this.peekNext() === '{') {
                break
            }
            parts.push(ch)
            this.advance()
        }
        if (this.isAtEnd()) {
            this.errorMessage = "Unterminated template literal"
            return
        }
    }
}