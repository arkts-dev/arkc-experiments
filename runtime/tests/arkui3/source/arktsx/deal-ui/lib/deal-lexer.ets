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

// The DEAL lexer, from the language's own lexical grammar (spec v1.2).
//
// Written against the spec rather than adapted from another language's scanner,
// because the token sets differ where it matters: DEAL has `**` and no `==`, both
// quote styles, `$` in identifiers, `?` and `|`, `!==` rather than `!=`, and
// *compiler directives* — comments that carry meaning (`// @jsonable`).
//
// Templates are lexed in two modes. Inside backticks the scanner emits the text
// of the literal and the `${` that opens a hole, then lexes the hole as ordinary
// tokens until its `}` returns to the template. That is what lets a template hold
// a real expression — parsed by the same parser, with real positions — instead of
// a string that some other parser has to be called back into.

import { DealCode, DealDiagnostic } from "./deal-diagnostics"

export enum DealTokenKind {
    Identifier,
    IntLiteral,
    NumberLiteral,
    StringLiteral,
    /** The opening backtick. */
    TemplateStart,
    /** The text between holes (and up to the closing backtick). */
    TemplateText,
    /** `${` — after it, ordinary tokens. */
    TemplateHoleStart,
    /** The `}` that closes a hole; the scanner returns to template mode. */
    TemplateHoleEnd,
    /** The closing backtick. */
    TemplateEnd,

    // --- keywords: every one the spec lists, and in the spec's order ---------
    //
    // Each keyword is a kind of its own rather than an `Identifier` whose text
    // happens to match, so the parser dispatches on the token instead of
    // comparing strings, and so "is this a keyword?" is a range check. The block
    // is contiguous on purpose: [isKeywordKind] relies on it, and so does the
    // scanner's lookup table.
    Let,
    Class,
    Function,
    Async,
    Await,
    Return,
    If,
    Else,
    While,
    For,
    Break,
    Continue,
    Null,
    True,
    False,
    Import,
    Export,
    From,
    Delete,
    Has,
    Try,
    Catch,
    Throw,
    Of,

    // --- operators (the spec's `Operator` production) ------------------------
    Plus,
    Minus,
    Star,
    Slash,
    Percent,
    StarStar,
    EqStrict,
    NeqStrict,
    /** `==`, which DEAL does not have: lexed so the parser can say what it is. */
    EqEq,
    /** `!=`, likewise. */
    Neq,
    Lt,
    Lte,
    Gt,
    Gte,
    AndAnd,
    OrOr,
    Pipe,
    Bang,
    Assign,
    Arrow,
    Dot,

    // --- punctuators (the spec's `Punctuator` production) --------------------
    LBrace,
    RBrace,
    LParen,
    RParen,
    LBracket,
    RBracket,
    Colon,
    Semicolon,
    Comma,
    Question,

    // --- trivia that is still a token ----------------------------------------
    //
    // Comments are whitespace to the grammar, but they are *lexemes*, and a tool
    // that wants them — a formatter, a doc reader, a repair loop looking at what
    // the writer meant — wants them with their positions. So the scanner makes
    // them tokens like any other, and `DealTokens.of` separates them from the
    // sequence the parser walks: they are recorded, never parsed.
    //
    // They sit after the punctuators so that [isKeywordKind] and [isSymbolKind]
    // stay range checks over their own blocks.
    LineComment,
    BlockComment,

    End,
}

export class DealToken {
    kind: DealTokenKind = DealTokenKind.End
    text: string = ""
    intValue: long = 0
    numberValue: double = 0.0
    stringValue: string = ""
    line: int = 1
    column: int = 1
    /** Where a multi-line token — a block comment — ended. */
    endLine: int = 1
    offset: int = 0
    length: int = 0
}

/**
 * The directive names, longest first. `DirectiveName` is a fixed set, and it is
 * matched as a **prefix**: `// @deal-version1.2` is the `deal-version` directive
 * with `1.2` for its argument, and `// @jsonablex` is `jsonable` with an argument
 * it may not have — which is how the reference reads them, and what its corpus
 * pins. The `ui-*` names are the deal-ui front end's own annotations, which the
 * reference lexer also recognizes, so a `.deal` file carrying one parses.
 */
export const DIRECTIVE_NAMES: string[] = [
    "ui-effect-policy", "ui-effect-failure", "deal-version", "ui-effect",
    "ui-root", "ui-update", "c-pointer", "extern-c", "c-struct", "jsonable",
]

/**
 * The keyword list, verbatim from the spec's `Keyword` production — one array of
 * spellings and one of kinds, so the set and the lookup cannot drift apart.
 */
export const KEYWORD_NAMES: string[] = [
    "let", "class", "function", "async", "await", "return", "if", "else",
    "while", "for", "break", "continue",
    "null", "true", "false",
    "import", "export", "from", "delete", "has",
    "try", "catch", "throw", "of",
]

export const KEYWORD_KINDS: DealTokenKind[] = [
    DealTokenKind.Let, DealTokenKind.Class, DealTokenKind.Function, DealTokenKind.Async,
    DealTokenKind.Await, DealTokenKind.Return, DealTokenKind.If, DealTokenKind.Else,
    DealTokenKind.While, DealTokenKind.For, DealTokenKind.Break, DealTokenKind.Continue,
    DealTokenKind.Null, DealTokenKind.True, DealTokenKind.False,
    DealTokenKind.Import, DealTokenKind.Export, DealTokenKind.From, DealTokenKind.Delete,
    DealTokenKind.Has, DealTokenKind.Try, DealTokenKind.Catch, DealTokenKind.Throw,
    DealTokenKind.Of,
]

const KEYWORD_TABLE: Map<string, DealTokenKind> = keywordTable()

function keywordTable(): Map<string, DealTokenKind> {
    const table = new Map<string, DealTokenKind>()
    for (let i = 0; i < KEYWORD_NAMES.length; i++) {
        table.set(KEYWORD_NAMES[i], KEYWORD_KINDS[i])
    }
    return table
}

/** The kind a word has as a keyword, or `undefined` when it is an identifier. */
export function keywordKind(word: string): DealTokenKind | undefined {
    return KEYWORD_TABLE.get(word)
}

/**
 * Whether a kind is one of the keywords. True by a range check, which is why the
 * keyword block in [DealTokenKind] is contiguous — the same trick token tables
 * are usually built for.
 */
export function isKeywordKind(kind: DealTokenKind): boolean {
    const code = kind.valueOf()
    return code >= DealTokenKind.Let.valueOf() && code <= DealTokenKind.Of.valueOf()
}

/** Whether a kind is an operator or a punctuator. */
export function isSymbolKind(kind: DealTokenKind): boolean {
    const code = kind.valueOf()
    return code >= DealTokenKind.Plus.valueOf() && code <= DealTokenKind.Question.valueOf()
}

const CHAR_TAB = 9
const CHAR_LF = 10
const CHAR_CR = 13
const CHAR_SPACE = 32
const CHAR_BANG = 33
const CHAR_QUOTE = 34
const CHAR_HASH = 35
const CHAR_BACKSLASH = 92
const CHAR_DOLLAR = 36
const CHAR_SINGLE = 39
const CHAR_STAR = 42
const CHAR_PLUS = 43
const CHAR_MINUS = 45
const CHAR_DOT = 46
const CHAR_SLASH = 47
const CHAR_ZERO = 48
const CHAR_NINE = 57
const CHAR_LT = 60
const CHAR_EQ = 61
const CHAR_GT = 62
const CHAR_UPPER_A = 65
const CHAR_UPPER_Z = 90
const CHAR_BACKTICK = 96
const CHAR_UNDERSCORE = 95
const CHAR_LOWER_A = 97
const CHAR_LOWER_Z = 122
const CHAR_PIPE = 124
const CHAR_AMP = 38
const CHAR_PERCENT = 37
const CHAR_LBRACE = 123
const CHAR_RBRACE = 125
const CHAR_LPAREN = 40
const CHAR_RPAREN = 41
const CHAR_LBRACKET = 91
const CHAR_RBRACKET = 93
const CHAR_COMMA = 44
const CHAR_COLON = 58
const CHAR_SEMI = 59
const CHAR_QUESTION = 63
const CHAR_AT = 64

class Scanner {
    private readonly source: string
    private index: int = 0
    private line: int = 1
    private column: int = 1
    /** How many tokens have been produced, for a directive's placement. */
    private emitted: int = 0
    /** True while lexing the text of a template literal. */
    private inTemplate: boolean = false
    /** How many holes are open, so a `}` knows whether it closes one. */
    private holes: int = 0

    constructor(source: string) {
        this.source = source
    }

    static scan(source: string): DealToken[] {
        return new Scanner(source).run()
    }

    run(): DealToken[] {
        const tokens: DealToken[] = []
        while (true) {
            const token = this.next()
            tokens.push(token)
            if (token.kind !== DealTokenKind.LineComment && token.kind !== DealTokenKind.BlockComment) {
                this.emitted = this.emitted + 1
            }
            if (token.kind === DealTokenKind.End) {
                return tokens
            }
        }
    }

    private atEnd(): boolean {
        return this.index >= this.source.length
    }

    private peek(offset: int = 0): int {
        const at = this.index + offset
        return at < this.source.length ? this.source.charCodeAt(at).toInt() : 0
    }

    /**
     * One character forward, counting lines. A line terminator is LF, CRLF or a
     * lone CR (the spec admits all three), and CRLF counts once rather than
     * twice — which is what [afterCR] is for.
     */
    private advance(): void {
        const code = this.peek()
        if (code === CHAR_CR) {
            this.line = this.line + 1
            this.column = 1
            this.afterCR = true
        } else if (code === CHAR_LF) {
            if (!this.afterCR) {
                this.line = this.line + 1
            }
            this.column = 1
            this.afterCR = false
        } else {
            this.column = this.column + 1
            this.afterCR = false
        }
        this.index = this.index + 1
    }

    /** Whether the character just consumed was a CR, so a following LF is its pair. */
    private afterCR: boolean = false

    private make(kind: DealTokenKind, text: string, start: int, line: int, column: int): DealToken {
        const token = new DealToken()
        token.kind = kind
        token.text = text
        token.line = line
        token.column = column
        token.endLine = line
        token.offset = start
        token.length = this.index - start
        return token
    }

    /**
     * A lexical fault, as the spec wants it reported: with its code. The *file* is
     * not known here — a scanner reads a source, not a module — so it is left
     * empty and `DealParser.read` attributes the diagnostic to the module it was
     * asked to read (see `DealDiagnostic.inFile`).
     */
    private error(code: DealCode, message: string, line: int, column: int, span: int = 1): never {
        throw new DealDiagnostic(code, message, "", line, column, span)
    }

    private next(): DealToken {
        if (this.inTemplate) {
            // Inside a template the text *is* the token: there is no trivia to
            // skip, and skipping it would eat the literal's spaces.
            return this.templatePart(this.index, this.line, this.column)
        }
        this.skipTrivia()
        // Inside a template hole the tokens are an *expression*, and there a
        // backtick is a backtick: an escape before it is how a nested template is
        // written inside a hole (the language's own conformance suite does it), so
        // the backslash is dropped here and the backtick opens or closes a
        // template normally. Outside a hole `\`` stays an escape for the character
        // itself, which is what the spec's escape table says.
        if (this.holes > 0 && this.peek() === CHAR_BACKSLASH && this.peek(1) === CHAR_BACKTICK) {
            this.advance()
        }
        // Taken after the trivia: a token's position is where the token starts,
        // not where the whitespace or the comment before it started.
        const start = this.index
        const line = this.line
        const column = this.column
        if (this.atEnd()) {
            return this.make(DealTokenKind.End, "", start, line, column)
        }
        const code = this.peek()
        if (code === CHAR_SLASH && this.peek(1) === CHAR_SLASH) {
            return this.lineComment(start, line, column)
        }
        if (code === CHAR_SLASH && this.peek(1) === CHAR_STAR) {
            return this.blockComment(start, line, column)
        }
        if (isDigit(code) || (code === CHAR_DOT && isDigit(this.peek(1)))) {
            return this.scanNumber(start, line, column)
        }
        if (isIdentifierStart(code)) {
            return this.identifier(start, line, column)
        }
        if (code === CHAR_QUOTE || code === CHAR_SINGLE) {
            return this.scanString(code, start, line, column)
        }
        if (code === CHAR_BACKTICK) {
            this.advance()
            this.inTemplate = true
            return this.make(DealTokenKind.TemplateStart, "`", start, line, column)
        }
        return this.operatorOrPunctuator(start, line, column)
    }

    /** Whitespace, and comments — with directives kept. */
    private skipTrivia(): void {
        while (!this.atEnd()) {
            const code = this.peek()
            if (code === CHAR_SPACE || code === CHAR_TAB || code === CHAR_LF || code === CHAR_CR) {
                this.advance()
                continue
            }
            return
        }
    }

    /**
     * A `//` comment, up to but not including its line terminator. `text` is what
     * was written after the `//`, verbatim — so `//` + `text` is the source again,
     * which is what makes the token usable for anything that has to write it back.
     * A `// @name args` one is *also* a compiler directive, and is recorded as one.
     */
    private lineComment(start: int, line: int, column: int): DealToken {
        this.advance()
        this.advance()
        const contentStart = this.index
        while (!this.atEnd() && this.peek() !== CHAR_LF && this.peek() !== CHAR_CR) {
            this.advance()
        }
        const text = this.source.substring(contentStart, this.index)
        const token = this.make(DealTokenKind.LineComment, text, start, line, column)
        this.recordDirective(text, line, column)
        return token
    }

    /** Whether this comment is a compiler directive, and if so, which. */
    private recordDirective(whole: string, line: int, column: int): void {
        let at = 0
        while (at < whole.length && (whole.charCodeAt(at).toInt() === CHAR_SPACE || whole.charCodeAt(at).toInt() === CHAR_TAB)) {
            at = at + 1
        }
        if (at >= whole.length || whole.charCodeAt(at).toInt() !== CHAR_AT) {
            return
        }
        at = at + 1
        // A recognized name matches as a prefix, longest first; anything else is
        // the maximal `[A-Za-z][A-Za-z0-9-]*` run, left for the parser to refuse
        // (the scanner does not decide what a directive *means*).
        const rest = whole.substring(at, whole.length)
        let name = ""
        for (const candidate of DIRECTIVE_NAMES) {
            if (rest.startsWith(candidate)) {
                name = candidate
                break
            }
        }
        if (name.length === 0) {
            while (at < whole.length) {
                const c = whole.substring(at, at + 1)
                if (!isNameCharacter(c)) break
                name += c
                at = at + 1
            }
        } else {
            at = at + name.length
        }
        const argument = whole.substring(at, whole.length).trim()
        this.directives.push(new DealDirective(name, argument, line, column, this.emitted > 0))
    }

    /**
     * `/* … *​/`, which does not nest: the first `*​/` ends it, and running out of file
     * first is a fault rather than a comment that swallowed the rest. `text` is what
     * lies between the delimiters, verbatim — newlines and all.
     */
    private blockComment(start: int, line: int, column: int): DealToken {
        this.advance()
        this.advance()
        const contentStart = this.index
        while (!this.atEnd()) {
            if (this.peek() === CHAR_STAR && this.peek(1) === CHAR_SLASH) {
                const text = this.source.substring(contentStart, this.index)
                const endLine = this.line
                this.advance()
                this.advance()
                const token = this.make(DealTokenKind.BlockComment, text, start, line, column)
                token.endLine = endLine
                return token
            }
            this.advance()
        }
        this.error(DealCode.E1004, "unterminated block comment — a '*/' is missing", line, column)
    }

    private scanNumber(start: int, line: int, column: int): DealToken {
        let text = ""
        let isNumber = false
        let whole: long = 0
        while (!this.atEnd() && isDigit(this.peek())) {
            // Accumulated rather than parsed: a 64-bit literal must not go through
            // a double on the way in.
            whole = whole * 10 + (this.peek() - CHAR_ZERO).toLong()
            text += String.fromCharCode(this.peek())
            this.advance()
        }
        // `[0-9]* '.' [0-9]+` — a dot only belongs to the number when a digit
        // follows, which is what keeps `1.foo` an int and a field access.
        if (this.peek() === CHAR_DOT && isDigit(this.peek(1))) {
            isNumber = true
            text += "."
            this.advance()
            while (!this.atEnd() && isDigit(this.peek())) {
                text += String.fromCharCode(this.peek())
                this.advance()
            }
        }
        if (this.peek() === 101 || this.peek() === 69) {   // e / E
            isNumber = true
            text += "e"
            this.advance()
            if (this.peek() === CHAR_PLUS || this.peek() === CHAR_MINUS) {
                text += String.fromCharCode(this.peek())
                this.advance()
            }
            while (!this.atEnd() && isDigit(this.peek())) {
                text += String.fromCharCode(this.peek())
                this.advance()
            }
        }
        const token = this.make(isNumber ? DealTokenKind.NumberLiteral : DealTokenKind.IntLiteral,
            text, start, line, column)
        if (isNumber) {
            token.numberValue = Double.parseFloat(text)
        } else {
            token.intValue = whole
        }
        return token
    }

    private identifier(start: int, line: int, column: int): DealToken {
        let text = ""
        while (!this.atEnd() && isIdentifierPart(this.peek())) {
            text += String.fromCharCode(this.peek())
            this.advance()
        }
        const keyword = keywordKind(text)
        return this.make(keyword === undefined ? DealTokenKind.Identifier : keyword, text, start, line, column)
    }

    /** Both quote styles, and only the five escapes the spec defines. */
    private scanString(quote: int, start: int, line: int, column: int): DealToken {
        this.advance()
        let value = ""
        while (true) {
            if (this.atEnd() || this.peek() === CHAR_LF || this.peek() === CHAR_CR) {
                this.error(DealCode.E1003, "unterminated string literal — a quote is missing before the end of the line", line, column)
            }
            const code = this.peek()
            if (code === quote) {
                this.advance()
                break
            }
            if (code === CHAR_BACKSLASH) {
                this.advance()
                const escaped = this.peek()
                if (escaped === 110) value += "\n"
                else if (escaped === 116) value += "\t"
                else if (escaped === CHAR_BACKSLASH) value += "\\"
                else if (escaped === CHAR_QUOTE) value += "\""
                else if (escaped === CHAR_SINGLE) value += "'"
                else this.error(DealCode.E1003, `unsupported escape \\${String.fromCharCode(escaped)}`, this.line, this.column)
                this.advance()
                continue
            }
            value += String.fromCharCode(code)
            this.advance()
        }
        const token = this.make(DealTokenKind.StringLiteral, value, start, line, column)
        token.stringValue = value
        return token
    }

    /** Inside a template: its text, or the `${` that opens a hole, or the end. */
    private templatePart(start: int, line: int, column: int): DealToken {
        let text = ""
        while (!this.atEnd()) {
            const code = this.peek()
            if (code === CHAR_BACKTICK) {
                if (text.length > 0) {
                    return this.make(DealTokenKind.TemplateText, text, start, line, column)
                }
                this.advance()
                this.inTemplate = false
                return this.make(DealTokenKind.TemplateEnd, "`", start, line, column)
            }
            if (code === CHAR_DOLLAR && this.peek(1) === CHAR_LBRACE) {
                if (text.length > 0) {
                    return this.make(DealTokenKind.TemplateText, text, start, line, column)
                }
                this.advance()
                this.advance()
                this.inTemplate = false
                this.holes = this.holes + 1
                return this.make(DealTokenKind.TemplateHoleStart, "${", start, line, column)
            }
            // The closing half of the same convention: an escaped backtick inside
            // a hole ends the nested template it opened, rather than becoming text.
            if (code === CHAR_BACKSLASH && this.peek(1) === CHAR_BACKTICK && this.holes > 0) {
                if (text.length > 0) {
                    return this.make(DealTokenKind.TemplateText, text, start, line, column)
                }
                this.advance()
                this.advance()
                this.inTemplate = false
                return this.make(DealTokenKind.TemplateEnd, "`", start, line, column)
            }
            if (code === CHAR_BACKSLASH) {
                this.advance()
                const escaped = this.peek()
                if (escaped === 110) text += "\n"
                else if (escaped === 116) text += "\t"
                else if (escaped === 92) text += "\\"
                else if (escaped === CHAR_BACKTICK) text += "`"
                else if (escaped === CHAR_DOLLAR) text += "$"
                else this.error(DealCode.E1042, `unsupported escape \\${String.fromCharCode(escaped)}`, this.line, this.column)
                this.advance()
                continue
            }
            // A line terminator inside the text: CRLF and a lone CR read as one
            // LF, so the same literal is the same string on every platform.
            if (code === CHAR_LF || code === CHAR_CR) {
                if (text.length > 0) {
                    return this.make(DealTokenKind.TemplateText, text, start, line, column)
                }
                this.advance()
                if (code === CHAR_CR && this.peek() === CHAR_LF) {
                    this.advance()
                }
                return this.make(DealTokenKind.TemplateText, "\n", start, line, column)
            }
            text += String.fromCharCode(code)
            this.advance()
        }
        this.error(DealCode.E1042, "unterminated template literal", line, column)
    }

    /** The longest spelling that matches, as the spec's operator list defines it. */
    private operatorOrPunctuator(start: int, line: int, column: int): DealToken {
        const code = this.peek()
        const next = this.peek(1)
        const third = this.peek(2)
        if (code === CHAR_EQ && next === CHAR_EQ && third === CHAR_EQ) {
            return this.take(3, DealTokenKind.EqStrict, "===", start, line, column)
        }
        if (code === CHAR_BANG && next === CHAR_EQ && third === CHAR_EQ) {
            return this.take(3, DealTokenKind.NeqStrict, "!==", start, line, column)
        }
        if (code === CHAR_STAR && next === CHAR_STAR) {
            return this.take(2, DealTokenKind.StarStar, "**", start, line, column)
        }
        if (code === CHAR_EQ && next === CHAR_EQ) {
            // `==` is not DEAL: lexed so the parser can say what is. (`===` was
            // taken above, so this is exactly the two-character spelling.)
            return this.take(2, DealTokenKind.EqEq, "==", start, line, column)
        }
        if (code === CHAR_BANG && next === CHAR_EQ) {
            return this.take(2, DealTokenKind.Neq, "!=", start, line, column)
        }
        if (code === CHAR_EQ && next === CHAR_GT) {
            return this.take(2, DealTokenKind.Arrow, "=>", start, line, column)
        }
        if (code === CHAR_LT && next === CHAR_EQ) {
            return this.take(2, DealTokenKind.Lte, "<=", start, line, column)
        }
        if (code === CHAR_GT && next === CHAR_EQ) {
            return this.take(2, DealTokenKind.Gte, ">=", start, line, column)
        }
        if (code === CHAR_AMP && next === CHAR_AMP) {
            return this.take(2, DealTokenKind.AndAnd, "&&", start, line, column)
        }
        if (code === CHAR_PIPE && next === CHAR_PIPE) {
            return this.take(2, DealTokenKind.OrOr, "||", start, line, column)
        }
        const single = this.singleKind(code)
        if (single !== undefined) {
            if (single === DealTokenKind.RBrace && this.holes > 0) {
                // The `}` that closes a template hole returns to the template.
                this.holes = this.holes - 1
                this.advance()
                this.inTemplate = true
                return this.make(DealTokenKind.TemplateHoleEnd, "}", start, line, column)
            }
            return this.take(1, single, String.fromCharCode(code), start, line, column)
        }
        this.error(DealCode.E1001, `unexpected character '${String.fromCharCode(code)}'`, line, column)
    }

    /** The one-character tokens: every operator and punctuator that has none longer. */
    private singleKind(code: int): DealTokenKind | undefined {
        if (code === CHAR_PLUS) return DealTokenKind.Plus
        if (code === CHAR_MINUS) return DealTokenKind.Minus
        if (code === CHAR_STAR) return DealTokenKind.Star
        if (code === CHAR_SLASH) return DealTokenKind.Slash
        if (code === CHAR_PERCENT) return DealTokenKind.Percent
        if (code === CHAR_LT) return DealTokenKind.Lt
        if (code === CHAR_GT) return DealTokenKind.Gt
        if (code === CHAR_BANG) return DealTokenKind.Bang
        if (code === CHAR_EQ) return DealTokenKind.Assign
        if (code === CHAR_DOT) return DealTokenKind.Dot
        if (code === CHAR_PIPE) return DealTokenKind.Pipe
        if (code === CHAR_LBRACE) return DealTokenKind.LBrace
        if (code === CHAR_RBRACE) return DealTokenKind.RBrace
        if (code === CHAR_LPAREN) return DealTokenKind.LParen
        if (code === CHAR_RPAREN) return DealTokenKind.RParen
        if (code === CHAR_LBRACKET) return DealTokenKind.LBracket
        if (code === CHAR_RBRACKET) return DealTokenKind.RBracket
        if (code === CHAR_COLON) return DealTokenKind.Colon
        if (code === CHAR_SEMI) return DealTokenKind.Semicolon
        if (code === CHAR_COMMA) return DealTokenKind.Comma
        if (code === CHAR_QUESTION) return DealTokenKind.Question
        return undefined
    }

    private take(length: int, kind: DealTokenKind, text: string, start: int, line: int, column: int): DealToken {
        for (let i = 0; i < length; i++) {
            this.advance()
        }
        return this.make(kind, text, start, line, column)
    }

    /** Directives found while scanning; the parser collects them per declaration. */
    readonly directives: DealDirective[] = []
}

/** `// @jsonable`, `// @deal-version 1.2`, … — a comment the language reads. */
export class DealDirective {
    readonly name: string
    readonly argument: string
    readonly line: int
    readonly column: int
    /**
     * Whether a token had already been emitted when this directive was read — the
     * one fact about placement that only the scanner knows, since the parser sees
     * directives and tokens as two separate lists.
     */
    readonly afterToken: boolean

    constructor(name: string, argument: string, line: int, column: int, afterToken: boolean = false) {
        this.name = name
        this.argument = argument
        this.line = line
        this.column = column
        this.afterToken = afterToken
    }
}

/** A character a directive name may be made of: letter, digit or hyphen. */
function isNameCharacter(c: string): boolean {
    if (c === "-") return true
    if (c >= "a" && c <= "z") return true
    if (c >= "A" && c <= "Z") return true
    return c >= "0" && c <= "9"
}

function isDigit(code: int): boolean {
    return code >= CHAR_ZERO && code <= CHAR_NINE
}

function isIdentifierStart(code: int): boolean {
    return (code >= CHAR_LOWER_A && code <= CHAR_LOWER_Z)
        || (code >= CHAR_UPPER_A && code <= CHAR_UPPER_Z)
        || code === CHAR_UNDERSCORE
        || code === CHAR_DOLLAR
}

function isIdentifierPart(code: int): boolean {
    return isIdentifierStart(code) || isDigit(code)
}

/**
 * The whole file as tokens — and the split that follows from what the grammar says
 * comments are.
 *
 * The scanner yields *every* lexeme, comments included. `tokens` is what the
 * parser walks (comments removed, since to the grammar they are whitespace), and
 * `comments` is the same lexemes kept, with their positions, for the AST. Whether
 * a comment is trivia is a question about the *parser*, so it is decided here
 * rather than by throwing the lexeme away in the scanner.
 */
export class DealTokens {
    readonly tokens: DealToken[]
    readonly comments: DealToken[]
    readonly directives: DealDirective[]

    constructor(tokens: DealToken[], comments: DealToken[], directives: DealDirective[]) {
        this.tokens = tokens
        this.comments = comments
        this.directives = directives
    }

    static of(source: string): DealTokens {
        const scanner = new Scanner(source)
        const all = scanner.run()
        const tokens: DealToken[] = []
        const comments: DealToken[] = []
        for (const token of all) {
            if (token.kind === DealTokenKind.LineComment || token.kind === DealTokenKind.BlockComment) {
                comments.push(token)
            } else {
                tokens.push(token)
            }
        }
        return new DealTokens(tokens, comments, scanner.directives)
    }
}
