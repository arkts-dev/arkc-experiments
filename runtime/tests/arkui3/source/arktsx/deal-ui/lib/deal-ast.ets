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

// The DEAL syntax tree, and the recursive-descent parser that builds it from the
// tokens `deal-lexer.ets` produces.
//
// It is written against the spec's own grammar (`spec-v1.2.md`, "Syntactic
// grammar (normative)"), production by production: `parseType` is the `Type`
// production, `parseBinary` is the precedence table, `parseStatement` is
// `Statement`. One method per production, the productions in the order the spec
// lists them, so a reader can hold the two side by side and diff them.
//
// This is *syntax* and nothing else. It carries no types beyond the ones the
// writer spelled, checks nothing, and lowers nothing:
//
//   lex (deal-lexer) → parse (here) → type check → interpret
//                                               → compile (lowering to ModuleAst)
//
// Two consequences of that split are deliberate:
//
//  - **A construct is read long before it is compiled.** A class is in this tree
//    today and the compiler refuses it by name; that is a phase boundary, not a
//    gap in the language.
//  - **A range error is not raised here.** DEAL's `int` is 32-bit and a literal
//    outside the range is a compile-time error — but "compile-time" means the
//    checker, so the literal is recorded as written and the checker will speak.
//    The same goes for the spec's placement rules (an import after a
//    declaration, a body-less function outside a declaration file, a directive
//    that does not attach to a declaration): the parser records what is there.
//
// Errors are fail-fast: the first fault, with its position, and no recovery. The
// consumer is the reason — a rejection is handed back to whatever wrote the
// source (a model, a human) as its next prompt, and one precise message repairs
// better than five approximate ones.
//
// One consequence of lexing the whole file before parsing it, stated rather than
// hidden: a *lexical* fault is reported before any syntax fault, wherever each
// one is in the file. A scanner that advances on demand (as production parsers
// do) would report whichever comes first in the source. What the eager array buys
// is worth the trade here — positions known before they are needed, and lookahead
// that is a loop over tokens instead of a mode on the scanner.

import { DealCode, DealDiagnostic, tokenSpan } from "./deal-diagnostics"
import {
    DealTokens, DealToken, DealTokenKind, DealDirective,
    isKeywordKind, KEYWORD_NAMES, KEYWORD_KINDS, DIRECTIVE_NAMES,
} from "./deal-lexer"

// --- types (the spec's `Type` production) -----------------------------------

/**
 * What a type expression names, after being read. `Nullable` and `Array` are the
 * two constructors the language has — `Array<Type>` and `Nullable<Type>` in the
 * spec's algebra — and `Function` carries its own parameters and result.
 */
export enum DealTypeKind {
    Null,
    Bool,
    Integer,
    Real,
    Text,
    Bytes,
    Table,
    Error,
    /** A nominal type: a class, possibly module-qualified (`M.Imported`). */
    Named,
    /** `T[]` — `Array<T>`. */
    Array,
    /** `T | null` — `Nullable<T>`, the only union there is. */
    Nullable,
    /** `(int) => int`, and its `async` form. */
    Function,
}

export class DealParam {
    readonly name: string
    readonly type: DealType
    readonly line: int
    readonly column: int

    constructor(name: string, type: DealType, line: int = 0, column: int = 0) {
        this.name = name
        this.type = type
        this.line = line
        this.column = column
    }
}

export class DealType {
    kind: DealTypeKind = DealTypeKind.Null
    /** [Named]: the name as written, dots included. */
    name: string = ""
    /** [Array] and [Nullable]: the type inside. */
    element: DealType | undefined = undefined
    /** [Function]: its parameters. */
    params: DealParam[] = []
    isAsync: boolean = false
    /** [Function]: its result. */
    result: DealType | undefined = undefined
    line: int = 0
    column: int = 0

    static simple(kind: DealTypeKind, line: int, column: int): DealType {
        const type = new DealType()
        type.kind = kind
        type.line = line
        type.column = column
        return type
    }

    static named(name: string, line: int, column: int): DealType {
        const type = DealType.simple(DealTypeKind.Named, line, column)
        type.name = name
        return type
    }

    static arrayOf(element: DealType, line: int, column: int): DealType {
        const type = DealType.simple(DealTypeKind.Array, line, column)
        type.element = element
        return type
    }

    static nullableOf(element: DealType, line: int, column: int): DealType {
        const type = DealType.simple(DealTypeKind.Nullable, line, column)
        type.element = element
        return type
    }

    /** The type as it would be written back. Canonical, not verbatim. */
    text(): string {
        const kind = this.kind
        if (kind === DealTypeKind.Null) return "null"
        if (kind === DealTypeKind.Bool) return "boolean"
        if (kind === DealTypeKind.Integer) return "int"
        if (kind === DealTypeKind.Real) return "number"
        if (kind === DealTypeKind.Text) return "string"
        if (kind === DealTypeKind.Bytes) return "bytes"
        if (kind === DealTypeKind.Table) return "table"
        if (kind === DealTypeKind.Error) return "Error"
        if (kind === DealTypeKind.Named) return this.name
        if (kind === DealTypeKind.Array) {
            const element = this.element
            return element === undefined ? "[]" : `${element.text()}[]`
        }
        if (kind === DealTypeKind.Nullable) {
            const element = this.element
            return element === undefined ? "null" : `${element.text()} | null`
        }
        let written = this.isAsync ? "async (" : "("
        for (let i = 0; i < this.params.length; i++) {
            if (i > 0) written += ", "
            written += `${this.params[i].name}: ${this.params[i].type.text()}`
        }
        written += ") => "
        const result = this.result
        return written + (result === undefined ? "null" : result.text())
    }
}

/**
 * A function type's signature: its parameter and result types, canonical and
 * *without parameter names* — `(int, string) => boolean`, `async (bytes) => bytes`.
 *
 * Names are left out because a signature is compared, and two functions that take
 * the same types in the same order are the same shape whatever the writer called
 * the parameters. `DealType.text()` keeps them, because it is what a writer reads
 * and a reader should see `(x: int) => int`; this is the other spelling, and the
 * interpreter carries it on a function value so a declared boundary can compare
 * descriptors rather than argue about names.
 */
export function signatureText(type: DealType): string {
    const params: DealParam[] = type.params
    let written = type.isAsync ? "async (" : "("
    for (let i = 0; i < params.length; i++) {
        if (i > 0) written += ", "
        written += params[i].type.text()
    }
    const result = type.result
    return written + ") => " + (result === undefined ? "null" : result.text())
}

/** The signature of a declared function, from its own parameters and result. */
export function declaredSignatureText(params: DealParam[], result: DealType, isAsync: boolean): string {
    let written = isAsync ? "async (" : "("
    for (let i = 0; i < params.length; i++) {
        if (i > 0) written += ", "
        written += params[i].type.text()
    }
    return written + ") => " + result.text()
}

/** The name of a builtin type, or `undefined` when it is not one. */
function builtinKind(name: string): DealTypeKind | undefined {
    if (name === "boolean") return DealTypeKind.Bool
    if (name === "int") return DealTypeKind.Integer
    if (name === "number") return DealTypeKind.Real
    if (name === "string") return DealTypeKind.Text
    if (name === "bytes") return DealTypeKind.Bytes
    if (name === "table") return DealTypeKind.Table
    if (name === "Error") return DealTypeKind.Error
    return undefined
}

// --- expressions (the spec's `Expression` production and its precedence table)

export enum DealExprKind {
    Null,
    Bool,
    IntLiteral,
    NumberLiteral,
    StringLiteral,
    /** `` `a ${x} b` ``: `texts` holds the literal parts, `elements` the holes. */
    Template,
    /** A bare identifier. */
    Name,
    /** `object.name` */
    Member,
    /** `object[index]` */
    Index,
    /** `callee(arguments)` */
    Call,
    /** `!x`, `-x` */
    Unary,
    /** `await x` */
    Await,
    /** `left op right`, with `name` holding the operator. */
    Binary,
    /** `target = value` */
    Assign,
    /** `[a, b]` */
    Array,
    /** `{ a: 1 }` */
    ObjectLiteral,
    /** `function (x: int): int { … }`, and its `async` form. */
    Function,
    /** `has (object.name)` */
    Has,
}

export class DealProperty {
    readonly name: string
    readonly value: DealExpr

    constructor(name: string, value: DealExpr) {
        this.name = name
        this.value = value
    }
}

/**
 * One expression. Mutable and defaulted rather than built by a seventeen-argument
 * constructor: the parser fills in the two or three fields a given kind uses, and
 * [text] is what a message says when it has to show the expression back.
 */
export class DealExpr {
    kind: DealExprKind = DealExprKind.Null
    line: int = 0
    column: int = 0
    boolValue: boolean = false
    intValue: long = 0
    numberValue: double = 0.0
    stringValue: string = ""
    /** Name / Member / Has: the identifier. Unary / Binary: the operator. */
    name: string = ""
    /** Member, Index and Has: what is being looked into. Assign: what is written. */
    target: DealExpr | undefined = undefined
    /** Index: the subscript. */
    index: DealExpr | undefined = undefined
    /** Binary: the two sides. */
    left: DealExpr | undefined = undefined
    right: DealExpr | undefined = undefined
    /** Assign: the value written. */
    value: DealExpr | undefined = undefined
    /** Call: the arguments. Array: the elements. Template: the holes. */
    elements: DealExpr[] = []
    /** Object: the properties, in the order written. */
    properties: DealProperty[] = []
    /** Template: the literal parts — always one more than there are holes. */
    texts: string[] = []
    /** Function: its parameters, result and body. */
    params: DealParam[] = []
    result: DealType | undefined = undefined
    isAsync: boolean = false
    body: DealStmt[] = []

    /** The same expression as source, near enough to quote in a message. */
    text(): string {
        const kind = this.kind
        if (kind === DealExprKind.Null) return "null"
        if (kind === DealExprKind.Bool) return this.boolValue ? "true" : "false"
        if (kind === DealExprKind.IntLiteral) return `${this.intValue}`
        if (kind === DealExprKind.NumberLiteral) return `${this.numberValue}`
        if (kind === DealExprKind.StringLiteral) return `"${this.stringValue}"`
        if (kind === DealExprKind.Name) return this.name
        if (kind === DealExprKind.Member) return `${this.target!.text()}.${this.name}`
        if (kind === DealExprKind.Index) return `${this.target!.text()}[${this.index!.text()}]`
        if (kind === DealExprKind.Call) {
            let written = `${this.target!.text()}(`
            for (let i = 0; i < this.elements.length; i++) {
                if (i > 0) written += ", "
                written += this.elements[i].text()
            }
            return written + ")"
        }
        if (kind === DealExprKind.Unary) return `${this.name}${this.target!.text()}`
        if (kind === DealExprKind.Await) return `await ${this.target!.text()}`
        if (kind === DealExprKind.Binary) return `${this.left!.text()} ${this.name} ${this.right!.text()}`
        if (kind === DealExprKind.Assign) return `${this.target!.text()} = ${this.value!.text()}`
        if (kind === DealExprKind.Has) return `has (${this.target!.text()}.${this.name})`
        if (kind === DealExprKind.Array) {
            let written = "["
            for (let i = 0; i < this.elements.length; i++) {
                if (i > 0) written += ", "
                written += this.elements[i].text()
            }
            return written + "]"
        }
        if (kind === DealExprKind.ObjectLiteral) {
            let written = "{ "
            for (let i = 0; i < this.properties.length; i++) {
                if (i > 0) written += ", "
                written += `${this.properties[i].name}: ${this.properties[i].value.text()}`
            }
            return written + " }"
        }
        if (kind === DealExprKind.Template) {
            let written = "`"
            for (let i = 0; i < this.elements.length; i++) {
                written += this.texts[i] + "${" + this.elements[i].text() + "}"
            }
            return written + this.texts[this.texts.length - 1] + "`"
        }
        if (kind === DealExprKind.Function) return this.isAsync ? "async function (…)" : "function (…)"
        return "…"
    }
}

// --- statements (the spec's `Statement` production) -------------------------

export enum DealStmtKind {
    Let,
    Assign,
    If,
    While,
    /** The C-style `for`, which the spec desugars into a block plus a `while`. */
    For,
    ForOf,
    Break,
    Continue,
    Return,
    Throw,
    Delete,
    Try,
    /** `{ … }` in statement position. */
    Block,
    Expr,
    /** A nested `function` declaration. */
    Function,
    /** A nested `class` declaration. */
    Class,
}

export class DealStmt {
    kind: DealStmtKind = DealStmtKind.Expr
    line: int = 0
    column: int = 0
    /** Let / ForOf / For: the declared name. Try: the caught name. */
    name: string = ""
    /** Let / ForOf / For: the annotation, when the writer gave one. */
    type: DealType | undefined = undefined
    /** Assign: what is written. Delete: what is removed. */
    target: DealExpr | undefined = undefined
    /** Let: the initial value. Assign: the value. Return / Throw / Expr: the
     *  expression. If / While: the condition. For: the condition, when there is
     *  one. ForOf: the sequence iterated. */
    value: DealExpr | undefined = undefined
    /** For: the initialiser, and the update — both are themselves statements. */
    init: DealStmt | undefined = undefined
    update: DealStmt | undefined = undefined
    body: DealStmt[] = []
    elseBody: DealStmt[] = []
    catchBody: DealStmt[] = []
    /** Function / Class: the declaration itself. */
    fn: DealFunction | undefined = undefined
    klass: DealClass | undefined = undefined
}

// --- declarations -----------------------------------------------------------

export class DealFunction {
    readonly name: string
    readonly params: DealParam[]
    readonly returnType: DealType
    /** Empty when the declaration has no body — see [external]. */
    readonly body: DealStmt[]
    /** `function f(): int;` — written down, implemented elsewhere (a host, std). */
    readonly external: boolean
    readonly isAsync: boolean
    readonly exported: boolean
    readonly line: int
    readonly column: int

    constructor(name: string, params: DealParam[], returnType: DealType, body: DealStmt[],
        external: boolean, isAsync: boolean, exported: boolean, line: int, column: int) {
        this.name = name
        this.params = params
        this.returnType = returnType
        this.body = body
        this.external = external
        this.isAsync = isAsync
        this.exported = exported
        this.line = line
        this.column = column
    }
}

/** One field of a class. DEAL classes are sealed records: fields and nothing else. */
export class DealField {
    readonly name: string
    /** `x?: int` — the field modifier, which is about `table` shapes, not nullability. */
    readonly optional: boolean
    readonly type: DealType
    readonly initial: DealExpr | undefined
    readonly line: int
    readonly column: int

    constructor(name: string, optional: boolean, type: DealType, initial: DealExpr | undefined,
        line: int, column: int) {
        this.name = name
        this.optional = optional
        this.type = type
        this.initial = initial
        this.line = line
        this.column = column
    }
}

export class DealClass {
    readonly name: string
    readonly fields: DealField[]
    readonly exported: boolean
    readonly line: int
    readonly column: int

    constructor(name: string, fields: DealField[], exported: boolean, line: int, column: int) {
        this.name = name
        this.fields = fields
        this.exported = exported
        this.line = line
        this.column = column
    }
}

/** Whether a comment was written with `//` or with `/* … *​/`. */
export enum DealCommentKind {
    Line,
    Block,
}

/**
 * A comment, as a node.
 *
 * It is not *semantics* — the spec says comments are whitespace, and nothing in
 * the parser reads one — but it is part of what the file says, and a phase that
 * comes later may need it: a formatter has to write it back, a doc reader has to
 * find it, and a repair loop (§ the capability pipeline) is told what the writer
 * meant by it. So it is in the tree with its position, and no phase has to consult
 * the source text again to find it.
 *
 * [text] is what lies between the delimiters, verbatim, so [written] reconstructs
 * the comment exactly — including a block comment's newlines.
 */
export class DealComment {
    readonly kind: DealCommentKind
    readonly text: string
    readonly line: int
    readonly column: int
    /** Where a block comment ended; the same line for a line comment. */
    readonly endLine: int

    constructor(kind: DealCommentKind, text: string, line: int, column: int, endLine: int) {
        this.kind = kind
        this.text = text
        this.line = line
        this.column = column
        this.endLine = endLine
    }

    /** `/** … *​/` — the spelling documentation tools look for. */
    isDoc(): boolean {
        return this.kind === DealCommentKind.Block && this.text.startsWith("*") && !this.text.startsWith("**")
    }

    /** The comment as it was written. */
    written(): string {
        if (this.kind === DealCommentKind.Line) {
            return `//${this.text}`
        }
        return `/*${this.text}*/`
    }

    /** A comment token, as a node. */
    static of(text: string, kind: DealTokenKind, line: int, column: int, endLine: int): DealComment {
        return new DealComment(kind === DealTokenKind.LineComment ? DealCommentKind.Line : DealCommentKind.Block,
            text, line, column, endLine)
    }
}

/** `import * as alias from "path"` — the alias is how the file names the module. */
export class DealImport {
    readonly alias: string
    readonly path: string
    readonly line: int
    readonly column: int

    constructor(alias: string, path: string, line: int, column: int) {
        this.alias = alias
        this.path = path
        this.line = line
        this.column = column
    }
}

/** A whole `.deal` file, as written. */
export class DealFile {
    readonly imports: DealImport[] = []
    readonly classes: DealClass[] = []
    readonly functions: DealFunction[] = []
    /**
     * The `// @…` comments the lexer kept. They are here rather than attached to
     * declarations: the spec's anchoring rules (which comment block belongs to
     * which declaration, and which names are legal where) are a checker's job.
     */
    readonly directives: DealDirective[] = []
    /**
     * Every comment in the file, in the order it was written. A directive comment
     * appears both here and in [directives] — it is a comment, and it is also more
     * than one.
     */
    readonly comments: DealComment[] = []
    /** The name a caller wants the module to be known by. */
    moduleName: string = "deal"
    /** `.d.deal`, or a file carrying `// @extern-c`: declarations, not bodies. */
    declarationFile: boolean = false
    /**
     * Every fault a *recovery* pass found, in source order — empty on a file that
     * parsed, and empty too when the parse gave up at the first fault (the entry
     * point that throws on the first one does not collect). A file with
     * diagnostics is not a file to run: the tree is what the parser could still
     * make of it, which is why the throwing entry point exists.
     */
    readonly diagnostics: DealDiagnostic[] = []

    functionNamed(name: string): DealFunction | undefined {
        for (const fn of this.functions) {
            if (fn.name === name) return fn
        }
        return undefined
    }

    classNamed(name: string): DealClass | undefined {
        for (const cls of this.classes) {
            if (cls.name === name) return cls
        }
        return undefined
    }

    /**
     * The comments written immediately above a line — a contiguous block that ends
     * on the line before it, with nothing but whitespace between. This is what a
     * documentation reader wants (`leadingComments(fn.line)` for a declaration),
     * and a blank line or any other comment-less gap ends the block, so a comment
     * about something else does not attach to the next thing.
     */
    leadingComments(line: int): DealComment[] {
        const found: DealComment[] = []
        let expected = line - 1
        for (let i = this.comments.length - 1; i >= 0; i--) {
            const comment = this.comments[i]
            if (comment.endLine !== expected) {
                // Not adjacent — unless this is the first one looked at and it sits
                // further up, in which case nothing attaches at all.
                if (comment.endLine < expected) break
                continue
            }
            found.unshift(comment)
            expected = comment.line - 1
        }
        return found
    }
}

// --- the parser -------------------------------------------------------------

/** The precedence table, verbatim from the spec (higher binds tighter). */
const PREC_NONE = 0
const PREC_OR = 1
const PREC_AND = 2
const PREC_EQUALITY = 3
const PREC_RELATIONAL = 4
const PREC_ADDITIVE = 5
const PREC_MULTIPLICATIVE = 6
const PREC_EXPONENT = 7

/**
 * The version this front end reads. The language has one supported version and
 * refuses the rest — an older one is not source-compatible and a newer one is not
 * understood — which is what the corpus's `@deal-version` cases pin.
 */
const SUPPORTED_VERSION = "1.2"

/** DEAL's `int`: signed 32-bit, and `-2147483648` is spellable only as `-2147483648`. */
const INT32_MAX = 2147483647
const INT32_MIN = -2147483648
const INT32_MIN_MAGNITUDE = 2147483648

/** The words that may end a statement without a `;` (the spec's semicolon rules). */
const STATEMENT_BOUNDARY: DealTokenKind[] = [
    DealTokenKind.Let, DealTokenKind.Class, DealTokenKind.Function, DealTokenKind.Async,
    DealTokenKind.Return, DealTokenKind.If, DealTokenKind.While, DealTokenKind.For,
    DealTokenKind.Break, DealTokenKind.Continue, DealTokenKind.Import, DealTokenKind.Export,
    DealTokenKind.Delete, DealTokenKind.Try, DealTokenKind.Throw,
]

/**
 * The names declared in one scope. A name declared twice in the *same* scope is a
 * fault (E2002 in the language's diagnostics); a name declared in an inner block
 * shadows the outer one, which is legal — so the check is per scope and never
 * against an enclosing one. Each declaration remembers where it was, because an
 * error that cannot say where the first one is has only told half the story.
 */
class DealScope {
    private readonly parent: DealScope | undefined
    private readonly declared: Map<string, DealToken> = new Map<string, DealToken>()

    constructor(parent?: DealScope) {
        this.parent = parent
    }

    child(): DealScope {
        return new DealScope(this)
    }

    /** Returns the declaration that was already there, if any. */
    declare(name: string, token: DealToken): DealToken | undefined {
        const previous = this.declared.get(name)
        if (previous === undefined) {
            this.declared.set(name, token)
        }
        return previous
    }
}

export class DealParser {
    private readonly tokens: DealToken[]
    private readonly comments: DealToken[]
    private readonly directives: DealDirective[]
    private at: int = 0
    /** The scope of names being declared, innermost last. */
    private scope: DealScope = new DealScope()

    /**
     * The module this parser is reading, which every diagnostic it raises is
     * attributed to. The lexer does not know it — a scanner reads a source — so a
     * lexical fault arrives with an empty file and is re-attributed here.
     */
    private readonly moduleName: string

    constructor(scan: DealTokens, moduleName: string) {
        this.tokens = scan.tokens
        this.comments = scan.comments
        this.directives = scan.directives
        this.moduleName = moduleName
    }

    /**
     * Lex and parse, reporting **every** fault a recovery pass can find — the
     * entry point a repair loop wants, since one fault per round-trip costs a
     * round-trip per fault.
     *
     * A lexical fault is the exception, and structurally so: the whole file is
     * lexed before it is parsed, so a scanner fault is raised with no tree to
     * continue from, and it is returned as the one diagnostic there is. Fix the
     * scanner fault and the syntax faults appear — which is worth knowing, and why
     * this says so rather than pretending otherwise.
     */
    static readCollecting(source: string, moduleName: string, declarationFile: boolean): DealParseResult {
        let scan: DealTokens
        try {
            scan = DealTokens.of(source)
        } catch (error) {
            if (error instanceof DealDiagnostic) {
                const only: DealDiagnostic[] = [(error as DealDiagnostic).inFile(moduleName)]
                return new DealParseResult(new DealFile(), only)
            }
            throw error
        }
        const parser = new DealParser(scan, moduleName)
        const file = parser.parseFile()
        file.moduleName = moduleName
        file.declarationFile = declarationFile || hasDirective(scan.directives, "extern-c")
        const found: DealDiagnostic[] = []
        for (const diagnostic of file.diagnostics) {
            found.push(diagnostic)
        }
        return new DealParseResult(file, found, parser.cappedOut())
    }

    /**
     * Lex and parse, refusing the file at its first fault. This is the contract
     * every existing caller has — the interpreter, the compiler, the tests — and
     * it stays: a file with a fault in it is not a file to run.
     */
    static read(source: string, moduleName: string, declarationFile: boolean): DealFile {
        const result = DealParser.readCollecting(source, moduleName, declarationFile)
        if (result.diagnostics.length > 0) {
            throw result.diagnostics[0]
        }
        return result.file
    }

    // --- tokens ------------------------------------------------------------

    private peek(offset: int = 0): DealToken {
        const index = this.at + offset
        return index < this.tokens.length ? this.tokens[index] : this.tokens[this.tokens.length - 1]
    }

    private advance(): DealToken {
        const token = this.peek()
        if (token.kind !== DealTokenKind.End) {
            this.at = this.at + 1
        }
        return token
    }

    private previous(): DealToken {
        return this.at > 0 ? this.tokens[this.at - 1] : this.tokens[0]
    }

    private atEnd(): boolean {
        return this.peek().kind === DealTokenKind.End
    }

    /**
     * The three questions every recursive-descent parser asks, and the whole
     * vocabulary of this one: [check] looks, [match] takes it if it is there,
     * [expect] insists. All three are decided by the token's *kind* — the lexer
     * settled what each token is, and nothing here looks at its text again.
     */
    private check(kind: DealTokenKind, offset: int = 0): boolean {
        return this.peek(offset).kind === kind
    }

    private match(kind: DealTokenKind): boolean {
        if (this.check(kind)) {
            this.advance()
            return true
        }
        return false
    }

    /**
     * A *contextual* word: an identifier the grammar reads as a word in exactly one
     * place. `as` in an import and `extends` where a class may not have it — those
     * two are the whole list, which is why they are written out rather than hidden
     * behind a general "compare the text" helper.
     */
    private checkContextual(word: string): boolean {
        const token = this.peek()
        return token.kind === DealTokenKind.Identifier && token.text === word
    }

    private matchContextual(word: string): boolean {
        if (this.checkContextual(word)) {
            this.advance()
            return true
        }
        return false
    }

    /**
     * The three insisting questions, each naming the diagnostic code for the
     * production it is asked in. The code is the caller's because the caller is
     * the one that knows which production this is: this helper serves the class
     * body, the parameter list and the loop header alike, and the spec's table
     * gives those different codes.
     */
    private expect(code: DealCode, kind: DealTokenKind, what: string): DealToken {
        if (!this.check(kind)) {
            this.fail(code, `expected ${spellingOf(kind)} ${what}, found '${this.describe(this.peek())}'`)
        }
        return this.advance()
    }

    private expectName(code: DealCode, what: string): DealToken {
        const token = this.peek()
        if (token.kind !== DealTokenKind.Identifier) {
            this.fail(code, `expected ${what}, found '${this.describe(token)}'${this.keywordNote(token)}`)
        }
        return this.advance()
    }

    /** How a token reads inside a message: the end of the file has no spelling. */
    private describe(token: DealToken): string {
        return token.kind === DealTokenKind.End ? "the end of the file" : token.text
    }

    /**
     * A *declared* name: a variable, a parameter, a field, a function, a class, an
     * import alias. `$` is allowed in the language's own identifiers because the
     * compiler generates names with it (`C$fromJson`), but a *user* declaration
     * containing one is a compile-time error — so this is the stricter door, and
     * the permissive [expectName] is for references, where a generated name is a
     * name like any other.
     */
    private expectDeclaredName(what: string): DealToken {
        const token = this.expectName(DealCode.E1007, what)
        if (token.text.includes("$")) {
            this.fail(DealCode.E2008, `'${token.text}' cannot be a ${what} — a user name may not contain '$', which DEAL reserves for names the compiler generates`,
                token)
        }
        return token
    }

    /** Declare a name where it is written, and refuse a second one in the same scope. */
    private declareName(token: DealToken, what: string): void {
        const previous = this.scope.declare(token.text, token)
        if (previous !== undefined) {
            this.fail(DealCode.E2002, `'${token.text}' is declared twice in the same scope — the first is at line ${previous.line}, column ${previous.column}`,
                token)
        }
    }

    /** A keyword where a name belongs is worth naming as such: `from` is one. */
    private keywordNote(token: DealToken): string {
        if (isKeywordKind(token.kind)) {
            return ` — '${token.text}' is a keyword in DEAL and cannot be a name`
        }
        return ""
    }

    /** A refusal at a token (or at what comes next, when no token is named). */
    private fail(code: DealCode, message: string, token?: DealToken): never {
        const at = token ?? this.peek()
        throw new DealDiagnostic(code, message, this.moduleName,
            at.line, at.column, tokenSpan(at.text))
    }

    /** A refusal at a directive, whose positions are its own. */
    private failAtDirective(code: DealCode, message: string, directive: DealDirective): never {
        throw new DealDiagnostic(code, message, this.moduleName,
            directive.line, directive.column, tokenSpan(directive.name))
    }

    /**
     * The `;` after a statement, which the spec makes optional exactly at the
     * boundaries it lists — `}`, the end of the file, and the keywords that can
     * only begin a new statement. A line break is *not* one of them.
     */
    private optionalSemicolon(what: string): void {
        if (this.match(DealTokenKind.Semicolon)) return
        const token = this.peek()
        if (token.kind === DealTokenKind.End || token.kind === DealTokenKind.RBrace) return
        if (isKeywordKind(token.kind) && STATEMENT_BOUNDARY.includes(token.kind)) return
        this.fail(DealCode.E1018, `expected ';' after ${what}, found '${this.describe(token)}'`)
    }

    // --- the file ----------------------------------------------------------

    parseFile(): DealFile {
        const file = new DealFile()
        for (const directive of this.directives) {
            file.directives.push(directive)
        }
        // Comments are the parser's to *record* and never to read: they were
        // lexed with everything else, and the parser's own token stream has none.
        for (const comment of this.comments) {
            file.comments.push(DealComment.of(comment.text, comment.kind,
                comment.line, comment.column, comment.endLine))
        }
        this.validateDirectives(file.directives)
        while (!this.atEnd()) {
            if (this.match(DealTokenKind.Semicolon)) continue
            if (this.check(DealTokenKind.Import)) {
                file.imports.push(this.parseImport())
                continue
            }
            break
        }
        while (!this.atEnd() && !this.capped) {
            if (this.match(DealTokenKind.Semicolon)) continue
            const mark = this.at
            try {
                const token = this.peek()
                const exported = this.match(DealTokenKind.Export)
                if (this.check(DealTokenKind.Async) || this.check(DealTokenKind.Function)) {
                    file.functions.push(this.parseFunction(exported, this.scope))
                    continue
                }
                if (this.check(DealTokenKind.Class)) {
                    file.classes.push(this.parseClass(exported))
                    continue
                }
                if (this.check(DealTokenKind.Import)) {
                    this.fail(DealCode.E1048, "an 'import' must come before any declaration")
                }
                if (exported) {
                    this.fail(DealCode.E1024, `expected 'function' or 'class' after 'export', found '${this.describe(token)}'`)
                }
                this.fail(DealCode.E1049, `expected 'function', 'class' or 'import' at the top level, found '${this.describe(token)}'`)
            } catch (error) {
                this.noteFault(error as Error, mark)
            }
        }
        for (const found of this.diagnostics) {
            file.diagnostics.push(found)
        }
        return file
    }

    /**
     * The compiler directives the language recognizes, and the rules each carries.
     * The scanner collects them (only it can see the comments); this is the phase
     * that says whether they are allowed to be there, because it is the phase that
     * knows what a *declaration* is.
     */
    private validateDirectives(directives: DealDirective[]): void {
        let versionSeen = false
        for (const directive of directives) {
            if (!DIRECTIVE_NAMES.includes(directive.name)) {
                this.failAtDirective(DealCode.E1044, `'${directive.name}' is not a compiler directive DEAL knows — the recognized ones are ${DIRECTIVE_NAMES.join(", ")}`,
                    directive)
            }
            if (directive.name === "deal-version") {
                if (directive.argument.length === 0) {
                    this.failAtDirective(DealCode.E1045, `'@deal-version' needs a version — write '// @deal-version ${SUPPORTED_VERSION}'`, directive)
                }
                if (directive.argument.includes(" ")) {
                    this.failAtDirective(DealCode.E1045, `'@deal-version' takes one version, not '${directive.argument}'`, directive)
                }
                if (directive.argument !== SUPPORTED_VERSION) {
                    this.failAtDirective(DealCode.E1046, `'${directive.argument}' is not a version this front end reads — it reads ${SUPPORTED_VERSION}`,
                        directive)
                }
                if (directive.afterToken) {
                    this.failAtDirective(DealCode.E1046, "'@deal-version' must come before the first declaration of the file", directive)
                }
                if (versionSeen) {
                    this.failAtDirective(DealCode.E1046, "a file carries one '@deal-version' at most", directive)
                }
                versionSeen = true
                continue
            }
            if (directive.argument.length > 0) {
                this.failAtDirective(DealCode.E1045, `'@${directive.name}' takes no argument`, directive)
            }
        }
    }

    /** `ImportDeclaration ::= 'import' '*' 'as' Identifier 'from' StringLiteral` */
    private parseImport(): DealImport {
        const start = this.advance()
        this.expect(DealCode.E1019, DealTokenKind.Star, "after 'import' — DEAL imports a whole module, not a name")
        this.matchContextual("as")
        const alias = this.expectDeclaredName("import alias")
        this.declareName(alias, "an import")
        this.match(DealTokenKind.From)
        const token = this.peek()
        if (token.kind !== DealTokenKind.StringLiteral) {
            this.fail(DealCode.E1023, `expected the module path of the import as a string, found '${this.describe(token)}'`)
        }
        this.advance()
        this.optionalSemicolon("an import")
        return new DealImport(alias.text, token.stringValue, start.line, start.column)
    }

    /** `FunctionDeclaration`, and the body-less `ExternalFunctionDeclaration`. */
    private parseFunction(exported: boolean, outer: DealScope): DealFunction {
        const start = this.peek()
        const isAsync = this.match(DealTokenKind.Async)
        this.match(DealTokenKind.Function)
        const name = this.expectDeclaredName("function name")
        if (outer === this.scope) {
            this.declareName(name, "a function")
        }
        // The parameters and the body are one scope: a `let` that repeats a
        // parameter is a redeclaration, which is what the corpus's E2002 case is.
        const enclosing = this.scope
        this.scope = enclosing.child()
        const params = this.parseParameters()
        this.expect(DealCode.E1011, DealTokenKind.Colon, `before the return type of '${name.text}' — a DEAL function always declares one`)
        const returnType = this.parseType()
        let body: DealStmt[] = []
        let external = false
        if (this.check(DealTokenKind.LBrace)) {
            body = this.parseBracedStatements()
            this.scope = enclosing
        } else if (this.match(DealTokenKind.Semicolon)) {
            this.scope = enclosing
            external = true
        } else {
            this.fail(DealCode.E1012, `expected '{' to open the body of '${name.text}', or ';' for a declaration with no body, found '${this.describe(this.peek())}'`)
        }
        return new DealFunction(name.text, params, returnType, body, external, isAsync,
            exported, start.line, start.column)
    }

    /** `Parameter ::= Identifier ':' Type`, comma-separated inside the parentheses. */
    private parseParameters(): DealParam[] {
        this.expect(DealCode.E1009, DealTokenKind.LParen, "to open the parameters")
        const params: DealParam[] = []
        if (this.match(DealTokenKind.RParen)) return params
        while (true) {
            const token = this.peek()
            const name = this.expectDeclaredName("parameter name")
            this.declareName(name, "a parameter")
            this.expect(DealCode.E1008, DealTokenKind.Colon, `before the type of parameter '${name.text}'`)
            params.push(new DealParam(name.text, this.parseType(), token.line, token.column))
            if (this.match(DealTokenKind.RParen)) return params
            this.expect(DealCode.E1010, DealTokenKind.Comma, "between parameters")
        }
    }

    /** `ClassDeclaration ::= 'class' Identifier '{' ClassField* '}'` */
    private parseClass(exported: boolean): DealClass {
        const start = this.advance()
        const name = this.expectDeclaredName("class name")
        this.declareName(name, "a class")
        if (this.checkContextual("extends")) {
            this.fail(DealCode.E4001, "DEAL classes are sealed: the language has no inheritance")
        }
        this.expect(DealCode.E1005, DealTokenKind.LBrace, `to open the body of class '${name.text}'`)
        // A class body is its own scope: a field named `child` is not a name in
        // the file, so a function called `child` beside it is not a redeclaration.
        const enclosing = this.scope
        this.scope = enclosing.child()
        const fields: DealField[] = []
        while (!this.check(DealTokenKind.RBrace)) {
            if (this.atEnd()) {
                this.fail(DealCode.E1006, `unterminated class '${name.text}' — a '}' is missing`)
            }
            const fieldToken = this.peek()
            const fieldName = this.expectDeclaredName("field name")
            this.declareName(fieldName, "a field")
            if (this.check(DealTokenKind.LParen)) {
                this.fail(DealCode.E4001, `DEAL classes are sealed records and have no methods — '${fieldName.text}' cannot be declared here`)
            }
            const optional = this.match(DealTokenKind.Question)
            this.expect(DealCode.E1008, DealTokenKind.Colon, `before the type of field '${fieldName.text}'`)
            const type = this.parseType()
            let initial: DealExpr | undefined = undefined
            if (this.match(DealTokenKind.Assign)) {
                initial = this.parseExpression()
            }
            // A field's end is unambiguous, so the `;` is optional even before
            // another field: `x: int = 0` on its own line is a whole field.
            if (!this.match(DealTokenKind.Semicolon) && !this.check(DealTokenKind.RBrace) && this.peek().kind !== DealTokenKind.Identifier) {
                this.fail(DealCode.E1018, `expected ';' after field '${fieldName.text}', found '${this.describe(this.peek())}'`)
            }
            fields.push(new DealField(fieldName.text, optional, type, initial, fieldToken.line, fieldToken.column))
        }
        this.expect(DealCode.E1006, DealTokenKind.RBrace, `to close the body of class '${name.text}'`)
        this.scope = enclosing
        return new DealClass(name.text, fields, exported, start.line, start.column)
    }

    // --- types -------------------------------------------------------------

    /**
     * `Type ::= FunctionType | NullableType`, where a nullable type is either
     * `T | null` or the prefix spelling `null | T` — the only union in the
     * language, and one that may appear only once.
     */
    private parseType(): DealType {
        if (this.check(DealTokenKind.Async) && this.check(DealTokenKind.LParen, 1)) {
            const start = this.peek()
            this.advance()
            return this.parseFunctionTypeAt(true, start)
        }
        if (this.check(DealTokenKind.Null) && this.check(DealTokenKind.Pipe, 1)) {
            const start = this.advance()
            this.advance()
            const element = this.parseArrayType()
            const result = DealType.nullableOf(element, start.line, start.column)
            this.rejectSecondUnion()
            return result
        }
        const element = this.parseArrayType()
        if (this.check(DealTokenKind.Pipe)) {
            const bar = this.advance()
            if (!this.check(DealTokenKind.Null)) {
                this.fail(DealCode.E3005, `only '| null' is a union in DEAL, found '| ${this.describe(this.peek())}'`, bar)
            }
            this.advance()
            const result = DealType.nullableOf(element, element.line, element.column)
            this.rejectSecondUnion()
            return result
        }
        return element
    }

    private rejectSecondUnion(): void {
        if (this.check(DealTokenKind.Pipe)) {
            this.fail(DealCode.E3005, "'| null' may appear once: DEAL has no other union types")
        }
    }

    /** `ArrayType ::= PrimaryType ('[' ']')*` */
    private parseArrayType(): DealType {
        let type = this.parsePrimaryType()
        while (this.check(DealTokenKind.LBracket)) {
            const at = this.advance()
            this.expect(DealCode.E1031, DealTokenKind.RBracket, "to close an array type")
            type = DealType.arrayOf(type, at.line, at.column)
        }
        return type
    }

    /**
     * `PrimaryType ::= BuiltinType | Identifier | '(' FunctionType ')'`, and the
     * parenthesised type that the grammar implies without spelling it out:
     * `(int | null)[]` is a real thing to write, and the language's own suite
     * writes it.
     *
     * One token of lookahead decides which of the two a `(` opens: `=>` after the
     * matching `)` means a function type, anything else a parenthesised one. The
     * lookahead is a walk over the token array already in hand — the second thing
     * the lexer's eagerness buys, after knowing a position before it is needed.
     */
    private parsePrimaryType(): DealType {
        const token = this.peek()
        if (token.kind === DealTokenKind.LParen) {
            if (this.check(DealTokenKind.Arrow, this.matchingParen() + 1)) {
                return this.parseFunctionType(false)
            }
            this.advance()
            const inner = this.parseType()
            this.expect(DealCode.E1015, DealTokenKind.RParen, "to close the parenthesised type")
            return inner
        }
        if (token.kind === DealTokenKind.Null) {
            this.advance()
            return DealType.simple(DealTypeKind.Null, token.line, token.column)
        }
        if (isKeywordKind(token.kind)) {
            this.fail(DealCode.E1032, `expected a type, found the keyword '${token.text}'`)
        }
        if (token.kind === DealTokenKind.Identifier) {
            const builtin = builtinKind(token.text)
            this.advance()
            if (builtin !== undefined) {
                return DealType.simple(builtin, token.line, token.column)
            }
            // A class name, possibly written module-qualified: `M.Imported`.
            let name = token.text
            while (this.check(DealTokenKind.Dot)) {
                this.advance()
                name = `${name}.${this.expectName(DealCode.E1032, "a type name after '.'").text}`
            }
            return DealType.named(name, token.line, token.column)
        }
        this.fail(DealCode.E1032, `expected a type, found '${this.describe(token)}'`)
    }

    /** DEAL's `int` is signed 32-bit, so a literal outside it does not exist. */
    private checkLiteralRange(token: DealToken, value: long): void {
        if (value > INT32_MAX.toLong()) {
            this.fail(DealCode.E1036, `the int literal ${value} is outside the 32-bit range DEAL's 'int' has — it is [-2147483648, 2147483647]`,
                token)
        }
    }

    /**
     * The offset of the `)` closing the `(` under the cursor, counting nested
     * brackets of every kind. Failing to find one returns the end of the file,
     * which makes the caller report a type that runs off the end rather than
     * looping.
     */
    private matchingParen(): int {
        let depth = 0
        let offset = 0
        while (true) {
            const kind = this.peek(offset).kind
            if (kind === DealTokenKind.End) return offset
            if (kind === DealTokenKind.LParen || kind === DealTokenKind.LBracket
                || kind === DealTokenKind.LBrace) {
                depth = depth + 1
            } else if (kind === DealTokenKind.RParen || kind === DealTokenKind.RBracket
                || kind === DealTokenKind.RBrace) {
                depth = depth - 1
                if (depth === 0) return offset
            }
            offset = offset + 1
        }
    }

    /** `FunctionType ::= 'async'? '(' FunctionTypeParams? ')' '=>' Type` */
    private parseFunctionType(isAsync: boolean): DealType {
        return this.parseFunctionTypeAt(isAsync, this.peek())
    }

    private parseFunctionTypeAt(isAsync: boolean, start: DealToken): DealType {
        const type = DealType.simple(DealTypeKind.Function, start.line, start.column)
        type.isAsync = isAsync
        this.expect(DealCode.E1009, DealTokenKind.LParen, "to open the parameters of a function type")
        if (!this.check(DealTokenKind.RParen)) {
            while (true) {
                const token = this.peek()
                const name = this.expectDeclaredName("parameter name")
                this.expect(DealCode.E1008, DealTokenKind.Colon, `before the type of parameter '${name.text}'`)
                type.params.push(new DealParam(name.text, this.parseType(), token.line, token.column))
                if (this.match(DealTokenKind.RParen)) break
                this.expect(DealCode.E1010, DealTokenKind.Comma, "between parameters")
            }
        } else {
            this.advance()
        }
        this.expect(DealCode.E1032, DealTokenKind.Arrow, "in a function type — write '(int) => int'")
        type.result = this.parseType()
        return type
    }

    // --- statements --------------------------------------------------------

    /**
     * `Block ::= '{' Statement* '}'`, braces included — one method rather than an
     * `advance` at each call site, because forgetting it costs an hour: the body
     * then parses as a *nested* block and swallows the closing brace.
     */
    /**
     * How many faults a recovery pass reports before it stops recovering and
     * throws. A cap is not a nicety: a file whose braces never close can produce a
     * fault per token, and a thousand diagnostics is a worse answer than twenty
     * and "there is more".
     */
    private static readonly MAX_DIAGNOSTICS: int = 20

    /** What a recovery pass has found so far. */
    private readonly diagnostics: DealDiagnostic[] = []
    /** Whether the fault budget ran out, so the tail of the file was not read. */
    private capped: boolean = false

    /** Whether the last pass hit the fault budget — read by the collecting entry. */
    cappedOut(): boolean {
        return this.capped
    }

    /**
     * A fault that the parser may continue from.
     *
     * Recovery is **per unit** — one declaration, or one statement — not per
     * token. A fault abandons the unit it was in, the parser skips to where a unit
     * can begin again, and the parse goes on. That is the granularity the reader
     * needs: the faults in a file are independent mistakes in independent
     * declarations, and reporting one per *token* after the first mistake would
     * bury them under follow-on noise. What a fault cascades into is suppressed by
     * construction, because the rest of its own unit is never parsed.
     */
    private noteFault(error: Error, mark: int): void {
        if (!(error instanceof DealDiagnostic)) {
            throw error
        }
        // Past the budget nothing is recorded: the loops that recover are already
        // winding down, and a fault raised on the way out is not new information.
        if (this.capped) {
            return
        }
        this.diagnostics.push(error as DealDiagnostic)
        if (this.diagnostics.length >= DealParser.MAX_DIAGNOSTICS) {
            // Out of budget. The parse *stops* rather than throwing: a caller that
            // asked for every fault is better served by twenty and a flag than by
            // an exception that loses the nineteen before it.
            this.capped = true
            this.at = this.tokens.length - 1
            return
        }
        this.synchronize(mark)
    }

    /**
     * Where a unit may begin again after a fault at [mark]. A `}` is left alone —
     * it closes the block the caller is in, and consuming it here would lose the
     * block's end.
     */
    private synchronize(mark: int): void {
        // A fault that consumed nothing must still consume something, or recovery
        // would find the same token again and never finish.
        if (this.at === mark) {
            this.advance()
        }
        // Braces are counted, not just skipped: a fault inside a declaration
        // abandons the declaration, and its *body* is part of it — resuming inside
        // those braces would parse a function's statements as the file's, which is
        // the loudest possible cascade. Only a token at depth zero can begin the
        // next unit.
        let depth = 0
        while (!this.atEnd()) {
            const kind = this.peek().kind
            if (kind === DealTokenKind.LBrace) {
                depth = depth + 1
            } else if (kind === DealTokenKind.RBrace) {
                // At depth zero this `}` closes the block the caller is in.
                if (depth === 0) return
                depth = depth - 1
            } else if (depth === 0 && this.startsAUnit(kind)) {
                return
            }
            this.advance()
        }
    }

    /** Whether a kind can begin a declaration or a statement. */
    private startsAUnit(kind: DealTokenKind): boolean {
        return kind === DealTokenKind.Export || kind === DealTokenKind.Import
            || kind === DealTokenKind.Function || kind === DealTokenKind.Class
            || kind === DealTokenKind.Async || kind === DealTokenKind.Let
            || kind === DealTokenKind.If || kind === DealTokenKind.While
            || kind === DealTokenKind.For || kind === DealTokenKind.Return
            || kind === DealTokenKind.Try || kind === DealTokenKind.Throw
            || kind === DealTokenKind.Break || kind === DealTokenKind.Continue
            || kind === DealTokenKind.Delete
    }

    private parseBlock(): DealStmt[] {
        const outer = this.scope
        this.scope = outer.child()
        const statements = this.parseBracedStatements()
        this.scope = outer
        return statements
    }

    /**
     * `{ Statement* }` in the *current* scope — what a function body wants, since
     * its parameters are already declared in it and a parameter redeclared by a
     * `let` is the fault the corpus pins.
     */
    private parseBracedStatements(): DealStmt[] {
        this.expect(DealCode.E1005, DealTokenKind.LBrace, "to open a block")
        const statements: DealStmt[] = []
        while (!this.check(DealTokenKind.RBrace) && !this.capped) {
            if (this.atEnd()) {
                this.fail(DealCode.E1006, "unterminated block — a '}' is missing")
            }
            const mark = this.at
            try {
                statements.push(this.parseStatement())
            } catch (error) {
                this.noteFault(error as Error, mark)
            }
        }
        this.advance()
        return statements
    }

    private begin(kind: DealStmtKind, token: DealToken): DealStmt {
        const statement = new DealStmt()
        statement.kind = kind
        statement.line = token.line
        statement.column = token.column
        return statement
    }

    private parseStatement(): DealStmt {
        const token = this.peek()
        const kind = token.kind
        if (kind === DealTokenKind.Let) return this.parseLet()
        if (kind === DealTokenKind.If) return this.parseIf()
        if (kind === DealTokenKind.While) return this.parseWhile()
        if (kind === DealTokenKind.For) return this.parseFor()
        if (kind === DealTokenKind.Return) return this.parseReturn()
        if (kind === DealTokenKind.Break || kind === DealTokenKind.Continue) {
            const statement = this.begin(kind === DealTokenKind.Break ? DealStmtKind.Break : DealStmtKind.Continue,
                this.advance())
            this.optionalSemicolon(`'${token.text}'`)
            return statement
        }
        if (kind === DealTokenKind.Throw) {
            const statement = this.begin(DealStmtKind.Throw, this.advance())
            statement.value = this.parseExpression()
            this.optionalSemicolon("a 'throw'")
            return statement
        }
        if (kind === DealTokenKind.Try) return this.parseTry()
        if (kind === DealTokenKind.Delete) return this.parseDelete()
        if (kind === DealTokenKind.Class) {
            const statement = this.begin(DealStmtKind.Class, token)
            statement.klass = this.parseClass(false)
            return statement
        }
        if (kind === DealTokenKind.Async || kind === DealTokenKind.Function) {
            const statement = this.begin(DealStmtKind.Function, token)
            statement.fn = this.parseFunction(false, this.scope)
            return statement
        }
        if (this.check(DealTokenKind.LBrace)) {
            const statement = this.begin(DealStmtKind.Block, this.peek())
            statement.body = this.parseBlock()
            return statement
        }
        // An expression statement — including an assignment, which `parseExpression`
        // reads as the expression it is.
        const value = this.parseExpression()
        if (value.kind === DealExprKind.Assign) {
            const statement = this.begin(DealStmtKind.Assign, token)
            statement.target = value.target
            statement.value = value.value
            this.optionalSemicolon("an assignment")
            return statement
        }
        const statement = this.begin(DealStmtKind.Expr, token)
        statement.value = value
        this.optionalSemicolon("the statement")
        return statement
    }

    /** `VariableDeclaration ::= 'let' Identifier TypeAnnotation? '=' Expression` */
    private parseLet(): DealStmt {
        const statement = this.begin(DealStmtKind.Let, this.advance())
        const name = this.expectDeclaredName("variable name")
        this.declareName(name, "a variable")
        statement.name = name.text
        if (this.match(DealTokenKind.Colon)) {
            statement.type = this.parseType()
        }
        this.expect(DealCode.E1013, DealTokenKind.Assign, `to give '${name.text}' a value — DEAL has no uninitialised declaration`)
        statement.value = this.parseExpression()
        this.optionalSemicolon("a declaration")
        return statement
    }

    private parseIf(): DealStmt {
        const statement = this.begin(DealStmtKind.If, this.advance())
        this.expect(DealCode.E1014, DealTokenKind.LParen, "after 'if'")
        statement.value = this.parseExpression()
        this.expect(DealCode.E1015, DealTokenKind.RParen, "to close the condition")
        statement.body = this.parseRequiredBlock("an 'if'")
        if (this.match(DealTokenKind.Else)) {
            if (this.check(DealTokenKind.If)) {
                statement.elseBody = [this.parseIf()]
            } else {
                statement.elseBody = this.parseRequiredBlock("an 'else'")
            }
        }
        return statement
    }

    private parseWhile(): DealStmt {
        const statement = this.begin(DealStmtKind.While, this.advance())
        this.expect(DealCode.E1014, DealTokenKind.LParen, "after 'while'")
        statement.value = this.parseExpression()
        this.expect(DealCode.E1015, DealTokenKind.RParen, "to close the condition")
        statement.body = this.parseRequiredBlock("a 'while'")
        return statement
    }

    /** The bodies of `if`, `while` and `for` are blocks; the spec has no other form. */
    private parseRequiredBlock(what: string): DealStmt[] {
        if (!this.check(DealTokenKind.LBrace)) {
            this.fail(DealCode.E1005, `the body of ${what} is a block — write '{ … }', found '${this.describe(this.peek())}'`)
        }
        return this.parseBlock()
    }

    /**
     * `ForStatement` and `ForOfStatement`, which share a header: both begin
     * `for ( let name`, and the token after the name tells them apart.
     */
    private parseFor(): DealStmt {
        this.advance()
        this.expect(DealCode.E1014, DealTokenKind.LParen, "after 'for'")
        // A `for` is a scope of its own: its initialiser's variable is not the
        // enclosing block's, so two loops may each declare `i`.
        const enclosing = this.scope
        this.scope = enclosing.child()
        // `ForStatement ::= 'for' '(' ForInit? ';' Expression? ';' ForUpdate? ')'`,
        // so every part of the header but the two semicolons may be left out:
        // `for (;;)` is an infinite loop and is legal.
        if (this.check(DealTokenKind.Semicolon)) {
            const empty = this.finishFor(undefined, this.peek())
            this.scope = enclosing
            return empty
        }
        if (this.check(DealTokenKind.Let)) {
            const letToken = this.advance()
            const name = this.expectDeclaredName("loop variable")
            this.declareName(name, "a loop variable")
            let type: DealType | undefined = undefined
            if (this.match(DealTokenKind.Colon)) {
                type = this.parseType()
            }
            if (this.match(DealTokenKind.Of)) {
                if (type === undefined) {
                    this.fail(DealCode.E1017, `a 'for … of' declares the element type — write 'for (let ${name.text}: int of …)'`,
                        name)
                }
                const statement = this.begin(DealStmtKind.ForOf, letToken)
                statement.name = name.text
                statement.type = type
                statement.value = this.parseExpression()
                this.expect(DealCode.E1015, DealTokenKind.RParen, "to close the loop header")
                statement.body = this.parseRequiredBlock("a 'for'")
                this.scope = enclosing
                return statement
            }
            this.expect(DealCode.E1013, DealTokenKind.Assign, `to initialise '${name.text}', or write 'for (let ${name.text}: int of …)'`)
            const init = this.begin(DealStmtKind.Let, letToken)
            init.name = name.text
            init.type = type
            init.value = this.parseExpression()
            const declared = this.finishFor(init, letToken)
            this.scope = enclosing
            return declared
        }
        // The initialiser may be an assignment (`for (i = 0; …)`), which the spec's
        // `ForInit` allows alongside the declaration.
        const start = this.peek()
        const first = this.parseExpression()
        if (first.kind !== DealExprKind.Assign) {
            this.fail(DealCode.E1017, "a 'for' begins with a declaration or an assignment", start)
        }
        const init = this.begin(DealStmtKind.Assign, start)
        init.target = first.target
        init.value = first.value
        const assigned = this.finishFor(init, start)
        this.scope = enclosing
        return assigned
    }

    private finishFor(init: DealStmt | undefined, start: DealToken): DealStmt {
        const statement = this.begin(DealStmtKind.For, start)
        statement.init = init
        this.expect(DealCode.E1018, DealTokenKind.Semicolon, "after the initialiser of a 'for'")
        if (!this.check(DealTokenKind.Semicolon)) {
            statement.value = this.parseExpression()
        }
        this.expect(DealCode.E1018, DealTokenKind.Semicolon, "after the condition of a 'for'")
        if (!this.check(DealTokenKind.RParen)) {
            const updateToken = this.peek()
            const update = this.parseExpression()
            if (update.kind !== DealExprKind.Assign) {
                this.fail(DealCode.E1017, "the update of a 'for' is an assignment — write 'i = i + 1'", updateToken)
            }
            const lowered = this.begin(DealStmtKind.Assign, updateToken)
            lowered.target = update.target
            lowered.value = update.value
            statement.update = lowered
        }
        this.expect(DealCode.E1015, DealTokenKind.RParen, "to close the loop header")
        statement.body = this.parseRequiredBlock("a 'for'")
        return statement
    }

    private parseReturn(): DealStmt {
        const statement = this.begin(DealStmtKind.Return, this.advance())
        if (!this.check(DealTokenKind.Semicolon) && !this.check(DealTokenKind.RBrace) && !this.atEnd()) {
            statement.value = this.parseExpression()
        }
        this.optionalSemicolon("a 'return'")
        return statement
    }

    /** `DeleteStatement ::= 'delete' DeleteTarget` — a member or an index. */
    private parseDelete(): DealStmt {
        const statement = this.begin(DealStmtKind.Delete, this.advance())
        const target = this.parsePostfix()
        if (target.kind !== DealExprKind.Member && target.kind !== DealExprKind.Index) {
            this.fail(DealCode.E1033, `'delete' removes a table field or an array element, not '${target.text()}'`)
        }
        statement.target = target
        this.optionalSemicolon("a 'delete'")
        return statement
    }

    /** `TryStatement ::= 'try' Block 'catch' '(' Identifier ')' Block` */
    private parseTry(): DealStmt {
        const statement = this.begin(DealStmtKind.Try, this.advance())
        statement.body = this.parseRequiredBlock("a 'try'")
        if (!this.check(DealTokenKind.Catch)) {
            this.fail(DealCode.E1026, "a 'try' needs a 'catch' — DEAL has no 'finally'")
        }
        this.advance()
        this.expect(DealCode.E1014, DealTokenKind.LParen, "after 'catch'")
        // The caught name lives in the catch clause, not the enclosing block: two
        // `catch (e)` in one function are two different `e`s, and the corpus has
        // both in one file more than once.
        const enclosing = this.scope
        this.scope = enclosing.child()
        const name = this.expectDeclaredName("caught error")
        this.declareName(name, "the caught error")
        statement.name = name.text
        if (this.check(DealTokenKind.Colon)) {
            this.fail(DealCode.E1028, "the caught error is already typed 'Error' — write 'catch (e)'")
        }
        this.expect(DealCode.E1015, DealTokenKind.RParen, "to close the catch")
        statement.catchBody = this.parseRequiredBlock("a 'catch'")
        this.scope = enclosing
        return statement
    }

    // --- expressions -------------------------------------------------------

    /** `Expression ::= AssignmentExpression` */
    private parseExpression(): DealExpr {
        return this.parseAssignment()
    }

    /** `AssignmentExpression ::= LogicalOrExpression | LeftHandSideExpression '=' …` */
    private parseAssignment(): DealExpr {
        const left = this.parseBinary(PREC_OR)
        if (!this.check(DealTokenKind.Assign)) {
            return left
        }
        const at = this.advance()
        const kind = left.kind
        if (kind !== DealExprKind.Name && kind !== DealExprKind.Member && kind !== DealExprKind.Index) {
            this.fail(DealCode.E1033, `only a name, a field or an element can be assigned, not '${left.text()}'`, at)
        }
        const result = new DealExpr()
        result.kind = DealExprKind.Assign
        result.line = left.line
        result.column = left.column
        result.target = left
        result.value = this.parseAssignment()
        return result
    }

    /**
     * Every binary level above, in one loop: the spec's precedence table as data
     * rather than as one method per level. `**` is the right-associative one, so
     * it re-enters at its own precedence instead of the next one up.
     */
    private parseBinary(minPrecedence: int): DealExpr {
        let left = this.parseUnary()
        while (true) {
            const token = this.peek()
            const kind = token.kind
            if (kind === DealTokenKind.EqEq || kind === DealTokenKind.Neq) {
                this.fail(DealCode.E1001, `DEAL spells equality '===' — write '${kind === DealTokenKind.EqEq ? "===" : "!=="}'`, token)
            }
            const precedence = binaryPrecedence(kind)
            if (precedence === PREC_NONE || precedence < minPrecedence) {
                break
            }
            this.advance()
            const right = precedence === PREC_EXPONENT
                ? this.parseBinary(precedence)
                : this.parseBinary(precedence + 1)
            const node = new DealExpr()
            node.kind = DealExprKind.Binary
            node.line = left.line
            node.column = left.column
            node.name = token.text
            node.left = left
            node.right = right
            left = node
        }
        return left
    }

    /** `UnaryExpression ::= ('!' | '-') UnaryExpression | Await | Postfix` */
    private parseUnary(): DealExpr {
        if (this.check(DealTokenKind.Bang) || this.check(DealTokenKind.Minus)) {
            const at = this.advance()
            // `-2147483648` is spellable and nothing else that big is: "the decimal
            // token `2147483648` is permitted only as the immediate operand of unary
            // `-`, producing the `int` value `-2147483648`". So the exemption is this
            // exact token here and nowhere else — `0 - 2147483648` and
            // `-(2147483648)` are both out of range, and the language's own suite
            // says so.
            if (at.kind === DealTokenKind.Minus && this.check(DealTokenKind.IntLiteral)
                && this.peek().intValue === INT32_MIN_MAGNITUDE) {
                const atLiteral = this.advance()
                const node = literal(DealExprKind.IntLiteral, atLiteral)
                node.intValue = INT32_MIN
                return node
            }
            const node = new DealExpr()
            node.kind = DealExprKind.Unary
            node.line = at.line
            node.column = at.column
            node.name = at.text
            node.target = this.parseUnary()
            return node
        }
        if (this.check(DealTokenKind.Await)) {
            const at = this.advance()
            const node = new DealExpr()
            node.kind = DealExprKind.Await
            node.line = at.line
            node.column = at.column
            node.target = this.parsePostfix()
            // "`await` may be applied only to a direct async function call": whether
            // the callee is *async* is the checker's question, but whether it is a
            // call at all is this one's, and `await 42` is not.
            const awaited = node.target
            if (awaited === undefined || awaited.kind !== DealExprKind.Call) {
                this.fail(DealCode.E3013, `'await' applies to a call — not to '${awaited === undefined ? "…" : awaited.text()}'`, at)
            }
            return node
        }
        return this.parsePostfix()
    }

    /** `PostfixExpression ::= PrimaryExpression PostfixPart*` */
    private parsePostfix(): DealExpr {
        let expression = this.parsePrimary()
        while (true) {
            if (this.check(DealTokenKind.Dot)) {
                const at = this.advance()
                const name = this.expectName(DealCode.E1034, "a field name after '.'")
                const node = new DealExpr()
                node.kind = DealExprKind.Member
                node.line = at.line
                node.column = at.column
                node.target = expression
                node.name = name.text
                expression = node
                continue
            }
            if (this.check(DealTokenKind.LBracket)) {
                const at = this.advance()
                const index = this.parseExpression()
                this.expect(DealCode.E1035, DealTokenKind.RBracket, "to close an index")
                const node = new DealExpr()
                node.kind = DealExprKind.Index
                node.line = at.line
                node.column = at.column
                node.target = expression
                node.index = index
                expression = node
                continue
            }
            if (this.check(DealTokenKind.LParen)) {
                const at = this.advance()
                const node = new DealExpr()
                node.kind = DealExprKind.Call
                node.line = at.line
                node.column = at.column
                node.target = expression
                this.parseArguments(node)
                expression = node
                continue
            }
            return expression
        }
    }

    /** `Arguments ::= '(' ArgumentList? ')'` — the `(` is already consumed. */
    private parseArguments(call: DealExpr): void {
        if (this.match(DealTokenKind.RParen)) return
        while (true) {
            call.elements.push(this.parseExpression())
            if (this.match(DealTokenKind.RParen)) return
            this.expect(DealCode.E1015, DealTokenKind.Comma, "between arguments")
        }
    }

    /** `PrimaryExpression` — the twelve things that start an expression. */
    private parsePrimary(): DealExpr {
        const token = this.peek()
        const kind = token.kind
        if (kind === DealTokenKind.IntLiteral) {
            this.advance()
            this.checkLiteralRange(token, token.intValue)
            const node = literal(DealExprKind.IntLiteral, token)
            node.intValue = token.intValue
            return node
        }
        if (kind === DealTokenKind.NumberLiteral) {
            this.advance()
            const node = literal(DealExprKind.NumberLiteral, token)
            node.numberValue = token.numberValue
            return node
        }
        if (kind === DealTokenKind.StringLiteral) {
            this.advance()
            const node = literal(DealExprKind.StringLiteral, token)
            node.stringValue = token.stringValue
            return node
        }
        if (kind === DealTokenKind.TemplateStart) {
            return this.parseTemplate()
        }
        if (kind === DealTokenKind.Identifier) {
            this.advance()
            const node = literal(DealExprKind.Name, token)
            node.name = token.text
            return node
        }
        if (kind === DealTokenKind.Null) {
            this.advance()
            return literal(DealExprKind.Null, token)
        }
        if (kind === DealTokenKind.True || kind === DealTokenKind.False) {
            this.advance()
            const node = literal(DealExprKind.Bool, token)
            node.boolValue = kind === DealTokenKind.True
            return node
        }
        if (kind === DealTokenKind.Has) {
            return this.parseHas()
        }
        if (kind === DealTokenKind.Function || kind === DealTokenKind.Async) {
            return this.parseFunctionExpression()
        }
        if (this.check(DealTokenKind.LParen)) {
            this.advance()
            const inner = this.parseExpression()
            this.expect(DealCode.E1015, DealTokenKind.RParen, "to close the parenthesised expression")
            return inner
        }
        if (this.check(DealTokenKind.LBracket)) {
            return this.parseArrayLiteral()
        }
        if (this.check(DealTokenKind.LBrace)) {
            return this.parseObjectLiteral()
        }
        this.fail(DealCode.E1037, `expected an expression, found '${this.describe(token)}'`)
    }

    /** `TemplateLiteral ::= '`' (StringCharacter | '${' Expression '}')* '`'` */
    private parseTemplate(): DealExpr {
        const start = this.advance()
        const node = literal(DealExprKind.Template, start)
        // A segment is emitted only when it has characters, so the empty ones are
        // put back: `n` holes always leave `n + 1` segments, and a consumer that
        // walks the two lists together would otherwise slip by one.
        let expectingText = true
        while (true) {
            const token = this.peek()
            const kind = token.kind
            if (kind === DealTokenKind.TemplateText) {
                this.advance()
                node.texts.push(token.text)
                expectingText = false
                continue
            }
            if (kind === DealTokenKind.TemplateHoleStart) {
                if (expectingText) {
                    node.texts.push("")
                }
                this.advance()
                node.elements.push(this.parseExpression())
                if (this.peek().kind !== DealTokenKind.TemplateHoleEnd) {
                    this.fail(DealCode.E1042, `expected '}' to close the template hole, found '${this.describe(this.peek())}'`)
                }
                this.advance()
                expectingText = true
                continue
            }
            if (kind === DealTokenKind.TemplateEnd) {
                if (expectingText) {
                    node.texts.push("")
                }
                this.advance()
                return node
            }
            this.fail(DealCode.E1042, `unterminated template literal — a '\`' is missing`)
        }
    }

    /** `ArrayLiteral ::= '[' ElementList? ']'` */
    private parseArrayLiteral(): DealExpr {
        const start = this.advance()
        const node = literal(DealExprKind.Array, start)
        if (this.match(DealTokenKind.RBracket)) return node
        while (true) {
            node.elements.push(this.parseExpression())
            // `ElementList ::= Expression (',' Expression)* ','?` — a trailing comma
            // is part of the grammar, unlike in an argument list.
            if (this.match(DealTokenKind.RBracket)) return node
            this.expect(DealCode.E1037, DealTokenKind.Comma, "between elements — DEAL has no holes in an array literal")
            if (this.match(DealTokenKind.RBracket)) return node
        }
    }

    /** `ObjectLiteral ::= '{' PropertyList? '}'`, `Property ::= Identifier ':' Expression` */
    private parseObjectLiteral(): DealExpr {
        const start = this.advance()
        const node = literal(DealExprKind.ObjectLiteral, start)
        if (this.match(DealTokenKind.RBrace)) return node
        while (true) {
            const name = this.expectName(DealCode.E1038, "a field name in the record literal")
            this.expect(DealCode.E1038, DealTokenKind.Colon, `after '${name.text}' in the record literal`)
            node.properties.push(new DealProperty(name.text, this.parseExpression()))
            // `PropertyList ::= Property (',' Property)* ','?`, as for elements.
            if (this.match(DealTokenKind.RBrace)) return node
            this.expect(DealCode.E1038, DealTokenKind.Comma, "between fields")
            if (this.match(DealTokenKind.RBrace)) return node
        }
    }

    /** `FunctionExpression ::= 'async'? 'function' '(' ParameterList? ')' ':' Type Block` */
    private parseFunctionExpression(): DealExpr {
        const start = this.peek()
        const isAsync = this.match(DealTokenKind.Async)
        this.match(DealTokenKind.Function)
        const node = literal(DealExprKind.Function, start)
        node.isAsync = isAsync
        // Its own scope, like a declaration's: two function expressions in one
        // array may each take a parameter called `x`.
        const enclosing = this.scope
        this.scope = enclosing.child()
        node.params = this.parseParameters()
        this.expect(DealCode.E1011, DealTokenKind.Colon, "before the return type of a function expression")
        node.result = this.parseType()
        if (!this.check(DealTokenKind.LBrace)) {
            this.fail(DealCode.E1005, `expected '{' to open the body of the function expression, found '${this.describe(this.peek())}'`)
        }
        node.body = this.parseBracedStatements()
        this.scope = enclosing
        return node
    }

    /** `HasExpression ::= 'has' '(' PostfixExpression '.' Identifier ')'` */
    private parseHas(): DealExpr {
        const start = this.advance()
        this.expect(DealCode.E1039, DealTokenKind.LParen, "after 'has'")
        const target = this.parsePostfix()
        if (target.kind !== DealExprKind.Member) {
            this.fail(DealCode.E1040, "'has' asks whether a field is present — write 'has (x.name)'")
        }
        const node = literal(DealExprKind.Has, start)
        node.target = target.target
        node.name = target.name
        this.expect(DealCode.E1015, DealTokenKind.RParen, "to close 'has'")
        return node
    }
}

/** How a token kind is written in a message — the spelling a writer would type. */
function spellingOf(kind: DealTokenKind): string {
    if (isKeywordKind(kind)) {
        for (let i = 0; i < KEYWORD_NAMES.length; i++) {
            if (KEYWORD_KINDS[i] === kind) return `'${KEYWORD_NAMES[i]}'`
        }
        return "a keyword"
    }
    if (kind === DealTokenKind.Plus) return "'+'"
    if (kind === DealTokenKind.Minus) return "'-'"
    if (kind === DealTokenKind.Star) return "'*'"
    if (kind === DealTokenKind.StarStar) return "'**'"
    if (kind === DealTokenKind.Slash) return "'/'"
    if (kind === DealTokenKind.Percent) return "'%'"
    if (kind === DealTokenKind.EqStrict) return "'==='"
    if (kind === DealTokenKind.NeqStrict) return "'!=='"
    if (kind === DealTokenKind.Lt) return "'<'"
    if (kind === DealTokenKind.Lte) return "'<='"
    if (kind === DealTokenKind.Gt) return "'>'"
    if (kind === DealTokenKind.Gte) return "'>='"
    if (kind === DealTokenKind.AndAnd) return "'&&'"
    if (kind === DealTokenKind.OrOr) return "'||'"
    if (kind === DealTokenKind.Pipe) return "'|'"
    if (kind === DealTokenKind.Bang) return "'!'"
    if (kind === DealTokenKind.Assign) return "'='"
    if (kind === DealTokenKind.Arrow) return "'=>'"
    if (kind === DealTokenKind.Dot) return "'.'"
    if (kind === DealTokenKind.LBrace) return "'{'"
    if (kind === DealTokenKind.RBrace) return "'}'"
    if (kind === DealTokenKind.LParen) return "'('"
    if (kind === DealTokenKind.RParen) return "')'"
    if (kind === DealTokenKind.LBracket) return "'['"
    if (kind === DealTokenKind.RBracket) return "']'"
    if (kind === DealTokenKind.Colon) return "':'"
    if (kind === DealTokenKind.Semicolon) return "';'"
    if (kind === DealTokenKind.Comma) return "','"
    if (kind === DealTokenKind.Question) return "'?'"
    return "a token"
}

function literal(kind: DealExprKind, token: DealToken): DealExpr {
    const node = new DealExpr()
    node.kind = kind
    node.line = token.line
    node.column = token.column
    return node
}

/** The spec's precedence table, as a number: `0` for everything that is not one. */
function binaryPrecedence(kind: DealTokenKind): int {
    if (kind === DealTokenKind.OrOr) return PREC_OR
    if (kind === DealTokenKind.AndAnd) return PREC_AND
    if (kind === DealTokenKind.EqStrict || kind === DealTokenKind.NeqStrict) return PREC_EQUALITY
    if (kind === DealTokenKind.Lt || kind === DealTokenKind.Lte
        || kind === DealTokenKind.Gt || kind === DealTokenKind.Gte) return PREC_RELATIONAL
    if (kind === DealTokenKind.Plus || kind === DealTokenKind.Minus) return PREC_ADDITIVE
    if (kind === DealTokenKind.Star || kind === DealTokenKind.Slash
        || kind === DealTokenKind.Percent) return PREC_MULTIPLICATIVE
    if (kind === DealTokenKind.StarStar) return PREC_EXPONENT
    return PREC_NONE
}

function hasDirective(directives: DealDirective[], name: string): boolean {
    for (const directive of directives) {
        if (directive.name === name) return true
    }
    return false
}

/**
 * Build the syntax tree for one `.deal` file. Syntax only: nothing is checked,
 * nothing is lowered, and the first fault stops the parse.
 *
 * [declarationFile] says the source is a declaration file (the caller knows by
 * the name, `x.d.deal`); a `// @extern-c` directive in the source says the same
 * thing and is honoured either way.
 */
/** A parse, and everything wrong with it. */
export class DealParseResult {
    readonly file: DealFile
    /** In source order; empty when the file parsed. */
    readonly diagnostics: DealDiagnostic[]
    /**
     * Whether the fault budget ran out — so more faults exist than are reported,
     * and the tree is partial. A caller that tells a writer "these are the
     * problems" has to say this out loud when it is true.
     */
    readonly capped: boolean

    constructor(file: DealFile, diagnostics: DealDiagnostic[], capped: boolean = false) {
        this.file = file
        this.diagnostics = diagnostics
        this.capped = capped
    }
}

/**
 * The whole file, and every fault in it — for a caller that has to *repair* the
 * source rather than run it. `parseDealFile` is the same parse stopping at the
 * first fault; both share one implementation, so they cannot disagree about what
 * is wrong.
 */
export function parseDealFileCollecting(source: string, moduleName: string = "deal",
    declarationFile: boolean = false): DealParseResult {
    return DealParser.readCollecting(source, moduleName, declarationFile)
}

export function parseDealFile(source: string, moduleName: string = "deal",
    declarationFile: boolean = false): DealFile {
    return DealParser.read(source, moduleName, declarationFile)
}
