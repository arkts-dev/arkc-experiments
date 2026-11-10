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

import { Token, TokenType, Lexer } from "./lexer"

/**
 * AST node types for the A2UI expression language.
 */

export enum ExprKind {
    LITERAL,        // number, string, boolean
    VARIABLE,       // $foo, $__dataModel.x
    BINARY,         // lhs op rhs
    UNARY,          // op operand
    TERNARY,        // cond ? then : else
    MEMBER_ACCESS,  // obj.prop
    INDEX_ACCESS,   // arr[index]
    FUNC_CALL,      // name(args)
    TEMPLATE_LITERAL, // backtick string with interpolation
    GROUPED,        // parenthesized sub-expression
}

export class Expr {
    kind: ExprKind
    value?: number | string | boolean
    name?: string
    op?: string
    left?: Expr
    right?: Expr
    cond?: Expr
    thenExpr?: Expr
    elseExpr?: Expr
    obj?: Expr
    index?: Expr
    args?: Expr[]
    callee?: Expr
    /** For TEMPLATE_LITERAL: raw template string with ${} markers */
    templateParts?: string[]
    /** For TEMPLATE_LITERAL: sub-expressions for each ${} */
    templateExprs?: Expr[]
    /** For GROUPED: the wrapped expression */
    groupedExpr?: Expr

    constructor(kind: ExprKind) {
        this.kind = kind
    }

    static literal(value: number | string | boolean): Expr {
        const e = new Expr(ExprKind.LITERAL)
        e.value = value
        return e
    }

    static nullLiteral(): Expr {
        const e = new Expr(ExprKind.LITERAL)
        // Leave value undefined — evalLiteral will detect and return Value.nullVal()
        return e
    }

    static variable(name: string): Expr {
        const e = new Expr(ExprKind.VARIABLE)
        e.name = name
        return e
    }

    static binary(op: string, left: Expr, right: Expr): Expr {
        const e = new Expr(ExprKind.BINARY)
        e.op = op
        e.left = left
        e.right = right
        return e
    }

    static unary(op: string, operand: Expr): Expr {
        const e = new Expr(ExprKind.UNARY)
        e.op = op
        e.left = operand
        return e
    }

    static ternary(cond: Expr, thenExpr: Expr, elseExpr: Expr): Expr {
        const e = new Expr(ExprKind.TERNARY)
        e.cond = cond
        e.thenExpr = thenExpr
        e.elseExpr = elseExpr
        return e
    }

    static memberAccess(obj: Expr, name: string): Expr {
        const e = new Expr(ExprKind.MEMBER_ACCESS)
        e.obj = obj
        e.name = name
        return e
    }

    static indexAccess(obj: Expr, index: Expr): Expr {
        const e = new Expr(ExprKind.INDEX_ACCESS)
        e.obj = obj
        e.index = index
        return e
    }

    static templateLiteral(parts: string[], exprs: Expr[]): Expr {
        const e = new Expr(ExprKind.TEMPLATE_LITERAL)
        e.templateParts = parts
        e.templateExprs = exprs
        return e
    }

    static grouped(inner: Expr): Expr {
        const e = new Expr(ExprKind.GROUPED)
        e.groupedExpr = inner
        return e
    }

    static funcCall(callee: Expr, args: Expr[]): Expr {
        const e = new Expr(ExprKind.FUNC_CALL)
        e.callee = callee
        e.args = args
        return e
    }
}

/** Recursive-descent parser with precedence climbing for A2UI {{ }} expressions. */
/** Rewrite ${/path} placeholders to __jsonPointer('/path') intrinsic calls */
function preprocessExpression(input: string): string {
    let result = input
    // Simple character-scan loop — find each ${...} and rewrite
    while (true) {
        let startIdx = -1
        for (let i = 0; i < result.length; i++) {
            if (result[i] === '$' && i + 1 < result.length && result[i + 1] === '{') {
                startIdx = i; break
            }
        }
        if (startIdx < 0) break
        let endIdx = -1
        for (let i = startIdx + 2; i < result.length; i++) {
            if (result[i] === '}') { endIdx = i; break }
        }
        if (endIdx < 0) break
        const path = result.substring(startIdx + 2, endIdx)
        // Escape single quotes to prevent expression injection via ${...} placeholders
        const escapedPath = path.split("'").join("\\'")
        const replacement = "__jsonPointer('" + escapedPath + "')"
        result = result.substring(0, startIdx) + replacement + result.substring(endIdx + 1)
    }
    return result
}

/** Check expression safety limits. Returns error message or empty string. */
export function checkExpressionSafety(input: string): string {
    if (input.length > 8192) return "Expression exceeds maximum length of 8192 characters"
    let depth = 0
    let maxDepth = 0
    let parenCount = 0
    for (let i = 0; i < input.length; i++) {
        const ch = input[i]
        if (ch === '(' || ch === '[') { depth++; if (depth > maxDepth) maxDepth = depth }
        if (ch === ')' || ch === ']') depth--
        if (ch === '(') parenCount++
    }
    // Parser nesting limit (bracket depth): conservative 20 to reject
    // pathologically nested expressions early.  The evaluator enforces its
    // own separate AST-depth limit of 200 (see evaluator.ets).
    if (maxDepth > 20) return "Expression nesting exceeds maximum depth of 20"
    if (parenCount > 200) return "Expression contains too many parentheses (max 200)"
    return ""
}

export class Parser {
    private tokens: Token[] = []
    private pos: int = 0
    private errorMsg: string = ""
    private maxDepth: int = 20
    private depth: int = 0

    constructor() {}

    /**
     * Parse an expression string (without the {{ }} delimiters).
     * Returns the AST root, or undefined on error.
     * On error, getError() returns the description.
     */
    parse(input: string): Expr | undefined {
        this.tokens = []
        this.pos = 0
        this.errorMsg = ""
        this.depth = 0

        // Safety check: validate expression length, nesting, and function call count
        const safetyError = checkExpressionSafety(input)
        if (safetyError.length > 0) {
            this.errorMsg = safetyError
            return undefined
        }

        // Pre-process: rewrite ${/path/to/data} placeholders into __jsonPointer calls
        const processed = preprocessExpression(input)
        const lexer = new Lexer(processed)
        this.tokens = lexer.tokenize()

        if (this.tokens.length === 1 && this.tokens[0].type === TokenType.ERROR) {
            this.errorMsg = lexer.getError()
            return undefined
        }

        try {
            const result = this.parseExpression(0)
            if (this.errorMsg !== "") {
                return undefined
            }
            // Consume remaining tokens — if there's something left besides EOF, report error
            // but for expression compatibility, just ignore trailing stuff
            return result
        } catch (e) {
            this.errorMsg = "Expression parse error"
            return undefined
        }
    }

    getError(): string {
        return this.errorMsg
    }

    // --- Precedence table ---

    private getPrecedence(type: TokenType): int {
        switch (type) {
            // Higher number = higher precedence (binds tighter)
            case TokenType.STAR:
            case TokenType.SLASH:
            case TokenType.PERCENT:     return 60
            case TokenType.PLUS:
            case TokenType.MINUS:       return 50
            case TokenType.LT:
            case TokenType.GT:
            case TokenType.LT_EQ:
            case TokenType.GT_EQ:       return 40
            case TokenType.EQ2:
            case TokenType.BANG_EQ:     return 30
            case TokenType.AMPERSAND2:  return 20
            case TokenType.PIPE2:       return 10
            case TokenType.QUESTION:    return 1   // ternary (lowest)
            default:                    return -1
        }
    }

    // --- Main expression loop (precedence climbing) ---

    private parseExpression(minPrec: int): Expr | undefined {
        this.depth++
        if (this.depth > this.maxDepth) {
            this.errorMsg = "Expression nesting exceeds maximum depth of 20"
            return undefined
        }

        // Parse prefix
        let left = this.parsePrefix()
        if (left === undefined) return undefined

        // Handle postfix operators (. [] ()) after prefix
        const postfixLeft = this.parsePostfix(left)
        if (postfixLeft === undefined) return undefined
        left = postfixLeft

        // Consume infix operators while they have sufficient precedence
        while (true) {
            const tok = this.peek()
            const prec = this.getPrecedence(tok.type)
            if (prec < 0 || prec < minPrec) break

            if (tok.type === TokenType.QUESTION) {
                // Ternary — special case: right-associative
                left = this.parseTernary(left as Expr)
                if (left === undefined) return undefined
            } else {
                this.advance()
                const rightExpr = this.parseExpression(prec + 1)
                if (rightExpr === undefined) return undefined
                left = Expr.binary(tok.lexeme, left as Expr, rightExpr)
                // Postfix (., []) can follow a binary expression
                const pf = this.parsePostfix(left)
                if (pf === undefined) return undefined
                left = pf
            }
        }

        this.depth--
        return left
    }

    // --- Prefix parsing ---

    private parsePrefix(): Expr | undefined {
        const tok = this.advance()

        switch (tok.type) {
            case TokenType.NUMBER:
                return Expr.literal(tok.value as number)

            case TokenType.STRING:
                return Expr.literal(tok.value as string)

            case TokenType.TRUE:
                return Expr.literal(true)

            case TokenType.FALSE:
                return Expr.literal(false)

            case TokenType.NULL:
                return Expr.nullLiteral()

            case TokenType.IDENTIFIER: {
                const name = tok.value as string
                // Check for function call: identifier followed by (
                if (this.peek().type === TokenType.LPAREN) {
                    return this.parseFuncCall(name)
                }
                return Expr.variable(name)
            }

            case TokenType.MINUS:
                // Unary minus — binds tighter than all binary operators
                {
                    const operand = this.parseExpression(70)
                    if (operand === undefined) return undefined
                    return Expr.unary("-", operand)
                }

            case TokenType.BANG:
                // Logical not — binds tighter than all binary operators
                {
                    const operand = this.parseExpression(70)
                    if (operand === undefined) return undefined
                    return Expr.unary("!", operand)
                }

            case TokenType.LPAREN:
                // Grouping
                {
                    const expr = this.parseExpression(0)
                    if (expr === undefined) return undefined
                    if (this.peek().type !== TokenType.RPAREN) {
                        this.errorMsg = "Expected ')'"
                        return undefined
                    }
                    this.advance() // consume )
                    return Expr.grouped(expr)
                }

            case TokenType.LBRACKET:
                // Array literal? Not currently supported in spec
                this.errorMsg = "Unexpected '['"
                return undefined

            case TokenType.BACKTICK_STRING:
                // Template literal — currently returns as a plain string value
                // Full ${} interpolation parsing is a future enhancement
                return Expr.literal(tok.value as string)

            default:
                this.errorMsg = `Unexpected token: ${tok.lexeme} (${tok.type})`
                return undefined
        }
    }

    // --- Function call: name(args) ---

    private parseFuncCall(name: string): Expr | undefined {
        this.advance() // consume (
        const args: Expr[] = []

        if (this.peek().type !== TokenType.RPAREN) {
            while (true) {
                const arg = this.parseExpression(0)
                if (arg === undefined) return undefined
                args.push(arg)
                if (this.peek().type === TokenType.RPAREN) break
                if (this.peek().type !== TokenType.COMMA) {
                    this.errorMsg = "Expected ',' or ')' in function call"
                    return undefined
                }
                this.advance() // consume ,
            }
        }

        if (this.peek().type !== TokenType.RPAREN) {
            this.errorMsg = "Expected ')' after function arguments"
            return undefined
        }
        this.advance() // consume )

        // Handle subsequent postfix operations
        const pfResult = this.parsePostfix(Expr.funcCall(Expr.variable(name), args))
        if (pfResult === undefined) return undefined
        return pfResult
    }

    // --- Postfix: . member access, [ index access ], function calls ---

    private parsePostfix(left: Expr): Expr | undefined {
        while (true) {
            const tok = this.peek()
            if (tok.type === TokenType.DOT) {
                this.advance() // consume .
                if (this.peek().type !== TokenType.IDENTIFIER) {
                    this.errorMsg = "Expected property name after '.'"
                    return undefined
                }
                const nameTok = this.advance()
                left = Expr.memberAccess(left, nameTok.value as string)
            } else if (tok.type === TokenType.LBRACKET) {
                this.advance() // consume [
                const index = this.parseExpression(0)
                if (index === undefined) return left
                if (this.peek().type !== TokenType.RBRACKET) {
                    this.errorMsg = "Expected ']' after index"
                    return left
                }
                this.advance() // consume ]
                left = Expr.indexAccess(left, index)
            } else {
                break
            }
        }
        return left
    }

    // --- Ternary: cond ? then : else ---

    private parseTernary(cond: Expr): Expr | undefined {
        this.advance() // consume ?
        const thenExpr = this.parseExpression(0)
        if (thenExpr === undefined) return undefined
        if (this.peek().type !== TokenType.COLON) {
            this.errorMsg = "Expected ':' in ternary expression"
            return undefined
        }
        this.advance() // consume :
        const elseExpr = this.parseExpression(0)
        if (elseExpr === undefined) return undefined
        return Expr.ternary(cond, thenExpr, elseExpr)
    }

    // --- Token helpers ---

    private peek(): Token {
        if (this.pos >= this.tokens.length) {
            return new Token(TokenType.EOF)
        }
        return this.tokens[this.pos]
    }

    private advance(): Token {
        const tok = this.peek()
        this.pos++
        return tok
    }
}
