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
import { Lexer, Token, TokenKind } from "./lexer"
import { ModuleAst, Expr, ExprKind, FunctionDecl, ExternDecl, Param, Stmt, StmtKind } from "./ast"
import { parseValueType, ValueType } from "./types"

class Parser {
    private tokens: Token[]
    private at: int = 0

    constructor(tokens: Token[]) {
        this.tokens = tokens
    }

    static parse(source: string): ModuleAst {
        const parser = new Parser(Lexer.tokenize(source))
        return parser.parseModule()
    }

    private peek(): Token {
        return this.tokens[this.at]
    }

    private advance(): Token {
        const token = this.tokens[this.at]
        if (token.kind !== TokenKind.End) {
            this.at = this.at + 1
        }
        return token
    }

    private check(text: string): boolean {
        const token = this.peek()
        return token.kind === TokenKind.Punctuation && token.text === text
    }

    private checkKeyword(text: string): boolean {
        const token = this.peek()
        return token.kind === TokenKind.Identifier && token.text === text
    }

    private match(text: string): boolean {
        if (this.check(text)) {
            this.advance()
            return true
        }
        return false
    }

    private expect(text: string): Token {
        if (!this.check(text)) {
            const token = this.peek()
            throw new ExtensionError("parse", `expected '${text}' but found '${describe(token)}'`, token.line, token.column)
        }
        return this.advance()
    }

    private expectIdentifier(what: string): Token {
        const token = this.peek()
        if (token.kind !== TokenKind.Identifier) {
            throw new ExtensionError("parse", `expected ${what} but found '${describe(token)}'`, token.line, token.column)
        }
        return this.advance()
    }

    private parseModule(): ModuleAst {
        const moduleAst = new ModuleAst()
        while (this.checkKeyword("module")) {
            this.advance()
            moduleAst.name = this.expectIdentifier("module name").text
        }
        if (moduleAst.name === "") {
            const token = this.peek()
            throw new ExtensionError("parse", "expected 'module <name>' at the top of the file", token.line, token.column)
        }
        while (this.peek().kind !== TokenKind.End) {
            if (this.checkKeyword("extern")) {
                moduleAst.externs.push(this.parseExtern())
            } else if (this.checkKeyword("fn")) {
                moduleAst.functions.push(this.parseFunction())
            } else {
                const token = this.peek()
                throw new ExtensionError("parse", `expected 'extern' or 'fn' but found '${describe(token)}'`, token.line, token.column)
            }
        }
        if (moduleAst.functions.length === 0) {
            throw new ExtensionError("parse", "module declares no functions — nothing would be callable", 1, 1)
        }
        return moduleAst
    }

    private parseExtern(): ExternDecl {
        const keyword = this.advance()   // the 'extern' keyword
        const decl = new ExternDecl()
        decl.line = keyword.line
        decl.column = keyword.column
        decl.name = this.expectIdentifier("host function name").text
        const params = this.parseParams()
        decl.params = params
        this.expect("->")
        const returnToken = this.peek()
        decl.returnType = parseValueType(this.expectIdentifier("return type").text, returnToken.line, returnToken.column)
        this.expect("=")
        const symbolToken = this.peek()
        if (symbolToken.kind !== TokenKind.StringLiteral) {
            throw new ExtensionError("parse", "expected a quoted 'record.method' symbol after '='", symbolToken.line, symbolToken.column)
        }
        this.advance()
        decl.symbol = symbolToken.stringValue
        return decl
    }

    private parseFunction(): FunctionDecl {
        const keyword = this.advance()   // the 'fn' keyword
        const decl = new FunctionDecl()
        decl.line = keyword.line
        decl.column = keyword.column
        decl.name = this.expectIdentifier("function name").text
        decl.params = this.parseParams()
        this.expect("->")
        const returnToken = this.peek()
        decl.returnType = parseValueType(this.expectIdentifier("return type").text, returnToken.line, returnToken.column)
        this.expect("{")
        decl.body = this.parseBlock()
        return decl
    }

    private parseParams(): Param[] {
        this.expect("(")
        const params: Param[] = []
        if (this.match(")")) {
            return params
        }
        while (true) {
            const nameToken = this.expectIdentifier("parameter name")
            this.expect(":")
            const typeToken = this.peek()
            const type = parseValueType(this.expectIdentifier("parameter type").text, typeToken.line, typeToken.column)
            for (const existing of params) {
                if (existing.name === nameToken.text) {
                    throw new ExtensionError("parse", `duplicate parameter '${nameToken.text}'`, nameToken.line, nameToken.column)
                }
            }
            params.push(new Param(nameToken.text, type))
            if (this.match(")")) {
                return params
            }
            this.expect(",")
        }
    }

    private parseBlock(): Stmt[] {
        const statements: Stmt[] = []
        while (!this.check("}")) {
            if (this.peek().kind === TokenKind.End) {
                const token = this.peek()
                throw new ExtensionError("parse", "unterminated block — missing '}'", token.line, token.column)
            }
            statements.push(this.parseStatement())
        }
        this.expect("}")
        return statements
    }

    private parseStatement(): Stmt {
        const token = this.peek()
        if (this.checkKeyword("let")) {
            this.advance()
            const stmt = new Stmt()
            stmt.kind = StmtKind.Let
            stmt.line = token.line
            stmt.column = token.column
            stmt.name = this.expectIdentifier("variable name").text
            this.expect("=")
            stmt.value = this.parseExpression()
            return stmt
        }
        if (this.checkKeyword("if")) {
            this.advance()
            const stmt = new Stmt()
            stmt.kind = StmtKind.If
            stmt.line = token.line
            stmt.column = token.column
            stmt.condition = this.parseExpression()
            this.expect("{")
            stmt.body = this.parseBlock()
            if (this.checkKeyword("else")) {
                this.advance()
                this.expect("{")
                stmt.elseBody = this.parseBlock()
            }
            return stmt
        }
        if (this.checkKeyword("while")) {
            this.advance()
            const stmt = new Stmt()
            stmt.kind = StmtKind.While
            stmt.line = token.line
            stmt.column = token.column
            stmt.condition = this.parseExpression()
            const condition = stmt.condition
            if (condition !== undefined && condition.kind === ExprKind.BoolLiteral && condition.boolValue) {
                throw new ExtensionError("parse", "'while true' is rejected: extensions must terminate", token.line, token.column)
            }
            this.expect("{")
            stmt.body = this.parseBlock()
            return stmt
        }
        if (this.checkKeyword("return")) {
            this.advance()
            const stmt = new Stmt()
            stmt.kind = StmtKind.Return
            stmt.line = token.line
            stmt.column = token.column
            if (!this.check("}")) {
                stmt.value = this.parseExpression()
            }
            return stmt
        }

        const expression = this.parseExpression()
        const stmt = new Stmt()
        stmt.line = token.line
        stmt.column = token.column
        if (this.match("=")) {
            if (expression.kind !== ExprKind.Identifier) {
                throw new ExtensionError("assign", "only a variable can be assigned to", token.line, token.column)
            }
            stmt.kind = StmtKind.Assign
            stmt.name = expression.name
            stmt.value = this.parseExpression()
            return stmt
        }
        if (expression.kind !== ExprKind.Call) {
            throw new ExtensionError("parse", "this expression has no effect; only calls may stand alone", token.line, token.column)
        }
        stmt.kind = StmtKind.Expression
        stmt.value = expression
        return stmt
    }

    private parseExpression(): Expr {
        return this.parseOr()
    }

    private parseOr(): Expr {
        let left = this.parseAnd()
        while (this.check("||")) {
            const token = this.advance()
            const right = this.parseAnd()
            left = binary(token.text, left, right, token)
        }
        return left
    }

    private parseAnd(): Expr {
        let left = this.parseComparison()
        while (this.check("&&")) {
            const token = this.advance()
            const right = this.parseComparison()
            left = binary(token.text, left, right, token)
        }
        return left
    }

    private parseComparison(): Expr {
        const left = this.parseSum()
        for (const op of ["<=", ">=", "==", "!=", "<", ">"]) {
            if (this.check(op)) {
                const token = this.advance()
                return binary(token.text, left, this.parseSum(), token)
            }
        }
        return left
    }

    private parseSum(): Expr {
        let left = this.parseTerm()
        while (this.check("+") || this.check("-")) {
            const token = this.advance()
            left = binary(token.text, left, this.parseTerm(), token)
        }
        return left
    }

    private parseTerm(): Expr {
        let left = this.parseUnary()
        while (this.check("*") || this.check("/") || this.check("%")) {
            const token = this.advance()
            left = binary(token.text, left, this.parseUnary(), token)
        }
        return left
    }

    private parseUnary(): Expr {
        if (this.check("-") || this.check("!")) {
            const token = this.advance()
            const expression = new Expr()
            expression.kind = ExprKind.Unary
            expression.op = token.text
            expression.line = token.line
            expression.column = token.column
            expression.operand = this.parseUnary()
            return expression
        }
        return this.parsePrimary()
    }

    private parsePrimary(): Expr {
        const token = this.peek()
        if (token.kind === TokenKind.IntLiteral || token.kind === TokenKind.LongLiteral
            || token.kind === TokenKind.FloatLiteral) {
            this.advance()
            const expression = new Expr()
            expression.line = token.line
            expression.column = token.column
            if (token.kind === TokenKind.IntLiteral) {
                expression.kind = ExprKind.IntLiteral
                expression.intValue = token.intValue
            } else if (token.kind === TokenKind.LongLiteral) {
                expression.kind = ExprKind.LongLiteral
                expression.longValue = token.longValue
            } else {
                expression.kind = ExprKind.FloatLiteral
                expression.floatValue = token.floatValue
            }
            return expression
        }
        if (token.kind === TokenKind.StringLiteral) {
            this.advance()
            const expression = new Expr()
            expression.kind = ExprKind.StringLiteral
            expression.stringValue = token.stringValue
            expression.line = token.line
            expression.column = token.column
            return expression
        }
        if (this.check("(")) {
            this.advance()
            const inner = this.parseExpression()
            this.expect(")")
            return inner
        }
        if (token.kind === TokenKind.Identifier) {
            this.advance()
            if (token.text === "true" || token.text === "false") {
                const literal = new Expr()
                literal.kind = ExprKind.BoolLiteral
                literal.boolValue = token.text === "true"
                literal.line = token.line
                literal.column = token.column
                return literal
            }
            if (this.check("(")) {
                const call = new Expr()
                call.kind = ExprKind.Call
                call.name = token.text
                call.line = token.line
                call.column = token.column
                call.args = this.parseArguments()
                return call
            }
            const identifier = new Expr()
            identifier.kind = ExprKind.Identifier
            identifier.name = token.text
            identifier.line = token.line
            identifier.column = token.column
            return identifier
        }
        throw new ExtensionError("parse", `unexpected '${describe(token)}'`, token.line, token.column)
    }

    private parseArguments(): Expr[] {
        this.expect("(")
        const args: Expr[] = []
        if (this.match(")")) {
            return args
        }
        while (true) {
            args.push(this.parseExpression())
            if (this.match(")")) {
                return args
            }
            this.expect(",")
        }
    }
}

function binary(op: string, left: Expr, right: Expr, token: Token): Expr {
    const expression = new Expr()
    expression.kind = ExprKind.Binary
    expression.op = op
    expression.left = left
    expression.right = right
    expression.line = token.line
    expression.column = token.column
    return expression
}

function describe(token: Token): string {
    if (token.kind === TokenKind.End) return "end of file"
    return token.text
}

export function parseExtension(source: string): ModuleAst {
    return Parser.parse(source)
}
