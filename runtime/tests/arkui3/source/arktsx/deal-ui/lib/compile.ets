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

// DEAL logic, compiled instead of interpreted.
//
// The front end is `parser.ets` — the same parser the player uses, so a file is
// read exactly once the same way whichever tier runs it. What this module adds
// is the lowering: the parser's AST becomes a `ModuleAst` (the capability
// compiler's only input), which the assembler turns into bytecode.
//
// The tier is chosen per action, and per expression, by what the *back end* can
// express faithfully — never by what compiles. Every refusal names its reason
// and leaves that action to the interpreter, so the two tiers are
// interchangeable rather than merely similar:
//
//   interpreted: applyViewAction(logic, state, action, payload)
//   compiled:    compilation.applyAction(action, state, payload)
//
// The compiler's whole discipline is that those two must not be able to
// disagree. Where the interpreter has behaviours the back end cannot reproduce
// — a null from division by zero, a number promoted to double, a string's
// scalar-value ordering — the action is skipped rather than approximated.

import { Type } from "arkruntime";

import {
    Extension, ExtensionGenerator, ExtensionHost, HostFunction, ModuleAst, Expr, ExprKind, Stmt, StmtKind,
    FunctionDecl, ExternDecl, Param, ValueType, recordNameOfClass,
} from "arktsx.capability"
import { ExprKind as CapExprKind, LogicStatement, LogicStatementKind, UiExpr, ViewLogic, ViewProgram, simpleName } from "./ast"
import { DealRuntime } from "./deal-runtime"
import { Value, ValueKind } from "./runtime"
import { parseDealUi } from "./parser"
import { DealExpr, DealExprKind } from "./deal-ast"
import { DealCode, DealDiagnostic } from "./deal-diagnostics"

/** The result type of one compiled action, and the parameters it reads. */
export class CompiledAction {
    readonly action: string
    /** The state fields this action writes, in first-write order. */
    readonly fields: string[]
    /** The state's scalar fields, in the parameter order of every function. */
    readonly stateFields: string[]
    /** The payload fields this action reads, in the same order. */
    readonly payloadFields: string[]
    private readonly stateTypes: Map<string, ValueType>
    private readonly payloadTypes: Map<string, ValueType>
    private readonly writtenTypes: Map<string, ValueType>

    constructor(
        action: string,
        fields: string[],
        stateFields: string[],
        payloadFields: string[],
        stateTypes: Map<string, ValueType>,
        payloadTypes: Map<string, ValueType>,
        writtenTypes: Map<string, ValueType>
    ) {
        this.action = action
        this.fields = fields
        this.stateFields = stateFields
        this.payloadFields = payloadFields
        this.stateTypes = stateTypes
        this.payloadTypes = payloadTypes
        this.writtenTypes = writtenTypes
    }

    functionName(field: string): string {
        return `${this.action}__${field}`
    }

    typeOfState(field: string): ValueType {
        return this.stateTypes.get(field) ?? ValueType.I64
    }

    typeOfPayload(field: string): ValueType {
        return this.payloadTypes.get(field) ?? ValueType.I64
    }

    typeOfWritten(field: string): ValueType {
        return this.writtenTypes.get(field) ?? ValueType.I64
    }
}

/** An action the compiled tier declined, and why — the interpreter runs it. */
export class SkippedAction {
    readonly action: string
    readonly reason: string

    constructor(action: string, reason: string) {
        this.action = action
        this.reason = reason
    }
}

/**
 * The state's scalar fields, in declaration order. A field that starts as a list
 * or an object is not a parameter — no expression that reads one can be compiled
 * today, and one that does not read one does not need it.
 */
export class ScalarField {
    readonly name: string
    readonly type: ValueType

    constructor(name: string, type: ValueType) {
        this.name = name
        this.type = type
    }
}

export class DealCompilerOptions {
    /**
     * The type of each `payload.<field>` a compiled action reads. The language is
     * dynamically typed, so a payload field's type is a fact about the *call
     * site* — the caller declares it, and an action whose payload fields are not
     * all declared is skipped rather than guessed at.
     */
    payloadTypes: Map<string, ValueType> = new Map<string, ValueType>()
}

export class DealCompilation {
    readonly extension: Extension
    readonly actions: CompiledAction[]
    readonly skipped: SkippedAction[]
    private byAction: Map<string, CompiledAction> = new Map<string, CompiledAction>()

    constructor(extension: Extension, actions: CompiledAction[], skipped: SkippedAction[]) {
        this.extension = extension
        this.actions = actions
        this.skipped = skipped
        for (const action of actions) {
            this.byAction.set(action.action, action)
        }
    }

    compiledActions(): string[] {
        const names: string[] = []
        for (const action of this.actions) names.push(action.action)
        return names
    }

    skipReason(action: string): string | undefined {
        for (const skipped of this.skipped) {
            if (skipped.action === action) return skipped.reason
        }
        return undefined
    }

    handles(action: string): boolean {
        return this.byAction.has(action)
    }

    /**
     * The compiled counterpart of `applyViewAction`: same arguments, same
     * copy-the-state semantics, same result — reached by running bytecode
     * instead of walking the AST.
     */
    applyAction(action: string, state: Value, payload?: Value): Value {
        const found: CompiledAction | undefined = this.byAction.get(action)
        if (found === undefined) {
            return state
        }
        const compiled: CompiledAction = found
        const next: Value = copyObject(state)
        const count: int = compiled.stateFields.length + compiled.payloadFields.length
        const arguments_: FixedArray<Any> = new FixedArray<Any>(count)
        let at: int = 0
        for (const field of compiled.stateFields) {
            const current: Value | undefined = state.get(field)
            const type: ValueType = compiled.typeOfState(field)
            arguments_[at] = argumentFor(current, type)
            at = at + 1
        }
        const payloadValue: Value = payload ?? Value.ofNull()
        for (const field of compiled.payloadFields) {
            const current: Value | undefined = payloadValue.get(field)
            const type: ValueType = compiled.typeOfPayload(field)
            arguments_[at] = argumentFor(current, type)
            at = at + 1
        }
        for (const field of compiled.fields) {
            const result: Any = this.extension.invoke(compiled.functionName(field), arguments_)
            const type: ValueType = compiled.typeOfWritten(field)
            next.set(field, valueFor(result, type))
        }
        return next
    }
}

/**
 * Compiles what it can of one `.dealui` source: every `update` block whose
 * statements and expressions the back end can reproduce exactly. One source is
 * one capability — one record, one load, one store entry — with a function per
 * action field.
 */
export class DealCompiler {
    private readonly options: DealCompilerOptions

    constructor(options?: DealCompilerOptions) {
        this.options = options ?? new DealCompilerOptions()
    }

    /** Parse and compile. A source with nothing compilable yields an empty compilation. */
    compile(source: string): DealCompilation {
        const program = parseDealUi(source)
        return this.compileProgram(program, source)
    }

    compileProgram(program: ViewProgram, source: string): DealCompilation {
        const scalars = scalarFields(program.logic)
        const functions: FunctionDecl[] = []
        const actions: CompiledAction[] = []
        const skipped: SkippedAction[] = []

        program.logic.actions.forEach((statements: LogicStatement[], action: string): void => {
            try {
                const compiled = this.compileAction(action, statements, scalars)
                for (const fn of compiled) functions.push(fn)
                actions.push(new CompiledAction(
                    action, writtenFields(statements), fieldNames(scalars),
                    payloadNames(statements, this.options),
                    typeMapOf(scalars), payloadTypeMapOf(statements, this.options), writtenTypeMap(statements, scalars, this.options)))
            } catch (error) {
                skipped.push(new SkippedAction(action, `${error}`))
            }
        })

        if (functions.length === 0) {
            return new DealCompilation(emptyExtension(), [], skipped)
        }
        const moduleAst = new ModuleAst()
        moduleAst.name = `dealui_${simpleHash(source)}`
        for (const extern_ of runtimeExterns()) moduleAst.externs.push(extern_)
        for (const fn of functions) moduleAst.functions.push(fn)
        const generator = new ExtensionGenerator(dealHost())
        return new DealCompilation(generator.buildModule(moduleAst, source), actions, skipped)
    }

    /** One function per field the action writes; each computes the whole block. */
    private compileAction(action: string, statements: LogicStatement[], scalars: ScalarField[]): FunctionDecl[] {
        const written = writtenFields(statements)
        if (written.length === 0) {
            throw new Error("writes no state")
        }
        const payloads = payloadFieldsOf(statements, this.options)
        const lowered: Stmt[] = []
        const context = new LoweringContext(scalars, payloads, this.options)
        for (const statement of statements) {
            lowered.push(lowerStatement(statement, context))
        }
        const result: FunctionDecl[] = []
        for (const field of written) {
            const type = context.typeOfField(field)
            if (type === undefined) {
                throw new Error(`'${field}' is not a scalar state field`)
            }
            const fn = new FunctionDecl()
            fn.name = `${action}__${field}`
            fn.returnType = type
            for (const scalar of scalars) fn.params.push(new Param(scalar.name, scalar.type))
            for (const payload of payloads) fn.params.push(new Param(payloadName(payload.name), payload.type))
            for (const statement of lowered) fn.body.push(statement)
            const returned = new Stmt()
            returned.kind = StmtKind.Return
            const reference = new Expr()
            reference.kind = ExprKind.Identifier
            reference.name = field
            returned.value = reference
            fn.body.push(returned)
            result.push(fn)
        }
        return result
    }
}

// --- lowering -------------------------------------------------------------

export class LoweringContext {
    /**
     * A context over a function's own parameters and locals: `.deal` has no state
     * block and no payload, so its names are its declarations and nothing else.
     */
    /**
     * A context over a function's own parameters and locals. The *map* is kept,
     * not a copy of it: a `let` further down the body is a name the statements
     * after it may use, and a snapshot taken before the body was lowered would
     * make every one of them an unknown name.
     */
    static forLocals(locals: Map<string, ValueType>, moduleName: string = ""): LoweringContext {
        return new LoweringContext([], [], new DealCompilerOptions(), true, locals, moduleName)
    }

    readonly scalars: ScalarField[]
    readonly payloads: ScalarField[]
    private readonly options: DealCompilerOptions

    /**
     * [allowDivision] is the one place the two front ends differ, and it is a
     * difference in the *language*, not in the back end: in a `.dealui` expression
     * a zero divisor reads as nothing (the interpreter has no error channel to
     * raise into), so compiling `/` there would change what the program means. In
     * `.deal` division is the language's own — truncating, and an error on zero —
     * so there is nothing to preserve and it compiles.
     */
    readonly allowDivision: boolean
    /** A function's own declarations, live: see [forLocals]. */
    private readonly locals: Map<string, ValueType> | undefined
    /**
     * The module a refusal is attributed to. A context is built before the module
     * it lowers is named, so this is set where the name becomes known rather than
     * passed through every construction; empty means "not yet known", which is
     * what a diagnostic's file field says too.
     */
    moduleName: string = ""

    constructor(scalars: ScalarField[], payloads: ScalarField[], options: DealCompilerOptions,
        allowDivision: boolean = false, locals?: Map<string, ValueType>, moduleName: string = "") {
        this.scalars = scalars
        this.payloads = payloads
        this.options = options
        this.allowDivision = allowDivision
        this.locals = locals
        this.moduleName = moduleName
    }

    typeOfField(name: string): ValueType | undefined {
        const locals = this.locals
        if (locals !== undefined) {
            const declared = locals.get(name)
            if (declared !== undefined) return declared
        }
        for (const scalar of this.scalars) {
            if (scalar.name === name) return scalar.type
        }
        return undefined
    }

    /** [name] is the *parameter* name (`payload_amount`), not the field name. */
    typeOfPayload(name: string): ValueType | undefined {
        for (const payload of this.payloads) {
            if (payloadName(payload.name) === name) return payload.type
        }
        return undefined
    }

    payloadType(name: string): ValueType | undefined {
        return this.options.payloadTypes.get(name)
    }
}

function lowerStatement(statement: LogicStatement, context: LoweringContext): Stmt {
    const lowered = new Stmt()
    if (statement.kind === LogicStatementKind.If) {
        lowered.kind = StmtKind.If
        lowered.condition = lowerExpression(statement.condition, context)
        for (const inner of statement.thenBody) lowered.body.push(lowerStatement(inner, context))
        for (const inner of statement.elseBody) lowered.elseBody.push(lowerStatement(inner, context))
        return lowered
    }
    if (statement.index !== undefined) {
        // `cells[i] = ...` writes one element. The compiled tier has no array
        // representation yet — scalars are the whole of it — so this is refused
        // by name, which is what makes the action fall back to the interpreter
        // rather than compile as a write to a field called `cells`.
        throw new Error(`'${statement.path}[…]' writes one element; this compiler lowers scalar fields only`)
    }
    lowered.kind = StmtKind.Assign
    lowered.name = stateFieldOf(statement.path)
    lowered.value = lowerExpression(statement.value, context)
    const declared = context.typeOfField(lowered.name)
    if (declared === undefined) {
        throw new Error(`'${statement.path}' is not a scalar state field`)
    }
    const assigned = lowered.value
    if (assigned === undefined) {
        throw new Error(`'${statement.path}' is assigned nothing`)
    }
    const valueType = inferredType(assigned, context)
    if (valueType !== declared) {
        throw new Error(`'${statement.path}' is ${typeLabel(declared)}, assigned ${typeLabel(valueType)}`)
    }
    return lowered
}

/** `total` and `state.total` name the same field; anything deeper does not. */
function stateFieldOf(path: string): string {
    const segments = path.split(".")
    if (segments.length === 1) return segments[0]
    if (segments.length === 2 && segments[0] === "state") return segments[1]
    throw new Error(`'${path}' is not a scalar state field`)
}

export function lowerExpression(expression: UiExpr, context: LoweringContext): Expr {
    // Written as comparisons rather than a switch: ArkTS requires a `case` label
    // to be the unqualified name of an enum constant, which an aliased import
    // (and this file imports DEAL's ExprKind under a name of its own) cannot be.
    const kind = expression.kind
    if (kind === CapExprKind.Bool) return literal(ExprKind.BoolLiteral)
    if (kind === CapExprKind.StringValue) {
        const result = literal(ExprKind.StringLiteral)
        result.stringValue = expression.stringValue
        return result
    }
    if (kind === CapExprKind.IntValue) {
        // DEAL's `int` is a 64-bit value; the back end has i64 for exactly this.
        const result = literal(ExprKind.LongLiteral)
        result.longValue = expression.intValue
        return result
    }
    if (kind === CapExprKind.DoubleValue) {
        const result = literal(ExprKind.FloatLiteral)
        result.floatValue = expression.doubleValue
        return result
    }
    if (kind === CapExprKind.Path) return lowerPath(expression.path, context)
    if (kind === CapExprKind.Negate || kind === CapExprKind.Not) {
        const operand = expression.left
        if (operand === undefined) {
            throw new Error("a unary operator without an operand")
        }
        const result = new Expr()
        result.kind = ExprKind.Unary
        result.op = kind === CapExprKind.Not ? "!" : "-"
        result.operand = lowerExpression(operand, context)
        return result
    }
    if (kind === CapExprKind.And || kind === CapExprKind.Or) {
        const left = expression.left
        const right = expression.right
        if (left === undefined || right === undefined) {
            throw new Error("a logical operator without both operands")
        }
        const result = new Expr()
        result.kind = ExprKind.Binary
        result.op = kind === CapExprKind.And ? "&&" : "||"
        result.left = lowerExpression(left, context)
        result.right = lowerExpression(right, context)
        return result
    }
    if (kind === CapExprKind.Add || kind === CapExprKind.Sub || kind === CapExprKind.Mul) {
        const left = expression.left
        const right = expression.right
        if (left === undefined || right === undefined) {
            throw new Error("an arithmetic operator without both operands")
        }
        const loweredLeft = lowerExpression(left, context)
        const loweredRight = lowerExpression(right, context)
        if (kind === CapExprKind.Add) {
            return additive(loweredLeft, loweredRight, context)
        }
        return arithmetic(kind === CapExprKind.Sub ? "-" : "*", loweredLeft, loweredRight, context)
    }
    if (kind === CapExprKind.Div || kind === CapExprKind.Mod) {
        if (context.allowDivision) {
            const left = expression.left
            const right = expression.right
            if (left === undefined || right === undefined) {
                throw new Error("a division without both operands")
            }
            const op = kind === CapExprKind.Div ? "/" : "%"
            return arithmetic(op, lowerExpression(left, context), lowerExpression(right, context), context)
        }
        throw new Error(kind === CapExprKind.Div
            ? "division is not compiled: the interpreter reads a zero divisor as nothing, and bytecode would trap"
            : "remainder is not compiled: the interpreter reads a zero divisor as nothing, and bytecode would trap")
    }
    if (kind === CapExprKind.Less || kind === CapExprKind.LessEq || kind === CapExprKind.Greater
        || kind === CapExprKind.GreaterEq || kind === CapExprKind.Equal || kind === CapExprKind.NotEqual) {
        return comparison(expression, context)
    }
    if (kind === CapExprKind.Call) {
        // A call to a function in the module (or to one of the runtime's, when the
        // expression is `length(x)` or a string join). The back end reports a name
        // that is neither, so an unknown call is a compile error rather than a
        // silently missing value.
        const lowered: Expr[] = []
        for (let i = 0; i < expression.elements.length; i++) {
            lowered.push(lowerExpression(expression.elements[i], context))
        }
        // `length(x)` as a call is the runtime's `stringLength`: the expression
        // parser reads it as a call (the `path.length()` form is the other
        // spelling), and one implementation of "how many characters" is the point.
        return callOf(expression.path === "length" ? "stringLength" : expression.path, lowered)
    }
    if (kind === CapExprKind.Length) {
        const target = lowerPath(expression.path, context)
        if (inferredType(target, context) !== ValueType.STRING) {
            throw new Error("length() is compiled for strings only")
        }
        return callOf("stringLength", [target])
    }
    if (kind === CapExprKind.TemplateLiteral) {
        let result: Expr | undefined = undefined
        for (let i = 0; i < expression.elements.length; i++) {
            const piece = pieceOf(expression.texts[i])
            result = result === undefined ? piece : lowerConcat(result, piece)
            const hole = lowerExpression(expression.elements[i], context)
            result = lowerConcat(result, asString(hole, inferredType(hole, context), context))
        }
        const tail = pieceOf(expression.texts[expression.texts.length - 1])
        return result === undefined ? tail : lowerConcat(result, tail)
    }
    throw new DealDiagnostic(DealCode.E6005, `${capKindLabel(kind)} is not compiled yet`,
        context.moduleName, expression.line, expression.column)
}

function lowerPath(path: string, context: LoweringContext): Expr {
    const segments = path.split(".")
    if (segments.length === 1) {
        const type = context.typeOfField(segments[0])
        if (type === undefined) {
            throw new Error(`'${path}' is not a scalar state field`)
        }
        return name(segments[0])
    }
    if (segments.length === 2 && segments[0] === "state") {
        const type = context.typeOfField(segments[1])
        if (type === undefined) {
            throw new Error(`'${path}' is not a scalar state field`)
        }
        return name(segments[1])
    }
    if (segments.length === 2 && segments[0] === "payload") {
        const type = context.payloadType(segments[1])
        if (type === undefined) {
            throw new Error(`payload.${segments[1]} has no declared type (see DealCompilerOptions.payloadTypes)`)
        }
        return name(payloadName(segments[1]))
    }
    throw new Error(`'${path}' is not a scalar state field`)
}

function arithmetic(op: string, left: Expr, right: Expr, context: LoweringContext): Expr {
    const leftType = inferredType(left, context)
    const rightType = inferredType(right, context)
    if (leftType !== rightType) {
        throw new Error(`'${op}' mixes ${typeLabel(leftType)} and ${typeLabel(rightType)}; the interpreter would promote to double`)
    }
    if (leftType !== ValueType.I64 && leftType !== ValueType.F64) {
        throw new Error(`'${op}' is compiled for numbers only`)
    }
    const result = new Expr()
    result.kind = ExprKind.Binary
    result.op = op
    result.left = left
    result.right = right
    return result
}

function comparison(source: UiExpr, context: LoweringContext): Expr {
    return compareLowered(operatorText(source.kind),
        lowerExpression(source.left!, context), lowerExpression(source.right!, context), context)
}

/** `+`: a join when either side is a string, arithmetic when neither is. */
function additive(left: Expr, right: Expr, context: LoweringContext): Expr {
    const leftType = inferredType(left, context)
    const rightType = inferredType(right, context)
    if (leftType !== ValueType.STRING && rightType !== ValueType.STRING) {
        return arithmetic("+", left, right, context)
    }
    return lowerConcat(asString(left, leftType, context), asString(right, rightType, context))
}

/** The two front ends' comparisons, once the operands are lowered. */
function compareLowered(op: string, left: Expr, right: Expr, context: LoweringContext): Expr {
    const leftType = inferredType(left, context)
    const rightType = inferredType(right, context)
    const equality = op === "==" || op === "!="
    if (leftType !== rightType) {
        throw new Error("comparison mixes types; the interpreter compares them as numbers")
    }
    if (leftType === ValueType.STRING) {
        throw new Error("string comparison is not compiled: DEAL orders by Unicode scalar value, which bytecode cannot express here")
    }
    if (!equality && leftType === ValueType.BOOL) {
        throw new Error("only == and != order booleans")
    }
    const result = new Expr()
    result.kind = ExprKind.Binary
    result.op = op
    result.left = left
    result.right = right
    return result
}

/** `a + b` where a string is involved is `concat`, and both sides must be strings. */
function lowerConcat(left: Expr, right: Expr): Expr {
    return callOf("concat", [left, right])
}

/**
 * The expression as the string a join or a template hole needs. A string is
 * itself; a number or a boolean is formatted by the runtime, which is the same
 * formatting the interpreter uses — so `"n=" + 5` reads "n=5" whichever tier
 * runs it.
 */
function asString(expression: Expr, type: ValueType, context: LoweringContext): Expr {
    if (type === ValueType.STRING) return expression
    if (type === ValueType.I64) return callOf("intToString", [expression])
    if (type === ValueType.F64) return callOf("numberToString", [expression])
    if (type === ValueType.BOOL) return callOf("boolToString", [expression])
    throw new Error(`a ${typeLabel(type)} cannot be joined into a string`)
}

// --- DEAL expressions ------------------------------------------------------
//
// The same back end, read from the other front end's tree. `deal-ast.ets` reads a
// `.deal` expression into nodes of its own — names, members, calls, and a binary
// tree built from the precedence table — and this lowers that tree to the back
// end's `Expr`. The two front ends meet in the *lowered* form on purpose:
// `concat`, `stringLength` and the number formatters are one implementation, so a
// string joins and a number prints the same way whichever language wrote it.
//
// A construct with no lowering is a refusal naming it and where it is, not a
// silent wrong answer. Refusals are positioned here rather than at the statement
// that holds the expression, because that is where the repair goes.

export function lowerDealExpression(expression: DealExpr, context: LoweringContext): Expr {
    try {
        return lowerDealExpressionAt(expression, context)
    } catch (error) {
        throw positioned(error, expression)
    }
}

/** The refusal, given a place. One already positioned keeps the place it has. */
function positioned(error: Throwable, expression: DealExpr): Throwable {
    const message = `${error}`
    if (message.includes("(line ")) {
        return error
    }
    return new Error(`${message} (line ${expression.line}, column ${expression.column})`)
}

function lowerDealExpressionAt(expression: DealExpr, context: LoweringContext): Expr {
    const kind = expression.kind
    if (kind === DealExprKind.Bool) {
        const result = literal(ExprKind.BoolLiteral)
        result.boolValue = expression.boolValue
        return result
    }
    if (kind === DealExprKind.IntLiteral) {
        // DEAL's `int` is a 32-bit type; this back end's i64 holds every value of
        // it, and the checker — not the encoder — is where the range is enforced.
        const result = literal(ExprKind.LongLiteral)
        result.longValue = expression.intValue
        return result
    }
    if (kind === DealExprKind.NumberLiteral) {
        const result = literal(ExprKind.FloatLiteral)
        result.floatValue = expression.numberValue
        return result
    }
    if (kind === DealExprKind.StringLiteral) {
        const result = literal(ExprKind.StringLiteral)
        result.stringValue = expression.stringValue
        return result
    }
    if (kind === DealExprKind.Name) {
        const declared = context.typeOfField(expression.name)
        if (declared === undefined) {
            throw new DealDiagnostic(DealCode.E2001,
                `'${expression.name}' is not declared in this function — a local or a parameter it is not`,
                context.moduleName, expression.line, expression.column, expression.name.length)
        }
        return name(expression.name)
    }
    if (kind === DealExprKind.Unary) {
        const operand = expression.target
        if (operand === undefined) {
            throw new Error(`'${expression.name}' without an operand`)
        }
        const lowered = lowerDealExpression(operand, context)
        if (expression.name === "-") {
            const operandType = inferredType(lowered, context)
            if (operandType !== ValueType.I64 && operandType !== ValueType.F64) {
                throw new Error("'-' is compiled for numbers only")
            }
        }
        const result = new Expr()
        result.kind = ExprKind.Unary
        result.op = expression.name
        result.operand = lowered
        return result
    }
    if (kind === DealExprKind.Binary) {
        const left = expression.left
        const right = expression.right
        if (left === undefined || right === undefined) {
            throw new Error(`'${expression.name}' without both operands`)
        }
        const loweredLeft = lowerDealExpression(left, context)
        const loweredRight = lowerDealExpression(right, context)
        const op = expression.name
        if (op === "+") {
            return additive(loweredLeft, loweredRight, context)
        }
        if (op === "&&" || op === "||") {
            const result = new Expr()
            result.kind = ExprKind.Binary
            result.op = op
            result.left = loweredLeft
            result.right = loweredRight
            return result
        }
        if (op === "===" || op === "!==") {
            return compareLowered(op === "===" ? "==" : "!=", loweredLeft, loweredRight, context)
        }
        if (op === "<" || op === "<=" || op === ">" || op === ">=") {
            return compareLowered(op, loweredLeft, loweredRight, context)
        }
        // `/` and `%` differ between the front ends, and the difference is in the
        // *language*: a `.dealui` expression has no error channel, so a zero
        // divisor reads as nothing and compiling it would change the meaning. In
        // `.deal` a zero divisor is a runtime error and division truncates toward
        // zero — which is what the back end's `div` already does — so there is
        // nothing to preserve and it compiles.
        return arithmetic(op, loweredLeft, loweredRight, context)
    }
    if (kind === DealExprKind.Call) {
        const callee = expression.target
        if (callee === undefined || callee.kind !== DealExprKind.Name) {
            throw new Error(`a call through '${callee === undefined ? "…" : callee.text()}' is not compiled — this compiler calls named functions`)
        }
        const args: Expr[] = []
        for (const argument of expression.elements) {
            args.push(lowerDealExpression(argument, context))
        }
        // `length(s)` is the runtime's `stringLength`: one implementation of "how
        // many characters", shared with the interpreter.
        return callOf(callee.name === "length" ? "stringLength" : callee.name, args)
    }
    if (kind === DealExprKind.Template) {
        let result: Expr | undefined = undefined
        for (let i = 0; i < expression.elements.length; i++) {
            const piece = pieceOf(expression.texts[i])
            result = result === undefined ? piece : lowerConcat(result, piece)
            const hole = lowerDealExpression(expression.elements[i], context)
            result = lowerConcat(result, asString(hole, inferredType(hole, context), context))
        }
        const tail = pieceOf(expression.texts[expression.texts.length - 1])
        return result === undefined ? tail : lowerConcat(result, tail)
    }
    throw new DealDiagnostic(DealCode.E6005, `${dealExprName(kind)} is not compiled yet`,
        context.moduleName, expression.line, expression.column)
}

/** What an expression kind is called when the compiler refuses it. */
function dealExprName(kind: DealExprKind): string {
    if (kind === DealExprKind.Null) return "a null literal"
    if (kind === DealExprKind.Member) return "a field access"
    if (kind === DealExprKind.Index) return "an index"
    if (kind === DealExprKind.Await) return "'await'"
    if (kind === DealExprKind.Assign) return "an assignment used as a value"
    if (kind === DealExprKind.Array) return "an array literal"
    if (kind === DealExprKind.ObjectLiteral) return "a record literal"
    if (kind === DealExprKind.Function) return "a function expression"
    if (kind === DealExprKind.Has) return "'has'"
    return "this expression"
}

function callOf(name: string, args: Expr[]): Expr {
    const call = new Expr()
    call.kind = ExprKind.Call
    call.name = name
    for (const argument of args) call.args.push(argument)
    return call
}

function operatorText(kind: CapExprKind): string {
    if (kind === CapExprKind.Less) return "<"
    if (kind === CapExprKind.LessEq) return "<="
    if (kind === CapExprKind.Greater) return ">"
    if (kind === CapExprKind.GreaterEq) return ">="
    if (kind === CapExprKind.Equal) return "=="
    return "!="
}

/** The static type a lowered expression has, or a refusal if it cannot be typed. */
export function inferredType(expression: Expr, context: LoweringContext): ValueType {
    if (expression.kind === ExprKind.LongLiteral) return ValueType.I64
    if (expression.kind === ExprKind.FloatLiteral) return ValueType.F64
    if (expression.kind === ExprKind.StringLiteral) return ValueType.STRING
    if (expression.kind === ExprKind.BoolLiteral) return ValueType.BOOL
    if (expression.kind === ExprKind.Identifier) {
        const state = context.typeOfField(expression.name)
        if (state !== undefined) return state
        const payload = context.typeOfPayload(expression.name)
        if (payload !== undefined) return payload
        throw new Error(`'${expression.name}' has no type`)
    }
    if (expression.kind === ExprKind.Call) {
        if (expression.name === "concat") return ValueType.STRING
        if (expression.name === "stringLength") return ValueType.I64
        throw new Error(`'${expression.name}' has no type`)
    }
    if (expression.kind === ExprKind.Unary) {
        if (expression.op === "!") return ValueType.BOOL
        const operand = expression.operand
        if (operand === undefined) throw new Error("unary operator has no operand")
        const operandType = inferredType(operand, context)
        if (operandType !== ValueType.I64 && operandType !== ValueType.F64) {
            throw new Error("'-' is compiled for numbers only")
        }
        return operandType
    }
    if (expression.op === "&&" || expression.op === "||") return ValueType.BOOL
    if (isRelational(expression.op)) return ValueType.BOOL
    const left = expression.left
    if (left === undefined) throw new Error("binary operator has no operands")
    return inferredType(left, context)
}

function isRelational(op: string): boolean {
    return op === "<" || op === "<=" || op === ">" || op === ">=" || op === "==" || op === "!="
}

function literal(kind: ExprKind): Expr {
    const result = new Expr()
    result.kind = kind
    return result
}

function name(value: string): Expr {
    const result = new Expr()
    result.kind = ExprKind.Identifier
    result.name = value
    return result
}

function pieceOf(text: string): Expr {
    const result = new Expr()
    result.kind = ExprKind.StringLiteral
    result.stringValue = text
    return result
}

// --- state and payload shape ----------------------------------------------

/** State fields whose initializer is a scalar literal, in declaration order. */
function scalarFields(logic: ViewLogic): ScalarField[] {
    const fields: ScalarField[] = []
    for (const statement of logic.initial) {
        if (statement.kind !== LogicStatementKind.Assign) continue
        const type = scalarTypeOfLiteral(statement.value)
        if (type !== undefined) {
            fields.push(new ScalarField(statement.path, type))
        }
    }
    return fields
}

function scalarTypeOfLiteral(expression: UiExpr): ValueType | undefined {
    if (expression.kind === CapExprKind.IntValue) return ValueType.I64
    if (expression.kind === CapExprKind.DoubleValue) return ValueType.F64
    if (expression.kind === CapExprKind.Bool) return ValueType.BOOL
    if (expression.kind === CapExprKind.StringValue) return ValueType.STRING
    return undefined
}

function fieldNames(scalars: ScalarField[]): string[] {
    const names: string[] = []
    for (const scalar of scalars) names.push(scalar.name)
    return names
}

function payloadName(field: string): string {
    return `payload_${field}`
}

/** Every `payload.<field>` the action reads, typed by the caller's declaration. */
function payloadFieldsOf(statements: LogicStatement[], options: DealCompilerOptions): ScalarField[] {
    const found: string[] = []
    for (const statement of statements) collectPayloadPaths(statement, found)
    const fields: ScalarField[] = []
    for (const field of found) {
        const type = options.payloadTypes.get(field)
        if (type === undefined) {
            throw new Error(`payload.${field} has no declared type (see DealCompilerOptions.payloadTypes)`)
        }
        fields.push(new ScalarField(field, type))
    }
    return fields
}

function payloadNames(statements: LogicStatement[], options: DealCompilerOptions): string[] {
    const found: string[] = []
    for (const statement of statements) collectPayloadPaths(statement, found)
    return found
}

function collectPayloadPaths(statement: LogicStatement, found: string[]): void {
    if (statement.kind === LogicStatementKind.If) {
        collectPayloadPathsIn(statement.condition, found)
        for (const inner of statement.thenBody) collectPayloadPaths(inner, found)
        for (const inner of statement.elseBody) collectPayloadPaths(inner, found)
        return
    }
    collectPayloadPathsIn(statement.value, found)
}

function collectPayloadPathsIn(expression: UiExpr, found: string[]): void {
    if (expression.kind === CapExprKind.Path && expression.path.startsWith("payload.")) {
        const field = expression.path.substring("payload.".length)
        if (!found.includes(field)) found.push(field)
    }
    const left = expression.left
    if (left !== undefined) collectPayloadPathsIn(left, found)
    const right = expression.right
    if (right !== undefined) collectPayloadPathsIn(right, found)
    for (const element of expression.elements) collectPayloadPathsIn(element, found)
}

/** The state fields an action's statements write, in first-write order. */
function writtenFields(statements: LogicStatement[]): string[] {
    const written: string[] = []
    collectWritten(statements, written)
    return written
}

function collectWritten(statements: LogicStatement[], written: string[]): void {
    for (const statement of statements) {
        if (statement.kind === LogicStatementKind.If) {
            collectWritten(statement.thenBody, written)
            collectWritten(statement.elseBody, written)
            continue
        }
        const field = stateFieldOf(statement.path)
        if (!written.includes(field)) written.push(field)
    }
}

// --- marshalling ----------------------------------------------------------

function copyObject(source: Value): Value {
    const copy = Value.ofObject()
    source.fields.forEach((value: Value, key: string): void => {
        copy.set(key, value)
    })
    return copy
}

function argumentFor(value: Value | undefined, type: ValueType): Any {
    // An absent field reads as the interpreter's zero of that type.
    const zero: long = 0
    if (type === ValueType.STRING) return value === undefined ? "" : value.stringValue
    if (type === ValueType.F64) return value === undefined ? 0.0 : value.asDouble()
    if (type === ValueType.BOOL) return value === undefined ? 0 : (value.asBool() ? 1 : 0)
    return value === undefined ? zero : value.asDouble().toLong()
}

function typeMapOf(scalars: ScalarField[]): Map<string, ValueType> {
    const map = new Map<string, ValueType>()
    for (const scalar of scalars) map.set(scalar.name, scalar.type)
    return map
}

function payloadTypeMapOf(statements: LogicStatement[], options: DealCompilerOptions): Map<string, ValueType> {
    const map = new Map<string, ValueType>()
    for (const field of payloadNames(statements, options)) {
        const type = options.payloadTypes.get(field)
        if (type !== undefined) map.set(field, type)
    }
    return map
}

function writtenTypeMap(statements: LogicStatement[], scalars: ScalarField[], options: DealCompilerOptions): Map<string, ValueType> {
    const map = new Map<string, ValueType>()
    const types = typeMapOf(scalars)
    for (const field of writtenFields(statements)) {
        const type = types.get(field)
        if (type !== undefined) map.set(field, type)
    }
    return map
}

function valueFor(result: Any, type: ValueType): Value {
    if (type === ValueType.STRING) return Value.ofString(result as string)
    if (type === ValueType.F64) return Value.ofDouble(result as double)
    if (type === ValueType.BOOL) return Value.ofBool((result as int) !== 0)
    return Value.ofInt(result as long)
}



function typeLabel(type: ValueType): string {
    if (type === ValueType.I64) return "int"
    if (type === ValueType.F64) return "double"
    if (type === ValueType.BOOL) return "boolean"
    return "string"
}

function capKindLabel(kind: CapExprKind): string {
    if (kind === CapExprKind.Null) return "null"
    if (kind === CapExprKind.Has) return "'has'"
    if (kind === CapExprKind.Append) return "append()"
    if (kind === CapExprKind.Remove) return "remove()"
    if (kind === CapExprKind.ArrayLiteral) return "a list literal"
    if (kind === CapExprKind.ObjectLiteral) return "a record literal"
    if (kind === CapExprKind.Index) return "an index"
    if (kind === CapExprKind.Call) return "this call"
    return "this expression"
}

/** A short stable digest, so two different sources never share a record name. */
function simpleHash(text: string): string {
    const digits = "0123456789abcdef"
    let hash: long = 2166136261
    for (let i = 0; i < text.length; i++) {
        const code: long = text.charCodeAt(i).toInt().toLong()
        hash = ((hash ^ code) * 16777619) & 0xFFFFFFFF
    }
    let result = ""
    for (let nibble = 7; nibble >= 0; nibble--) {
        result += digits.charAt(((hash >> (nibble * 4)) & 0xF).toInt())
    }
    return result
}

/**
 * The runtime functions a generated module declares it will call. The grant is
 * two-sided on purpose: the host lists what it offers (`dealHost`), and the
 * module states which of those it uses — so a generated program can never name a
 * symbol it was not given, and an unused declaration costs nothing (only the
 * called ones are emitted).
 */
export function runtimeExterns(): ExternDecl[] {
    const record = recordNameOfClass(Type.of(new DealRuntime()))
    const intText = new ExternDecl()
    intText.name = "intToString"
    intText.symbol = `${record}.intToString`
    intText.params.push(new Param("value", ValueType.I64))
    intText.returnType = ValueType.STRING
    const numberText = new ExternDecl()
    numberText.name = "numberToString"
    numberText.symbol = `${record}.numberToString`
    numberText.params.push(new Param("value", ValueType.F64))
    numberText.returnType = ValueType.STRING
    const boolText = new ExternDecl()
    boolText.name = "boolToString"
    boolText.symbol = `${record}.boolToString`
    boolText.params.push(new Param("value", ValueType.BOOL))
    boolText.returnType = ValueType.STRING
    const length = new ExternDecl()
    length.name = "stringLength"
    length.symbol = `${record}.stringLength`
    length.params.push(new Param("text", ValueType.STRING))
    length.returnType = ValueType.I64
    const concat = new ExternDecl()
    concat.name = "concat"
    concat.symbol = `${record}.concat`
    concat.params.push(new Param("left", ValueType.STRING))
    concat.params.push(new Param("right", ValueType.STRING))
    concat.returnType = ValueType.STRING
    return [length, concat, intText, numberText, boolText]
}

/**
 * The authority a compiled DEAL program holds: the runtime's helpers, named by
 * asking the VM what they are called (their record name is a module path).
 */
export function dealHost(): ExtensionHost {
    const record = recordNameOfClass(Type.of(new DealRuntime()))
    return new ExtensionHost([
        new HostFunction("stringLength", record, "stringLength", ["std.core.String"], "i64"),
        new HostFunction("concat", record, "concat", ["std.core.String", "std.core.String"], "std.core.String"),
        // `+` and a template hole format a number or a boolean the way the
        // interpreter does; these are that formatting, shared rather than restated.
        new HostFunction("intToString", record, "intToString", ["i64"], "std.core.String"),
        new HostFunction("numberToString", record, "numberToString", ["f64"], "std.core.String"),
        new HostFunction("boolToString", record, "boolToString", ["i32"], "std.core.String"),
    ])
}

function emptyExtension(): Extension {
    return new Extension("dealui_empty", "Cap_Dealui_Empty", [], Type.of(new DealRuntime()))
}
