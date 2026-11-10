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

// Single-pass recursive-descent parser for the DEAL UI view language.
// Imports are parsed and discarded: only view declarations feed the interpreter.

import {
    ActionField,
    LogicStatementKind,
    ActionLiteral,
    ExprKind,
    ForEachNode,
    LogicStatement,
    NamedArgument,
    UiCall,
    UiExpr,
    ViewDecl,
    ViewNode,
    ViewNodeKind,
    ViewParam,
    ViewProgram,
    WhenNode,
    simpleName,
} from "./ast"
import { DealUiSyntaxError } from "./errors"

const CHAR_TAB: int = 9
const CHAR_LF: int = 10
const CHAR_CR: int = 13
const CHAR_SPACE: int = 32
const CHAR_DOUBLE_QUOTE: int = 34
const CHAR_STAR: int = 42
const CHAR_SLASH: int = 47
const CHAR_DIGIT_ZERO: int = 48
const CHAR_DIGIT_NINE: int = 57
const CHAR_UPPER_A: int = 65
const CHAR_UPPER_Z: int = 90
const CHAR_UNDERSCORE: int = 95
const CHAR_LOWER_A: int = 97
const CHAR_LOWER_Z: int = 122
const CHAR_L_BRACE: int = 123
const CHAR_R_BRACE: int = 125
const CHAR_BACKSLASH: int = 92
const CHAR_BACKTICK: int = 96
const CHAR_DOLLAR: int = 36
const CHAR_OPEN_BRACE: int = 123
const CHAR_LOWER_N: int = 110
const CHAR_LOWER_T: int = 116
const CHAR_EQUALS: int = 61
const CHAR_DOT: int = 46
const CHAR_BANG: int = 33
const CHAR_LESS: int = 60
const CHAR_GREATER: int = 62

// Guards recursive descent against stack exhaustion on adversarial input.
const MAX_DEPTH: int = 512

export function parseDealUi(text: string): ViewProgram {
    return new DealUiParser(text).parseProgram()
}

/**
 * Parse one expression on its own — the right-hand side of a logic statement.
 * The logic blocks are scanned separately from the view (they live in comments,
 * which the view parser skips), so they need the expression grammar on its own.
 */
export function parseDealUiExpr(text: string): UiExpr {
    const parser = new DealUiParser(text)
    parser.skipTrivia()
    const expr = parser.parseExpr(0)
    parser.skipTrivia()
    if (!parser.atEnd()) {
        throw parser.error(`unexpected '${parser.currentChar()}' after expression`)
    }
    return expr
}

/**
 * Parse one logic statement: `path = expression`, the body of a `state` or
 * `update` block. Returns undefined for text that is not a statement, which the
 * block parser then reports as a syntax error with its position.
 */
function parseLogicStatement(line: string): LogicStatement | undefined {
    const equals = assignmentIndex(line)
    if (equals < 0) {
        return undefined
    }
    const target = line.substring(0, equals).trim()
    const source = line.substring(equals + 1).trim()
    if (source.length === 0) {
        return undefined
    }
    // `cells[i] = ...` writes one element; `total = 0` writes the field. The
    // subscript is split off here rather than parsed as part of the path,
    // because the path stays a plain dotted name either way.
    const subscript = subscriptOf(target)
    if (subscript === undefined) {
        return undefined
    }
    const statement = new LogicStatement()
    statement.path = subscript.path
    try {
        statement.value = parseDealUiExpr(source)
        if (subscript.source.length > 0) {
            statement.index = parseDealUiExpr(subscript.source)
        }
    } catch (invalid) {
        console.log("[deal-ui] logic: bad statement '" + line.trim() + "' (" + invalid.message + ")")
        return undefined
    }
    return statement
}

/** A statement target split into the path written and the subscript, if any. */
class LogicTarget {
    readonly path: string
    /** The text between the brackets, empty when there were none. */
    readonly source: string

    constructor(path: string, source: string) {
        this.path = path
        this.source = source
    }
}

/**
 * `cells` → (`cells`, ""), `cells[i]` → (`cells`, `i`).
 *
 * Undefined when the target is neither: a path is a dotted name, and a
 * subscript is whatever sits between the last `[` and the `]` that closes it.
 */
function subscriptOf(text: string): LogicTarget | undefined {
    const open = text.indexOf("[")
    if (open < 0) {
        return isLogicPath(text) ? new LogicTarget(text, "") : undefined
    }
    if (!text.endsWith("]")) {
        return undefined
    }
    const path = text.substring(0, open).trim()
    const source = text.substring(open + 1, text.length - 1).trim()
    if (!isLogicPath(path) || source.length === 0) {
        return undefined
    }
    return new LogicTarget(path, source)
}

/** A dotted field path, which is all a statement's target may name. */
function isLogicPath(text: string): boolean {
    if (text.length === 0) {
        return false
    }
    for (let i = 0; i < text.length; i++) {
        const code = text.charCodeAt(i)
        const isAlpha = (code >= CHAR_LOWER_A && code <= CHAR_LOWER_Z) ||
            (code >= CHAR_UPPER_A && code <= CHAR_UPPER_Z)
        if (!isAlpha && !isDigit(code) && code !== CHAR_UNDERSCORE && code !== CHAR_DOT) {
            return false
        }
    }
    return true
}

/** Index of the `=` that assigns, skipping the `==` and `!=` comparisons. */
function assignmentIndex(line: string): int {
    for (let i = 0; i < line.length; i++) {
        const code = line.charCodeAt(i)
        if (code !== CHAR_EQUALS) {
            continue
        }
        if (i + 1 < line.length && line.charCodeAt(i + 1) === CHAR_EQUALS) {
            i++
            continue
        }
        const before = i > 0 ? line.charCodeAt(i - 1) : 0
        if (before === CHAR_BANG || before === CHAR_LESS || before === CHAR_GREATER) {
            continue
        }
        return i
    }
    return -1
}


/**
 * Names that may be called with `name(args)`. An unknown callee is a parse
 * error, so a typo surfaces at render rather than reading as nothing.
 */
function isBuiltinName(name: string): boolean {
    return name === "int"
        || name === "number"
        || name === "length"
        || name === "substring"
        || name === "contains"
        || name === "startsWith"
        || name === "endsWith"
        || name === "replace"
        || name === "split"
        || name === "trim"
        || name === "floor"
        || name === "ceil"
        || name === "round"
        || name === "abs"
}

/** Resolve the escapes a literal holds; anything else stands for itself. */
function unescapeLiteral(raw: string): string {
    let value = ""
    for (let i = 0; i < raw.length; i++) {
        if (raw.charCodeAt(i) !== CHAR_BACKSLASH) {
            value += raw.substring(i, i + 1)
            continue
        }
        i++
        if (i >= raw.length) {
            break
        }
        const code = raw.charCodeAt(i)
        if (code === 110) {
            value += "\n"
        } else if (code === 116) {
            value += "\t"
        } else {
            value += raw.substring(i, i + 1)
        }
    }
    return value
}

function isIdentifierStart(code: int): boolean {
    return (code >= CHAR_UPPER_A && code <= CHAR_UPPER_Z) ||
        (code >= CHAR_LOWER_A && code <= CHAR_LOWER_Z) ||
        code === CHAR_UNDERSCORE
}

function isIdentifierChar(code: int): boolean {
    return isIdentifierStart(code) || (code >= CHAR_DIGIT_ZERO && code <= CHAR_DIGIT_NINE)
}

function isDigit(code: int): boolean {
    return code >= CHAR_DIGIT_ZERO && code <= CHAR_DIGIT_NINE
}

class DealUiParser {
    private readonly text: string
    private position: int = 0
    private line: int = 1
    private column: int = 1
    private stateDeclared: boolean = false

    constructor(text: string) {
        this.text = text
    }

    parseProgram(): ViewProgram {
        const program = new ViewProgram()
        while (true) {
            this.skipTrivia()
            if (this.atEnd()) {
                return program
            }
            if (this.matchKeyword("import")) {
                this.parseImport()
            } else if (this.matchKeyword("state")) {
                this.parseStateBlock(program)
            } else if (this.matchKeyword("update")) {
                this.parseUpdateBlock(program)
            } else {
                program.views.push(this.parseView(0))
            }
        }
    }

    private parseImport(): void {
        this.expect(CHAR_STAR, "'*'")
        this.expectKeyword("as")
        this.parseIdentifier()
        this.expectKeyword("from")
        this.parseStringLiteral()
        this.matchPunct(";")
    }

    /**
     * `state { total = 0 ... }` — the screen's initial state.
     *
     * Declared once: a second block is an authoring mistake, and silently
     * appending to the first would hide it behind a state that is the sum of two
     * blocks the author thought were alternatives.
     */
    private parseStateBlock(program: ViewProgram): void {
        if (this.stateDeclared) {
            throw this.error("the file already declares its state; a view file has one 'state' block")
        }
        this.stateDeclared = true
        program.logic.initial = this.parseLogicBlock("state")
    }

    /**
     * `update AddItem { ... }` — one block per action the views dispatch, keyed
     * by the action's simple name, which is what a dispatch carries (`action
     * app.AddItem {}` arrives as `AddItem`).
     */
    private parseUpdateBlock(program: ViewProgram): void {
        const name = simpleName(this.parseQualifiedName())
        if (program.logic.actions.has(name)) {
            throw this.error("the action " + name + " already has an 'update' block")
        }
        program.logic.actions.set(name, this.parseLogicBlock("update " + name))
    }

    /**
     * The body of a `state` or `update` block: `path = expression` statements
     * between braces, one per line.
     *
     * Line-oriented on purpose. The expression grammar skips newlines as trivia,
     * so parsing statements with it would read across a line break and swallow
     * the statement after — `total = 0` followed by `orders = []` is unambiguous
     * only if the newline ends the statement. A statement that does not parse is
     * an error here, with its position: this is real syntax, and a file the
     * parser cannot read should say so rather than quietly do less.
     */
    private parseLogicBlock(what: string): LogicStatement[] {
        const statements: LogicStatement[] = []
        this.expectPunct("{")
        while (true) {
            this.skipTrivia()
            if (this.atEnd()) {
                throw this.error("expected '}' closing the '" + what + "' block but reached end of input")
            }
            if (this.checkPunct("}")) {
                this.skipAhead(1)
                return statements
            }
            // A branch spans lines, so it is read here rather than by the
            // line-oriented statement parser below.
            // `skipTrivia` has just put the cursor on the construct's first
            // character, so this *is* the statement's position.
            const startLine = this.line
            const startColumn = this.column
            if (this.matchKeyword("if")) {
                statements.push(this.parseLogicIf(what, startLine, startColumn))
                continue
            }
            const start = this.position
            const end = this.logicLineEnd(start)
            const line = this.text.substring(start, end)
            while (this.position < end) {
                this.advance()
            }
            const statement = parseLogicStatement(line)
            if (statement === undefined) {
                throw this.error("expected 'path = expression' in the '" + what + "' block but found '" +
                    line.trim() + "'")
            }
            statement.line = startLine
            statement.column = startColumn
            statements.push(statement)
        }
    }


    /**
     * `if (condition) { ... } [else if (...) { ... }]* [else { ... }]` inside a
     * logic block. DEAL: control-flow/if-else — an action branches, which is
     * what lets a block do more than accumulate.
     */
    private parseLogicIf(what: string, line: int, column: int): LogicStatement {
        const statement = new LogicStatement()
        statement.kind = LogicStatementKind.If
        statement.line = line
        statement.column = column
        this.expectPunct("(")
        statement.condition = this.parseExpr(0)
        this.expectPunct(")")
        statement.thenBody = this.parseLogicBlock(what)
        this.skipTrivia()
        if (this.matchKeyword("else")) {
            this.skipTrivia()
            const elseLine = this.line
            const elseColumn = this.column
            if (this.matchKeyword("if")) {
                // `else if` is an else whose body is one more branch.
                statement.elseBody = [this.parseLogicIf(what, elseLine, elseColumn)]
                return statement
            }
            statement.elseBody = this.parseLogicBlock(what)
        }
        return statement
    }

    /**
     * Where the statement starting at `start` ends: the newline that closes it,
     * or the `}` that closes the block.
     *
     * A `//` ends it early so a trailing comment on a statement line is only a
     * comment, and quotes are tracked so a brace or a slash inside a string is
     * text. Braces are counted too, because the expression language has object
     * literals and `append(orders, { id: 1 })` must not be read as the end of the
     * block.
     */
    private logicLineEnd(start: int): int {
        let depth = 0
        let quoted = false
        for (let i = start; i < this.text.length; i++) {
            const code = this.text.charCodeAt(i)
            if (quoted) {
                if (code === CHAR_BACKSLASH) {
                    i++
                } else if (code === CHAR_DOUBLE_QUOTE) {
                    quoted = false
                }
                continue
            }
            if (code === CHAR_DOUBLE_QUOTE) {
                quoted = true
                continue
            }
            if (code === CHAR_LF) {
                return i
            }
            if (code === CHAR_SLASH && i + 1 < this.text.length &&
                this.text.charCodeAt(i + 1) === CHAR_SLASH) {
                return i
            }
            if (code === CHAR_L_BRACE) {
                depth++
            } else if (code === CHAR_R_BRACE) {
                if (depth === 0) {
                    return i
                }
                depth--
            }
        }
        return this.text.length
    }

        private parseView(depth: int): ViewDecl {
        const startLine = this.line
        const startColumn = this.column
        const view = this.parseViewInner(depth)
        view.line = startLine
        view.column = startColumn
        return view
    }

    private parseViewInner(depth: int): ViewDecl {
        this.guardDepth(depth)
        this.matchKeyword("export")
        this.expectKeyword("view")
        const view = new ViewDecl()
        view.name = this.parseIdentifier()
        this.expectPunct("(")
        if (!this.checkPunct(")")) {
            while (true) {
                const param = new ViewParam()
                param.name = this.parseIdentifier()
                this.expectPunct(":")
                param.typeName = this.parseQualifiedName()
                view.params.push(param)
                if (this.matchPunct(",")) {
                    continue
                }
                break
            }
        }
        this.expectPunct(")")
        this.expectPunct(":")
        this.parseQualifiedName() // `View` return type, ignored
        view.body = this.parseBody(depth + 1)
        return view
    }

    private parseQualifiedName(): string {
        let name = this.parseIdentifier()
        while (this.matchPunct(".")) {
            name = name + "." + this.parseIdentifier()
        }
        return name
    }

    private parseBody(depth: int): ViewNode[] {
        this.guardDepth(depth)
        const nodes: ViewNode[] = []
        this.expectPunct("{")
        while (!this.checkPunct("}")) {
            if (this.atEnd()) {
                throw this.error("expected '}' but reached end of input")
            }
            nodes.push(this.parseNode(depth + 1))
        }
        this.expectPunct("}")
        return nodes
    }

        private parseNode(depth: int): ViewNode {
        const startLine = this.line
        const startColumn = this.column
        const node = this.parseNodeInner(depth)
        node.line = startLine
        node.column = startColumn
        return node
    }

    private parseNodeInner(depth: int): ViewNode {
        this.guardDepth(depth)
        const node = new ViewNode()
        if (this.checkKeyword("When")) {
            node.kind = ViewNodeKind.When
            node.whenNode = this.parseWhen(depth + 1)
        } else if (this.checkKeyword("ForEach")) {
            node.kind = ViewNodeKind.ForEach
            node.forEachNode = this.parseForEach(depth + 1)
        } else {
            node.kind = ViewNodeKind.Call
            node.call = this.parseCall(depth + 1)
        }
        return node
    }

        private parseWhen(depth: int): WhenNode {
        const startLine = this.line
        const startColumn = this.column
        const branch = this.parseWhenInner(depth)
        branch.line = startLine
        branch.column = startColumn
        return branch
    }

    private parseWhenInner(depth: int): WhenNode {
        this.guardDepth(depth)
        const when = new WhenNode()
        this.expectKeyword("When")
        this.expectPunct("(")
        when.condition = this.parseExpr(depth + 1)
        this.expectPunct(")")
        when.thenBody = this.parseBody(depth + 1)
        if (this.matchKeyword("Else")) {
            when.elseBody = this.parseBody(depth + 1)
        }
        return when
    }

        private parseForEach(depth: int): ForEachNode {
        const startLine = this.line
        const startColumn = this.column
        const loop = this.parseForEachInner(depth)
        loop.line = startLine
        loop.column = startColumn
        return loop
    }

    private parseForEachInner(depth: int): ForEachNode {
        this.guardDepth(depth)
        const forEach = new ForEachNode()
        this.expectKeyword("ForEach")
        this.expectPunct("(")
        forEach.sourcePath = this.parseExpr(depth + 1)
        this.expectPunct(",")
        forEach.itemName = this.parseIdentifier()
        this.expectPunct(":")
        forEach.itemType = this.parseQualifiedName()
        this.expectPunct(",")
        this.expectKeyword("key")
        this.expectPunct(":")
        forEach.keyPath = this.parseExpr(depth + 1)
        this.expectPunct(")")
        forEach.body = this.parseBody(depth + 1)
        return forEach
    }

        private parseCall(depth: int): UiCall {
        const startLine = this.line
        const startColumn = this.column
        const call = this.parseCallInner(depth)
        call.line = startLine
        call.column = startColumn
        return call
    }

    private parseCallInner(depth: int): UiCall {
        this.guardDepth(depth)
        const call = new UiCall()
        call.qualifiedName = this.parseQualifiedName()
        this.expectPunct("(")
        if (!this.checkPunct(")")) {
            while (true) {
                call.arguments.push(this.parseNamedArgument(depth + 1))
                if (this.matchPunct(",")) {
                    continue
                }
                break
            }
        }
        this.expectPunct(")")
        if (this.checkPunct("{")) {
            call.body = this.parseBody(depth + 1)
        }
        return call
    }

        private parseNamedArgument(depth: int): NamedArgument {
        const startLine = this.line
        const startColumn = this.column
        const argument = this.parseNamedArgumentInner(depth)
        argument.line = startLine
        argument.column = startColumn
        return argument
    }

    private parseNamedArgumentInner(depth: int): NamedArgument {
        this.guardDepth(depth)
        const arg = new NamedArgument()
        arg.name = this.parseIdentifier()
        this.expectPunct(":")
        if (this.checkKeyword("action")) {
            arg.action = this.parseActionLiteral(depth + 1)
        } else {
            arg.value = this.parseExpr(depth + 1)
        }
        return arg
    }

    private parseActionLiteral(depth: int): ActionLiteral {
        this.guardDepth(depth)
        const action = new ActionLiteral()
        this.expectKeyword("action")
        action.qualifiedName = this.parseQualifiedName()
        this.expectPunct("{")
        if (!this.checkPunct("}")) {
            while (true) {
                const field = new ActionField()
                field.name = this.parseIdentifier()
                this.expectPunct(":")
                field.value = this.parseExpr(depth + 1)
                action.fields.push(field)
                if (this.matchPunct(",")) {
                    continue
                }
                break
            }
        }
        this.expectPunct("}")
        return action
    }

    // --- Expressions ---

    parseExpr(depth: int): UiExpr {
        return this.parseOr(depth)
    }

    private parseOr(depth: int): UiExpr {
        this.guardDepth(depth)
        let left = this.parseAnd(depth + 1)
        while (this.matchPunct("||")) {
            left = this.binary(ExprKind.Or, left, this.parseAnd(depth + 1))
        }
        return left
    }

    private parseAnd(depth: int): UiExpr {
        this.guardDepth(depth)
        let left = this.parseEquality(depth + 1)
        while (this.matchPunct("&&")) {
            left = this.binary(ExprKind.And, left, this.parseEquality(depth + 1))
        }
        return left
    }

    private parseEquality(depth: int): UiExpr {
        this.guardDepth(depth)
        const left = this.parseRelational(depth + 1)
        if (this.matchPunct("===") || this.matchPunct("==")) {
            return this.binary(ExprKind.Equal, left, this.parseRelational(depth + 1))
        }
        if (this.matchPunct("!==") || this.matchPunct("!=")) {
            return this.binary(ExprKind.NotEqual, left, this.parseRelational(depth + 1))
        }
        return left
    }

    private parseRelational(depth: int): UiExpr {
        this.guardDepth(depth)
        let left = this.parseAdditive(depth + 1)
        while (true) {
            if (this.matchPunct("<=")) {
                left = this.binary(ExprKind.LessEq, left, this.parseAdditive(depth + 1))
            } else if (this.matchPunct(">=")) {
                left = this.binary(ExprKind.GreaterEq, left, this.parseAdditive(depth + 1))
            } else if (this.matchPunct("<")) {
                left = this.binary(ExprKind.Less, left, this.parseAdditive(depth + 1))
            } else if (this.matchPunct(">")) {
                left = this.binary(ExprKind.Greater, left, this.parseAdditive(depth + 1))
            } else {
                return left
            }
        }
    }

    private parseAdditive(depth: int): UiExpr {
        this.guardDepth(depth)
        let left = this.parseMultiplicative(depth + 1)
        while (true) {
            if (this.matchPunct("+")) {
                left = this.binary(ExprKind.Add, left, this.parseMultiplicative(depth + 1))
            } else if (this.matchPunct("-")) {
                left = this.binary(ExprKind.Sub, left, this.parseMultiplicative(depth + 1))
            } else {
                return left
            }
        }
    }

    private parseMultiplicative(depth: int): UiExpr {
        this.guardDepth(depth)
        let left = this.parseUnary(depth + 1)
        while (true) {
            if (this.matchPunct("*")) {
                left = this.binary(ExprKind.Mul, left, this.parseUnary(depth + 1))
            } else if (this.matchPunct("/")) {
                left = this.binary(ExprKind.Div, left, this.parseUnary(depth + 1))
            } else if (this.matchPunct("%")) {
                left = this.binary(ExprKind.Mod, left, this.parseUnary(depth + 1))
            } else {
                return left
            }
        }
    }

    private parseUnary(depth: int): UiExpr {
        this.guardDepth(depth)
        const startLine = this.line
        const startColumn = this.column
        const operand = this.parseUnaryOperand(depth)
        return this.stampExpression(operand, startLine, startColumn)
    }

    private parseUnaryOperand(depth: int): UiExpr {
        if (this.matchPunct("!")) {
            const e = new UiExpr()
            e.kind = ExprKind.Not
            e.left = this.parseUnary(depth + 1)
            return e
        }
        if (this.matchPunct("-")) {
            const e = new UiExpr()
            e.kind = ExprKind.Negate
            e.left = this.parseUnary(depth + 1)
            return e
        }
        return this.parsePrimary(depth + 1)
    }

    /**
     * A primary, plus any `[index]` suffixes it carries. Wrapping the whole
     * primary rather than each branch keeps `5[0]` and `"ab"[0]` reading the same
     * way they read anywhere else — as a value with no element to give.
     */
    private parsePrimary(depth: int): UiExpr {
        return this.parseIndexSuffix(this.parsePrimaryAtom(depth), depth)
    }

    private parsePrimaryAtom(depth: int): UiExpr {
        const startLine = this.line
        const startColumn = this.column
        return this.stampExpression(this.parsePrimaryAtomInner(depth), startLine, startColumn)
    }

    private parsePrimaryAtomInner(depth: int): UiExpr {
        if (!this.atEnd() && this.peek() === CHAR_BACKTICK) {
            return this.parseTemplateLiteral(depth)
        }
        this.guardDepth(depth)
        this.skipTrivia()
        if (this.atEnd()) {
            throw this.error("unexpected end of input in expression")
        }
        const code = this.peek()
        if (code === CHAR_DOUBLE_QUOTE) {
            return this.stringExpr(this.parseStringLiteral())
        }
        if (isDigit(code)) {
            return this.parseNumberLiteral()
        }
        if (this.matchPunct("(")) {
            const e = this.parseExpr(depth + 1)
            this.expectPunct(")")
            return this.parseIndexSuffix(e, depth)
        }
        if (this.matchPunct("{")) {
            // A record literal: `{ name: "Latte", price: 450 }`. The views never
            // need one — their action literals already build records — but a
            // logic statement does, to append a row it just computed.
            const record = new UiExpr()
            record.kind = ExprKind.ObjectLiteral
            if (!this.matchPunct("}")) {
                while (true) {
                    record.keys.push(this.parseIdentifier())
                    this.expectPunct(":")
                    record.elements.push(this.parseExpr(depth + 1))
                    if (this.matchPunct(",")) {
                        continue
                    }
                    this.expectPunct("}")
                    break
                }
            }
            return record
        }
        if (this.matchPunct("[")) {
            const array = new UiExpr()
            array.kind = ExprKind.ArrayLiteral
            if (!this.matchPunct("]")) {
                while (true) {
                    array.elements.push(this.parseExpr(depth + 1))
                    if (this.matchPunct(",")) {
                        continue
                    }
                    this.expectPunct("]")
                    break
                }
            }
            return this.parseIndexSuffix(array, depth)
        }
        if (isIdentifierStart(code)) {
            const name = this.parseIdentifier()
            if (name === "true") {
                return this.booleanExpr(true)
            }
            if (name === "false") {
                return this.booleanExpr(false)
            }
            if (name === "null") {
                return new UiExpr() // Null
            }
            if (name === "has" && this.matchPunct("(")) {
                const e = new UiExpr()
                e.kind = ExprKind.Has
                e.left = this.parseExpr(depth + 1)
                this.expectPunct(")")
                return e
            }
            // `name(args)` for the language's own functions: the two list verbs,
            // the numeric conversions, and the string helpers. Anything else
            // called this way is a parse error rather than a silent null.
            if (isBuiltinName(name) && this.matchPunct("(")) {
                const call = new UiExpr()
                call.kind = ExprKind.Call
                call.path = name
                if (!this.matchPunct(")")) {
                    while (true) {
                        call.elements.push(this.parseExpr(depth + 1))
                        if (this.matchPunct(",")) {
                            continue
                        }
                        this.expectPunct(")")
                        break
                    }
                }
                return call
            }
            if ((name === "append" || name === "remove") && this.matchPunct("(")) {
                const list = this.parseExpr(depth + 1)
                this.expectPunct(",")
                const value = this.parseExpr(depth + 1)
                this.expectPunct(")")
                const e = new UiExpr()
                e.kind = name === "append" ? ExprKind.Append : ExprKind.Remove
                e.left = list
                e.right = value
                return e
            }
            // A name that is not one of the language's own may still be called:
            // what a call *means* is the evaluator's or the compiler's business, and
            // DEAL's front end compiles calls to functions in the module. In a view
            // an unknown name reads as nothing, which is what it did before. This
            // sits after the built-ins and the list verbs, so their argument shapes
            // are untouched.
            if (this.checkPunct("(")) {
                const call = new UiExpr()
                call.kind = ExprKind.Call
                call.path = name
                this.advance()
                if (!this.matchPunct(")")) {
                    while (true) {
                        call.elements.push(this.parseExpr(depth + 1))
                        if (this.matchPunct(",")) {
                            continue
                        }
                        this.expectPunct(")")
                        break
                    }
                }
                return call
            }
            let path = name
            while (this.matchPunct(".")) {
                path = path + "." + this.parseIdentifier()
            }
            // `path.length()` — the count of a list (or the characters of a
            // string). Accepting it here rather than in the general postfix
            // position keeps `a.b.c` a plain field path, and admits no other
            // call: there are no methods in the language.
            // `xs.length` is DEAL's form — a property, not a call — and `.length()`
            // stays accepted because every existing view and the authoring prompt
            // are written that way.
            if (path.endsWith(".length")) {
                if (this.matchPunct("(")) {
                    this.expectPunct(")")
                }
                const length = new UiExpr()
                length.kind = ExprKind.Length
                length.path = path.substring(0, path.length - ".length".length)
                return length
            }
            const e = new UiExpr()
            e.kind = ExprKind.Path
            e.path = path
            return this.parseIndexSuffix(e, depth)
        }
        throw this.error(`unexpected '${this.currentChar()}' in expression`)
    }


    /** `xs[i]` — one suffix, so a nested `a[0][1]` reads left to right. */
    private parseIndexSuffix(receiver: UiExpr, depth: int): UiExpr {
        const startLine = receiver.line
        const startColumn = receiver.column
        let target = receiver
        while (this.matchPunct("[")) {
            const index = new UiExpr()
            index.kind = ExprKind.Index
            index.line = startLine
            index.column = startColumn
            index.left = target
            index.right = this.parseExpr(depth + 1)
            this.expectPunct("]")
            target = index
        }
        return target
    }

    /**
     * A backtick string with `${...}` holes. Scanned rather than tokenised: the
     * holes hold arbitrary expressions, so the text between them is collected
     * and each hole is handed back to the expression parser.
     */
    private parseTemplateLiteral(depth: int): UiExpr {
        if (depth > MAX_DEPTH) {
            throw this.error("expression nesting is too deep")
        }
        const templateLine = this.line
        const templateColumn = this.column
        this.advance() // the opening backtick
        const template = this.stampExpression(new UiExpr(), templateLine, templateColumn)
        template.kind = ExprKind.TemplateLiteral
        let segment = ""
        while (true) {
            if (this.atEnd()) {
                throw this.error("unterminated template literal")
            }
            const code = this.peek()
            if (code === CHAR_BACKTICK) {
                this.advance()
                break
            }
            if (code === CHAR_DOLLAR && this.peekAt(this.position + 1) === CHAR_OPEN_BRACE) {
                this.advance()
                this.advance()
                template.texts.push(segment)
                segment = ""
                template.elements.push(this.parseExpr(depth + 1))
                this.expectPunct("}")
                continue
            }
            segment += this.readTemplateChar()
        }
        template.texts.push(segment)
        return template
    }

    /**
     * One character of template text, with the same escapes a quoted string
     * accepts. A backslash before anything else keeps both characters, which is
     * what a model writing a regex or a path expects.
     */
    private readTemplateChar(): string {
        const code = this.peek()
        this.advance()
        if (code !== CHAR_BACKSLASH) {
            return this.text.substring(this.position - 1, this.position)
        }
        if (this.atEnd()) {
            return "\\"
        }
        const escaped = this.peek()
        this.advance()
        if (escaped === CHAR_LOWER_N) {
            return "\n"
        }
        if (escaped === CHAR_LOWER_T) {
            return "\t"
        }
        return this.text.substring(this.position - 1, this.position)
    }

    private parseNumberLiteral(): UiExpr {
        const start = this.position
        while (!this.atEnd() && isDigit(this.peek())) {
            this.advance()
        }
        let isDouble = false
        if (!this.atEnd() && this.peek() === 46 && isDigit(this.peekAt(this.position + 1))) {
            isDouble = true
            this.advance()
            while (!this.atEnd() && isDigit(this.peek())) {
                this.advance()
            }
        }
        const text = this.text.substring(start, this.position)
        const e = new UiExpr()
        if (isDouble) {
            e.kind = ExprKind.DoubleValue
            e.doubleValue = parseFloat(text)
        } else {
            e.kind = ExprKind.IntValue
            e.intValue = parseInt(text).toLong()
        }
        return e
    }

    /**
     * A double-quoted literal. The body is taken as one substring and unescaped
     * only when it holds a backslash: building it a character at a time cost two
     * allocations per character for the case where there is nothing to unescape.
     */
    private parseStringLiteral(): string {
        this.expect(CHAR_DOUBLE_QUOTE, "'\"'")
        const start = this.position
        let escaped = false
        while (true) {
            if (this.atEnd()) {
                throw this.error(escaped ? "unterminated string escape" : "unterminated string literal")
            }
            const code = this.peek()
            if (escaped) {
                escaped = false
            } else if (code === CHAR_BACKSLASH) {
                escaped = true
            } else if (code === CHAR_DOUBLE_QUOTE) {
                const raw = this.text.substring(start, this.position)
                this.advance()
                return raw.indexOf("\\") < 0 ? raw : unescapeLiteral(raw)
            }
            this.advance()
        }
    }

    private stringExpr(value: string): UiExpr {
        const e = new UiExpr()
        e.kind = ExprKind.StringValue
        e.stringValue = value
        return e
    }

    private booleanExpr(value: boolean): UiExpr {
        const e = new UiExpr()
        e.kind = ExprKind.Bool
        e.booleanValue = value
        return e
    }

    /**
     * Where a node was read: the parser's cursor *before* the construct, which is
     * what a writer sees when they look at their own source. The node-building
     * parse functions are wrapped so the position comes from one place rather than
     * being remembered at each return.
     */
    private stampExpression(node: UiExpr, line: int, column: int): UiExpr {
        node.line = line
        node.column = column
        return node
    }

    private binary(kind: ExprKind, left: UiExpr, right: UiExpr): UiExpr {
        const e = new UiExpr()
        e.kind = kind
        e.left = left
        e.right = right
        // A binary expression begins where its left operand does — which is how
        // every composite node gets a position without the cursor being captured
        // and threaded through the precedence climbing.
        e.line = left.line
        e.column = left.column
        return e
    }

    // --- Scanning ---

    skipTrivia(): void {
        while (!this.atEnd()) {
            const code = this.peek()
            if (code === CHAR_SPACE || code === CHAR_TAB || code === CHAR_CR || code === CHAR_LF) {
                this.advance()
                continue
            }
            if (code === CHAR_SLASH && this.peekAt(this.position + 1) === CHAR_SLASH) {
                while (!this.atEnd() && this.peek() !== CHAR_LF) {
                    this.advance()
                }
                continue
            }
            if (code === CHAR_SLASH && this.peekAt(this.position + 1) === CHAR_STAR) {
                this.advance()
                this.advance()
                while (!this.atEnd()) {
                    if (this.peek() === CHAR_STAR && this.peekAt(this.position + 1) === CHAR_SLASH) {
                        this.advance()
                        this.advance()
                        break
                    }
                    this.advance()
                }
                continue
            }
            return
        }
    }

    private parseIdentifier(): string {
        this.skipTrivia()
        if (this.atEnd() || !isIdentifierStart(this.peek())) {
            throw this.error(`expected identifier but found '${this.currentChar()}'`)
        }
        const start = this.position
        while (!this.atEnd() && isIdentifierChar(this.peek())) {
            this.advance()
        }
        return this.text.substring(start, this.position)
    }

    private checkKeyword(word: string): boolean {
        this.skipTrivia()
        if (this.position + word.length > this.text.length) {
            return false
        }
        for (let i: int = 0; i < word.length; i++) {
            if (this.text.charCodeAt(this.position + i) !== word.charCodeAt(i)) {
                return false
            }
        }
        const after = this.position + word.length
        if (after < this.text.length && isIdentifierChar(this.text.charCodeAt(after))) {
            return false
        }
        return true
    }

    private expectKeyword(word: string): void {
        this.skipTrivia()
        if (!this.checkKeyword(word)) {
            throw this.error(`expected '${word}'`)
        }
        this.skipAhead(word.length)
    }

    private matchKeyword(word: string): boolean {
        this.skipTrivia()
        if (!this.checkKeyword(word)) {
            return false
        }
        this.skipAhead(word.length)
        return true
    }

    private checkPunct(punct: string): boolean {
        this.skipTrivia()
        return this.matchAhead(punct)
    }

    private matchPunct(punct: string): boolean {
        this.skipTrivia()
        if (!this.matchAhead(punct)) {
            return false
        }
        this.skipAhead(punct.length)
        return true
    }

    private expectPunct(punct: string): void {
        this.skipTrivia()
        if (!this.matchAhead(punct)) {
            throw this.error(`expected '${punct}' but found '${this.currentChar()}'`)
        }
        this.skipAhead(punct.length)
    }

    private expect(code: int, what: string): void {
        this.skipTrivia()
        if (this.atEnd()) {
            throw this.error(`expected ${what} but reached end of input`)
        }
        if (this.peek() !== code) {
            throw this.error(`expected ${what} but found '${this.currentChar()}'`)
        }
        this.advance()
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

    private peek(): int {
        return this.text.charCodeAt(this.position)
    }

    private peekAt(pos: int): int {
        if (pos >= this.text.length) {
            return -1
        }
        return this.text.charCodeAt(pos)
    }

    currentChar(): string {
        if (this.atEnd()) {
            return "(end of input)"
        }
        return this.text.substring(this.position, this.position + 1)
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

    atEnd(): boolean {
        return this.position >= this.text.length
    }

    private guardDepth(depth: int): void {
        if (depth > MAX_DEPTH) {
            throw this.error("view nesting is too deep")
        }
    }

    error(message: string): DealUiSyntaxError {
        return new DealUiSyntaxError(message, this.line, this.column)
    }
}
