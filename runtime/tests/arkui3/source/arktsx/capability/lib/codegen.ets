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
import { ModuleAst, Expr, ExprKind, FunctionDecl, ExternDecl, Stmt, StmtKind, Param } from "./ast"
import { ValueType, pandasmType, typeName } from "./types"
import { ExtensionHost, HostFunction, joinTypes } from "./host"

/**
 * Registers, the one subtle thing in this file. Measured, not assumed: the
 * assembler package asserts both halves of this in `hostcall.test.ets`
 * ("D: parameters are read by name" and "D: a numeric v-register never names a
 * parameter").
 *
 *  - A parameter is addressed by its **name** (`a0`, `a1`, ...). A numeric
 *    `vN` never denotes a parameter: parameter registers sit *above* every
 *    v-register, and the assembler derives the local count as `maxVreg + 1`.
 *    Writing `mov v0, v1` expecting the first parameter therefore reads an
 *    uninitialised local, and the VM's verifier rejects the class.
 *  - So the prologue copies each parameter from its name into a slot, and after
 *    that no instruction mentions a parameter name again:
 *
 *        mov v<slot>, a<i>
 *
 *  - Slots are assigned before any code is generated (params first, then every
 *    `let`), so a variable's register never moves. Temporaries live above the
 *    slots and are reused per statement.
 */
class ValueRef {
    readonly register: int
    readonly type: ValueType

    constructor(register: int, type: ValueType) {
        this.register = register
        this.type = type
    }
}

class FunctionCompiler {
    private fn: FunctionDecl
    private moduleAst: ModuleAst
    private host: ExtensionHost
    private recordName: string
    private lines: string[] = []
    private slotOf: Map<string, int> = new Map<string, int>()
    private typeOf: Map<string, ValueType> = new Map<string, ValueType>()
    private slotCount: int = 0
    private temps: int = 0
    private labelCount: int = 0
    private usedExterns: ExternDecl[] = []

    constructor(fn: FunctionDecl, moduleAst: ModuleAst, host: ExtensionHost, recordName: string) {
        this.fn = fn
        this.moduleAst = moduleAst
        this.host = host
        this.recordName = recordName
    }

    externsUsed(): ExternDecl[] {
        return this.usedExterns
    }

    compile(): string[] {
        this.declareSlots()
        for (const statement of this.fn.body) {
            this.compileStatement(statement)
        }
        if (this.fn.returnType !== ValueType.VOID && !definitelyReturns(this.fn.body)) {
            throw new ExtensionError("check",
                `function '${this.fn.name}' returns ${typeName(this.fn.returnType)} but no path is guaranteed to return a value ` +
                `(end it with 'return', or make both branches of an 'if'/'else' return)`,
                this.fn.line, this.fn.column)
        }
        this.emitFallthrough()

        const prologue: string[] = []
        for (let i = 0; i < this.fn.params.length; i++) {
            prologue.push(`\t${moveOp(this.fn.params[i].type)} v${i}, a${i}`)
        }

        const header = `.function ${pandasmType(this.fn.returnType)} ${this.recordName}.${this.fn.name}(${paramList(this.fn.params)}) <static, access.function=public> {`
        const body: string[] = [header]
        for (const line of prologue) body.push(line)
        for (const line of this.lines) body.push(line)
        body.push("}")
        body.push("")
        return body
    }

    /** Slots are assigned before any code is generated, so a slot never moves. */
    private declareSlots(): void {
        for (const param of this.fn.params) {
            this.declare(param.name, param.type, this.fn.line, this.fn.column)
        }
        this.collectLets(this.fn.body)
        this.temps = 0
    }

    private collectLets(statements: Stmt[]): void {
        for (const statement of statements) {
            if (statement.kind === StmtKind.Let) {
                const value = statement.value
                if (value === undefined) {
                    throw new ExtensionError("check", `'let ${statement.name}' has no value`, statement.line, statement.column)
                }
                this.declare(statement.name, this.typeOfExpression(value), statement.line, statement.column)
            }
            this.collectLets(statement.body)
            this.collectLets(statement.elseBody)
        }
    }

    private declare(name: string, type: ValueType, line: int, column: int): void {
        if (this.slotOf.has(name)) {
            throw new ExtensionError("check", `'${name}' is already declared`, line, column)
        }
        this.slotOf.set(name, this.slotCount)
        this.typeOf.set(name, type)
        this.slotCount = this.slotCount + 1
    }

    /** Temporaries are reused per statement, so each one lives only as long as its expression. */
    private allocTemp(): int {
        const index = this.temps
        this.temps = this.temps + 1
        return this.slotCount + index
    }

    private nextLabel(): string {
        this.labelCount = this.labelCount + 1
        return `L${this.labelCount}`
    }

    private emit(line: string): void {
        this.lines.push("\t" + line)
    }

    private emitLabel(label: string): void {
        this.lines.push(label + ":")
    }

    private emitFallthrough(): void {
        if (this.fn.returnType === ValueType.VOID) {
            this.emit("return.void")
            return
        }
        // Unreachable when the source ends in a return (checked above), but it
        // keeps every emitted function well-formed no matter what.
        this.emit(`ldai 0`)
        this.emit(returnOp(this.fn.returnType))
    }

    // --- statements -------------------------------------------------------

    private compileStatement(statement: Stmt): void {
        this.temps = 0
        switch (statement.kind) {
            case StmtKind.Let:
            case StmtKind.Assign: {
                const value = statement.value
                if (value === undefined) {
                    throw new ExtensionError("check", `'${statement.name}' has no value`, statement.line, statement.column)
                }
                const slot = this.slotOf.get(statement.name)
                if (slot === undefined) {
                    throw new ExtensionError("check", `unknown variable '${statement.name}'`, statement.line, statement.column)
                }
                const expected = this.typeOf.get(statement.name)
                const compiled = this.compileExpression(value)
                if (expected !== undefined && compiled.type !== expected) {
                    throw new ExtensionError("check",
                        `'${statement.name}' is ${typeName(expected)}, assigned ${typeName(compiled.type)}`,
                        statement.line, statement.column)
                }
                this.emit(`mov${opSuffix(compiled.type)} v${slot}, v${compiled.register}`)
                return
            }
            case StmtKind.Expression: {
                const value = statement.value
                if (value === undefined || value.kind !== ExprKind.Call) {
                    throw new ExtensionError("check", "expected a call", statement.line, statement.column)
                }
                this.compileCall(value, false)
                return
            }
            case StmtKind.Return: {
                const value = statement.value
                if (value === undefined) {
                    if (this.fn.returnType !== ValueType.VOID) {
                        throw new ExtensionError("check",
                            `function '${this.fn.name}' returns ${typeName(this.fn.returnType)}, but this returns nothing`,
                            statement.line, statement.column)
                    }
                    this.emit("return.void")
                    return
                }
                if (this.fn.returnType === ValueType.VOID) {
                    throw new ExtensionError("check", "a void function cannot return a value", statement.line, statement.column)
                }
                const compiled = this.compileExpression(value)
                if (compiled.type !== this.fn.returnType) {
                    throw new ExtensionError("check",
                        `function '${this.fn.name}' returns ${typeName(this.fn.returnType)}, returned ${typeName(compiled.type)}`,
                        statement.line, statement.column)
                }
                this.emit(`lda${opSuffix(compiled.type)} v${compiled.register}`)
                this.emit(returnOp(compiled.type))
                return
            }
            case StmtKind.If: {
                const condition = statement.condition
                if (condition === undefined) {
                    throw new ExtensionError("check", "'if' has no condition", statement.line, statement.column)
                }
                const compiled = this.compileExpression(condition)
                this.requireType(compiled, ValueType.BOOL, "'if' condition", statement.line, statement.column)
                const elseLabel = this.nextLabel()
                const endLabel = this.nextLabel()
                this.emit(`lda v${compiled.register}`)
                this.emit(`jeqz ${elseLabel}`)
                for (const inner of statement.body) {
                    this.compileStatement(inner)
                }
                if (statement.elseBody.length > 0) {
                    this.emit(`jmp ${endLabel}`)
                    this.emitLabel(elseLabel)
                    for (const inner of statement.elseBody) {
                        this.compileStatement(inner)
                    }
                    this.emitLabel(endLabel)
                } else {
                    this.emitLabel(elseLabel)
                }
                return
            }
            case StmtKind.While: {
                const condition = statement.condition
                if (condition === undefined) {
                    throw new ExtensionError("check", "'while' has no condition", statement.line, statement.column)
                }
                const topLabel = this.nextLabel()
                const endLabel = this.nextLabel()
                this.emitLabel(topLabel)
                const compiled = this.compileExpression(condition)
                this.requireType(compiled, ValueType.BOOL, "'while' condition", statement.line, statement.column)
                this.emit(`lda v${compiled.register}`)
                this.emit(`jeqz ${endLabel}`)
                for (const inner of statement.body) {
                    this.compileStatement(inner)
                }
                this.emit(`jmp ${topLabel}`)
                this.emitLabel(endLabel)
                return
            }
            default:
                throw new ExtensionError("check", "unsupported statement", statement.line, statement.column)
        }
    }

    // --- expressions ------------------------------------------------------

    private compileExpression(expression: Expr): ValueRef {
        switch (expression.kind) {
            case ExprKind.IntLiteral: {
                const target = this.allocTemp()
                this.emit(`ldai ${expression.intValue}`)
                this.emit(`sta v${target}`)
                return new ValueRef(target, ValueType.I32)
            }
            case ExprKind.LongLiteral: {
                const target = this.allocTemp()
                this.emit(`ldai.64 ${expression.longValue}`)
                this.emit(`sta.64 v${target}`)
                return new ValueRef(target, ValueType.I64)
            }
            case ExprKind.FloatLiteral: {
                const target = this.allocTemp()
                this.emit(`fldai.64 ${floatLiteralText(expression.floatValue)}`)
                this.emit(`sta.64 v${target}`)
                return new ValueRef(target, ValueType.F64)
            }
            case ExprKind.StringLiteral: {
                const target = this.allocTemp()
                this.emit(`lda.str "${escapeString(expression.stringValue)}"`)
                this.emit(`sta.obj v${target}`)
                return new ValueRef(target, ValueType.STRING)
            }
            case ExprKind.BoolLiteral: {
                const target = this.allocTemp()
                this.emit(`ldai ${expression.boolValue ? 1 : 0}`)
                this.emit(`sta v${target}`)
                return new ValueRef(target, ValueType.BOOL)
            }
            case ExprKind.Identifier: {
                const slot = this.slotOf.get(expression.name)
                const type = this.typeOf.get(expression.name)
                if (slot === undefined || type === undefined) {
                    throw new ExtensionError("check", `unknown variable '${expression.name}'`, expression.line, expression.column)
                }
                return new ValueRef(slot, type)
            }
            case ExprKind.Unary:
                return this.compileUnary(expression)
            case ExprKind.Binary:
                return this.compileBinary(expression)
            case ExprKind.Call:
                return this.compileCall(expression, true)
            default:
                throw new ExtensionError("check", "unsupported expression", expression.line, expression.column)
        }
    }

    /** The same literal, emitted for an i64 context. */
    private compileIntLiteralAsLong(expression: Expr): ValueRef {
        const target = this.allocTemp()
        this.emit(`ldai.64 ${expression.intValue}`)
        this.emit(`sta.64 v${target}`)
        return new ValueRef(target, ValueType.I64)
    }

    private compileUnary(expression: Expr): ValueRef {
        const operand = expression.operand
        if (operand === undefined) {
            throw new ExtensionError("check", `'${expression.op}' has no operand`, expression.line, expression.column)
        }
        if (expression.op === "!") {
            const value = this.compileExpression(operand)
            this.requireType(value, ValueType.BOOL, "'!' operand", expression.line, expression.column)
            const target = this.allocTemp()
            const trueLabel = this.nextLabel()
            const endLabel = this.nextLabel()
            this.emit(`lda v${value.register}`)
            this.emit(`jeqz ${trueLabel}`)
            this.emit("ldai 0")
            this.emit(`sta v${target}`)
            this.emit(`jmp ${endLabel}`)
            this.emitLabel(trueLabel)
            this.emit("ldai 1")
            this.emit(`sta v${target}`)
            this.emitLabel(endLabel)
            return new ValueRef(target, ValueType.BOOL)
        }
        // Negation is `0 - x` rather than `neg`/`fneg.64`: the accumulator form
        // is unambiguous across both types and does not depend on how those two
        // opcodes take their operand.
        const value = this.compileExpression(operand)
        if (!isNumericType(value.type)) {
            throw new ExtensionError("check", `'-' needs a number, found ${typeName(value.type)}`, expression.line, expression.column)
        }
        const target = this.allocTemp()
        if (value.type === ValueType.F64) {
            this.emit("fldai.64 0.0")
            this.emit(`fsub2.64 v${value.register}`)
            this.emit(`sta.64 v${target}`)
        } else if (value.type === ValueType.I64) {
            this.emit("ldai.64 0")
            this.emit(`sub2.64 v${value.register}`)
            this.emit(`sta.64 v${target}`)
        } else {
            this.emit("ldai 0")
            this.emit(`sub2 v${value.register}`)
            this.emit(`sta v${target}`)
        }
        return new ValueRef(target, value.type)
    }

    private compileBinary(expression: Expr): ValueRef {
        const leftExpr = expression.left
        const rightExpr = expression.right
        if (leftExpr === undefined || rightExpr === undefined) {
            throw new ExtensionError("check", `'${expression.op}' needs two operands`, expression.line, expression.column)
        }
        const op = expression.op

        if (op === "&&" || op === "||") {
            return this.compileLogical(expression, leftExpr, rightExpr, op)
        }

        // An integer literal has no width of its own until it is used, so it
        // takes the width of the other operand (`x * 3` where x is i64). A
        // variable never adapts: "no implicit conversions" is about values that
        // already have a type.
        const leftType = this.typeOfExpression(leftExpr)
        const rightType = this.typeOfExpression(rightExpr)
        const adaptLeft = leftExpr.kind === ExprKind.IntLiteral
            && leftType === ValueType.I32 && rightType === ValueType.I64
        const adaptRight = rightExpr.kind === ExprKind.IntLiteral
            && rightType === ValueType.I32 && leftType === ValueType.I64
        const left = adaptLeft ? this.compileIntLiteralAsLong(leftExpr) : this.compileExpression(leftExpr)
        const right = adaptRight ? this.compileIntLiteralAsLong(rightExpr) : this.compileExpression(rightExpr)

        if (isComparison(op)) {
            if (left.type !== right.type) {
                throw new ExtensionError("check",
                    `cannot compare ${typeName(left.type)} with ${typeName(right.type)}`,
                    expression.line, expression.column)
            }
            if (left.type === ValueType.STRING) {
                throw new ExtensionError("check",
                    "string comparison is not supported yet — compare lengths or return the string to the host",
                    expression.line, expression.column)
            }
            if (left.type === ValueType.BOOL && op !== "==" && op !== "!=") {
                throw new ExtensionError("check", `'${op}' needs numbers, found bool`, expression.line, expression.column)
            }
            const target = this.allocTemp()
            const trueLabel = this.nextLabel()
            const endLabel = this.nextLabel()
            if (left.type === ValueType.F64) {
                this.emit(`lda.64 v${left.register}`)
                this.emit(`fcmpl.64 v${right.register}`)
                this.emit(`${floatBranch(op)} ${trueLabel}`)
            } else if (left.type === ValueType.I64) {
                this.emit(`lda.64 v${left.register}`)
                this.emit(`cmp.64 v${right.register}`)
                this.emit(`${floatBranch(op)} ${trueLabel}`)
            } else {
                this.emit(`lda v${left.register}`)
                this.emit(`${intBranch(op)} v${right.register}, ${trueLabel}`)
            }
            this.emit("ldai 0")
            this.emit(`sta v${target}`)
            this.emit(`jmp ${endLabel}`)
            this.emitLabel(trueLabel)
            this.emit("ldai 1")
            this.emit(`sta v${target}`)
            this.emitLabel(endLabel)
            return new ValueRef(target, ValueType.BOOL)
        }

        if (!isNumericType(left.type) || !isNumericType(right.type)) {
            throw new ExtensionError("check",
                `'${op}' needs numbers, found ${typeName(left.type)} and ${typeName(right.type)}`,
                expression.line, expression.column)
        }
        if (left.type !== right.type) {
            throw new ExtensionError("check",
                `'${op}' needs two ${typeName(left.type)}s, found ${typeName(left.type)} and ${typeName(right.type)} (no implicit conversions)`,
                expression.line, expression.column)
        }
        const target = this.allocTemp()
        this.emit(`lda${opSuffix(left.type)} v${left.register}`)
        this.emit(`${arithmeticOp(op, left.type)} v${right.register}`)
        this.emit(`sta${opSuffix(left.type)} v${target}`)
        return new ValueRef(target, left.type)
    }

    /** Short-circuit: the right operand is compiled *behind* the left's test. */
    private compileLogical(expression: Expr, leftExpr: Expr, rightExpr: Expr, op: string): ValueRef {
        const left = this.compileExpression(leftExpr)
        this.requireType(left, ValueType.BOOL, `'${op}' operand`, expression.line, expression.column)
        const target = this.allocTemp()
        const decisiveLabel = this.nextLabel()
        const endLabel = this.nextLabel()
        this.emit(`lda v${left.register}`)
        this.emit(op === "&&" ? `jeqz ${decisiveLabel}` : `jnez ${decisiveLabel}`)
        const right = this.compileExpression(rightExpr)
        this.requireType(right, ValueType.BOOL, `'${op}' operand`, expression.line, expression.column)
        this.emit(`lda v${right.register}`)
        this.emit(op === "&&" ? `jeqz ${decisiveLabel}` : `jnez ${decisiveLabel}`)
        this.emit(`ldai ${op === "&&" ? 1 : 0}`)
        this.emit(`sta v${target}`)
        this.emit(`jmp ${endLabel}`)
        this.emitLabel(decisiveLabel)
        this.emit(`ldai ${op === "&&" ? 0 : 1}`)
        this.emit(`sta v${target}`)
        this.emitLabel(endLabel)
        return new ValueRef(target, ValueType.BOOL)
    }

    private compileCall(expression: Expr, wantsValue: boolean): ValueRef {
        const local = this.moduleAst.functionNamed(expression.name)
        const external = local === undefined ? this.moduleAst.externNamed(expression.name) : undefined

        if (local === undefined && external === undefined) {
            throw new ExtensionError("check",
                `'${expression.name}' is not declared — a module function or an 'extern' the host granted`,
                expression.line, expression.column)
        }

        let paramTypes: ValueType[] = []
        let returnType = ValueType.VOID
        let symbol = ""
        if (local !== undefined) {
            for (const param of local.params) paramTypes.push(param.type)
            returnType = local.returnType
            symbol = `${this.recordName}.${local.name}`
        } else {
            const granted = this.host.check(external)
            for (const param of external.params) paramTypes.push(param.type)
            returnType = external.returnType
            symbol = granted.symbol()
            if (!containsExtern(this.usedExterns, external)) {
                this.usedExterns.push(external)
            }
        }

        if (expression.args.length !== paramTypes.length) {
            throw new ExtensionError("check",
                `'${expression.name}' takes ${paramTypes.length} argument(s), got ${expression.args.length}`,
                expression.line, expression.column)
        }
        const registers: string[] = []
        for (let i = 0; i < expression.args.length; i++) {
            const argument = this.compileExpression(expression.args[i])
            if (argument.type !== paramTypes[i]) {
                throw new ExtensionError("check",
                    `'${expression.name}' argument ${i + 1} is ${typeName(paramTypes[i])}, got ${typeName(argument.type)}`,
                    expression.args[i].line, expression.args[i].column)
            }
            registers.push(`v${argument.register}`)
        }

        const signature = `${symbol}:(${pandasmTypesOf(paramTypes)})`
        this.emit(`call.short ${signature}${registers.length > 0 ? ", " + joinRegisters(registers) : ""}`)

        if (returnType === ValueType.VOID) {
            if (wantsValue) {
                throw new ExtensionError("check", `'${expression.name}' returns nothing and cannot be used as a value`,
                    expression.line, expression.column)
            }
            return new ValueRef(0, ValueType.VOID)
        }
        if (!wantsValue) {
            throw new ExtensionError("check", `'${expression.name}' returns ${typeName(returnType)}; use the result or drop the call`,
                expression.line, expression.column)
        }
        const target = this.allocTemp()
        this.emit(`sta${opSuffix(returnType)} v${target}`)
        return new ValueRef(target, returnType)
    }

    private requireType(value: ValueRef, expected: ValueType, what: string, line: int, column: int): void {
        if (value.type !== expected) {
            throw new ExtensionError("check", `${what} must be ${typeName(expected)}, found ${typeName(value.type)}`, line, column)
        }
    }

    /** Type of an expression without emitting code — used for `let` slots. */
    private typeOfExpression(expression: Expr): ValueType {
        switch (expression.kind) {
            case ExprKind.IntLiteral: return ValueType.I32
            case ExprKind.LongLiteral: return ValueType.I64
            case ExprKind.FloatLiteral: return ValueType.F64
            case ExprKind.StringLiteral: return ValueType.STRING
            case ExprKind.BoolLiteral: return ValueType.BOOL
            case ExprKind.Identifier: {
                const type = this.typeOf.get(expression.name)
                if (type === undefined) {
                    throw new ExtensionError("check", `unknown variable '${expression.name}'`, expression.line, expression.column)
                }
                return type
            }
            case ExprKind.Unary: {
                if (expression.op === "!") return ValueType.BOOL
                const operand = expression.operand
                if (operand === undefined) {
                    throw new ExtensionError("check", "unary operator has no operand", expression.line, expression.column)
                }
                return this.typeOfExpression(operand)
            }
            case ExprKind.Binary: {
                if (isComparison(expression.op) || expression.op === "&&" || expression.op === "||") {
                    return ValueType.BOOL
                }
                const left = expression.left
                if (left === undefined) {
                    throw new ExtensionError("check", "binary operator has no operands", expression.line, expression.column)
                }
                return this.typeOfExpression(left)
            }
            case ExprKind.Call: {
                const local = this.moduleAst.functionNamed(expression.name)
                if (local !== undefined) return local.returnType
                const external = this.moduleAst.externNamed(expression.name)
                if (external !== undefined) return external.returnType
                throw new ExtensionError("check",
                    `'${expression.name}' is not declared — a module function or an 'extern' the host granted`,
                    expression.line, expression.column)
            }
            default:
                throw new ExtensionError("check", "unsupported expression", expression.line, expression.column)
        }
    }
}

export class GeneratedProgram {
    readonly text: string
    readonly recordName: string
    readonly functionNames: string[]

    constructor(text: string, recordName: string, functionNames: string[]) {
        this.text = text
        this.recordName = recordName
        this.functionNames = functionNames
    }
}

export class ProgramCompiler {
    private moduleAst: ModuleAst
    private host: ExtensionHost
    private recordName: string

    constructor(moduleAst: ModuleAst, host: ExtensionHost, recordName: string) {
        this.moduleAst = moduleAst
        this.host = host
        this.recordName = recordName
    }

    compile(): GeneratedProgram {
        const functions: string[][] = []
        const externs: ExternDecl[] = []
        const names: string[] = []
        for (const fn of this.moduleAst.functions) {
            const compiler = new FunctionCompiler(fn, this.moduleAst, this.host, this.recordName)
            functions.push(compiler.compile())
            for (const used of compiler.externsUsed()) {
                if (!containsExtern(externs, used)) externs.push(used)
            }
            names.push(fn.name)
        }

        const needsString = this.usesType(ValueType.STRING)
        const lines: string[] = []
        lines.push(".language eTS")
        lines.push("")
        if (needsString) {
            lines.push(".record std.core.String <external>")
            lines.push("")
        }
        // One external record may back several externs: the record is declared
        // once, or the assembler refuses the program with "This record already
        // exists". Order is declaration order, so generated text is stable.
        const recordNames: string[] = []
        const recordFunctions: HostFunction[][] = []
        for (const declared of externs) {
            const granted = this.host.find(declared.name)!
            let slot = recordNames.indexOf(granted.record)
            if (slot < 0) {
                recordNames.push(granted.record)
                recordFunctions.push([granted])
            } else {
                recordFunctions[slot].push(granted)
            }
        }
        for (let i = 0; i < recordNames.length; i++) {
            lines.push(`.record ${recordNames[i]} <external>`)
            for (const granted of recordFunctions[i]) {
                lines.push(`.function ${granted.returnType} ${granted.record}.${granted.method}(${granted.paramTypes.length > 0 ? pandasmParams(granted.paramTypes) : ""}) <external, access.function=public>`)
            }
            lines.push("")
        }
        lines.push(`.record ${this.recordName} {`)
        lines.push("}")
        lines.push("")
        for (const body of functions) {
            for (const line of body) lines.push(line)
        }
        return new GeneratedProgram(joinLines(lines), this.recordName, names)
    }

    private usesType(type: ValueType): boolean {
        for (const extern of this.moduleAst.externs) {
            if (extern.returnType === type) return true
            for (const param of extern.params) if (param.type === type) return true
        }
        for (const fn of this.moduleAst.functions) {
            if (fn.returnType === type) return true
            for (const param of fn.params) if (param.type === type) return true
        }
        return false
    }
}

// --- shared helpers -------------------------------------------------------

/**
 * Does every path through this body return? A statement sequence returns if any
 * of its statements does (anything after a definite return is unreachable), and
 * an `if` returns only when it has an `else` and *both* branches return.
 *
 * The emitted fallthrough still exists as a safety net; this check is what stops
 * a function from silently returning a zero instead.
 */
export function definitelyReturns(statements: Stmt[]): boolean {
    for (const statement of statements) {
        if (definitelyReturnsStatement(statement)) return true
    }
    return false
}

function definitelyReturnsStatement(statement: Stmt): boolean {
    if (statement.kind === StmtKind.Return) return true
    if (statement.kind === StmtKind.If && statement.elseBody.length > 0) {
        return definitelyReturns(statement.body) && definitelyReturns(statement.elseBody)
    }
    return false
}

export function isNumericType(type: ValueType): boolean {
    return type === ValueType.I32 || type === ValueType.I64 || type === ValueType.F64
}

export function isComparison(op: string): boolean {
    return op === "<" || op === "<=" || op === ">" || op === ">=" || op === "==" || op === "!="
}

/** i64/f64 are the `.64` forms; strings are the `.obj` forms. */
export function opSuffix(type: ValueType): string {
    if (isWideType(type)) return ".64"
    if (type === ValueType.STRING) return ".obj"
    return ""
}

/** f64 and i64 are both 64-bit registers; only the opcode family differs. */
export function isWideType(type: ValueType): boolean {
    return type === ValueType.F64 || type === ValueType.I64
}

function moveOp(type: ValueType): string {
    if (isWideType(type)) return "mov.64"
    if (type === ValueType.STRING) return "mov.obj"
    return "mov"
}

export function returnOp(type: ValueType): string {
    if (isWideType(type)) return "return.64"
    if (type === ValueType.STRING) return "return.obj"
    if (type === ValueType.VOID) return "return.void"
    return "return"
}

function arithmeticOp(op: string, type: ValueType): string {
    // `float` is a predefined type name in ArkTS, so the flag is `isFloat`.
    const isFloat = type === ValueType.F64
    const wide = isWideType(type)
    if (isFloat) {
        if (op === "+") return "fadd2.64"
        if (op === "-") return "fsub2.64"
        if (op === "*") return "fmul2.64"
        if (op === "/") return "fdiv2.64"
        return "fmod2.64"
    }
    if (wide) {
        if (op === "+") return "add2.64"
        if (op === "-") return "sub2.64"
        if (op === "*") return "mul2.64"
        if (op === "/") return "div2.64"
        return "mod2.64"
    }
    if (op === "+") return "add2"
    if (op === "-") return "sub2"
    if (op === "*") return "mul2"
    if (op === "/") return "div2"
    // Plain `mod` takes two registers (`mod dst, src`) and has no accumulator
    // form; `mod2` is the accumulator one, matching add2/sub2/mul2/div2.
    return "mod2"
}

/** i32 comparisons branch on acc-vs-register directly; no compare instruction. */
function intBranch(op: string): string {
    if (op === "<") return "jlt"
    if (op === "<=") return "jle"
    if (op === ">") return "jgt"
    if (op === ">=") return "jge"
    if (op === "==") return "jeq"
    return "jne"
}

/** f64 compares with `fcmpl.64` first, which leaves -1/0/1 in the accumulator. */
function floatBranch(op: string): string {
    if (op === "<") return "jltz"
    if (op === "<=") return "jlez"
    if (op === ">") return "jgtz"
    if (op === ">=") return "jgez"
    if (op === "==") return "jeqz"
    return "jnez"
}

function paramList(params: Param[]): string {
    const parts: string[] = []
    for (let i = 0; i < params.length; i++) {
        parts.push(`${pandasmType(params[i].type)} a${i}`)
    }
    return joinTypes(parts)
}

function pandasmParams(types: string[]): string {
    const parts: string[] = []
    for (let i = 0; i < types.length; i++) {
        parts.push(`${types[i]} a${i}`)
    }
    return joinTypes(parts)
}

function pandasmTypesOf(types: ValueType[]): string {
    const parts: string[] = []
    for (const type of types) parts.push(pandasmType(type))
    return joinTypes(parts)
}

function joinRegisters(registers: string[]): string {
    let result = ""
    for (let i = 0; i < registers.length; i++) {
        if (i > 0) result += ", "
        result += registers[i]
    }
    return result
}

function joinLines(lines: string[]): string {
    let result = ""
    for (const line of lines) {
        result += line + "\n"
    }
    return result
}

function containsExtern(externs: ExternDecl[], candidate: ExternDecl): boolean {
    for (const existing of externs) {
        if (existing.name === candidate.name) return true
    }
    return false
}

/** A double must lex as a float, so a whole value needs an explicit `.0`. */
export function floatLiteralText(value: double): string {
    const text = `${value}`
    let index = 0
    while (index < text.length) {
        const c = text.substring(index, index + 1)
        if (c === "." || c === "e" || c === "E") return text
        index = index + 1
    }
    return text + ".0"
}

export function escapeString(value: string): string {
    let result = ""
    for (let i = 0; i < value.length; i++) {
        const c = value.substring(i, i + 1)
        if (c === "\\") result += "\\\\"
        else if (c === "\"") result += "\\\""
        else if (c === "\n") result += "\\n"
        else if (c === "\t") result += "\\t"
        else result += c
    }
    return result
}
