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

// The DEAL compiler phase: the syntax tree in, bytecode out.
//
// The front end is `deal-ast.ets` and it only reads syntax. This is the phase
// that needs *types*, and the phase that answers the questions syntax leaves
// open: which declarations are callable, what a name refers to, what a `let`
// without an annotation holds. Its refusals are about compiling, not about the
// file being wrong — a class is in the tree and this phase says it cannot be
// compiled yet, which is a different sentence from a parse error.
//
// Translations, and where they come from:
//
//   int → i64        the back end's 64-bit integer holds every DEAL int
//   number → f64     boolean → bool (an i32 holding 0 or 1)
//   null → void      a `null` return type is a function that returns nothing
//   === !== → == !=  the same for these scalar types
//   "a" + b → concat(a, b), and a number in a join or a template hole through
//                    DealRuntime's formatters, which the interpreter also calls
//   length(s) → stringLength, likewise shared
//   f(x) → a call, for functions in the same file
//
// The compiler's whole discipline is that a refusal names its construct and its
// place. What it cannot compile it does not approximate.

import {
    ModuleAst, Expr, ExprKind, Stmt, StmtKind, FunctionDecl, Param, ValueType,
    ExtensionGenerator, Extension, ExtensionError, ExtensionHost,
} from "arktsx.capability"
import {
    DealClass, DealFile, DealFunction, DealStmt, DealStmtKind, DealType, DealTypeKind, DealExpr, DealExprKind,
    parseDealFile,
} from "./deal-ast"
import { dealHost, runtimeExterns, LoweringContext, lowerDealExpression, inferredType } from "./compile"
import { DealCode, DealDiagnostic, tokenSpan } from "./deal-diagnostics"

/** DEAL's type names, as the back end spells them, or `undefined` if it has none. */
export function dealValueType(type: DealType): ValueType | undefined {
    const kind = type.kind
    if (kind === DealTypeKind.Integer) return ValueType.I64
    if (kind === DealTypeKind.Real) return ValueType.F64
    if (kind === DealTypeKind.Bool) return ValueType.BOOL
    if (kind === DealTypeKind.Text) return ValueType.STRING
    // `null` as a return type is the one function that returns nothing.
    if (kind === DealTypeKind.Null) return ValueType.VOID
    return undefined
}

/** The type a declaration asks for, or a refusal saying which one is missing. */
function requiredType(type: DealType, what: string, line: int, column: int,
    moduleName: string): ValueType {
    if (type.kind === DealTypeKind.Array) {
        throw new DealDiagnostic(DealCode.E6005, `arrays are not compiled yet (${what} is '${type.text()}')`,
            moduleName, line, column, tokenSpan(type.text()))
    }
    if (type.kind === DealTypeKind.Nullable) {
        throw new DealDiagnostic(DealCode.E6005,
            `nullable types are not compiled yet (${what} is '${type.text()}')`,
            moduleName, line, column, tokenSpan(type.text()))
    }
    const resolved = dealValueType(type)
    if (resolved === undefined) {
        // `void` is the mistake worth naming: it is the spelling the neighbouring
        // languages use for "returns nothing", and DEAL spells that `null`.
        if (type.text() === "void") {
            throw new DealDiagnostic(DealCode.E3004,
                `'void' is not a DEAL type — write 'null' for a function that returns nothing`,
                moduleName, line, column, 4)
        }
        throw new DealDiagnostic(DealCode.E6005,
            `'${type.text()}' is not a type this compiler knows — it takes int, number, boolean, string, null`,
            moduleName, line, column, tokenSpan(type.text()))
    }
    return resolved
}

/** The type a value has on its own, for a `let` the writer left unannotated. */
function valueTypeOf(statement: DealStmt, context: LoweringContext): ValueType {
    const value = statement.value
    if (value === undefined) {
        // Not a diagnostic: the parser already refuses a `let` with no
        // initialiser (E1013), so a statement that got here without a value means
        // this compiler's own state is inconsistent — a bug, not a fault in the
        // source. It stays an `ExtensionError` for exactly that reason: codes are
        // for what the *writer* got wrong.
        throw new ExtensionError("deal", `'${statement.name}' has no value`, statement.line, statement.column)
    }
    return inferredType(lowerDealExpression(value, context), context)
}

class FunctionLowering {
    private readonly fn: DealFunction
    /** The module these diagnostics are attributed to. */
    private readonly moduleName: string
    private readonly declared: Map<string, ValueType> = new Map<string, ValueType>()

    constructor(fn: DealFunction, moduleName: string) {
        this.fn = fn
        this.moduleName = moduleName
    }

    lower(): FunctionDecl {
        const declared = new FunctionDecl()
        declared.name = this.fn.name
        declared.line = this.fn.line
        declared.column = this.fn.column
        declared.returnType = requiredType(this.fn.returnType,
            `the return type of '${this.fn.name}'`, this.fn.line, this.fn.column, this.moduleName)
        for (const param of this.fn.params) {
            const type = requiredType(param.type, `parameter '${param.name}'`, param.line, param.column,
                this.moduleName)
            this.declared.set(param.name, type)
            declared.params.push(new Param(param.name, type))
        }
        // The map is handed over, not copied: a `let` further down the body is a
        // name the statements after it may use.
        const context = LoweringContext.forLocals(this.declared, this.moduleName)
        for (const statement of this.fn.body) {
            declared.body.push(this.lowerStatement(statement, context))
        }
        return declared
    }

    private lowerStatement(statement: DealStmt, context: LoweringContext): Stmt {
        const lowered = new Stmt()
        lowered.line = statement.line
        lowered.column = statement.column
        const kind = statement.kind
        if (kind === DealStmtKind.Let) {
            lowered.kind = StmtKind.Let
            lowered.name = statement.name
            lowered.value = this.lowerValue(statement, context)
            const annotation = statement.type
            this.declared.set(statement.name, annotation === undefined
                ? valueTypeOf(statement, context)
                : requiredType(annotation, `'${statement.name}'`, statement.line, statement.column,
                    this.moduleName))
            return lowered
        }
        if (kind === DealStmtKind.Assign) {
            lowered.kind = StmtKind.Assign
            lowered.name = this.lowerTarget(statement)
            lowered.value = this.lowerValue(statement, context)
            return lowered
        }
        if (kind === DealStmtKind.If) {
            lowered.kind = StmtKind.If
            lowered.condition = this.lowerCondition(statement, context)
            for (const inner of statement.body) lowered.body.push(this.lowerStatement(inner, context))
            for (const inner of statement.elseBody) lowered.elseBody.push(this.lowerStatement(inner, context))
            return lowered
        }
        if (kind === DealStmtKind.While) {
            lowered.kind = StmtKind.While
            lowered.condition = this.lowerCondition(statement, context)
            for (const inner of statement.body) lowered.body.push(this.lowerStatement(inner, context))
            return lowered
        }
        if (kind === DealStmtKind.Return) {
            lowered.kind = StmtKind.Return
            lowered.value = this.lowerValue(statement, context)
            return lowered
        }
        if (kind === DealStmtKind.Expr) {
            lowered.kind = StmtKind.Expression
            lowered.value = this.lowerValue(statement, context)
            return lowered
        }
        throw new DealDiagnostic(DealCode.E6000, `${dealStatementName(kind)} is not compiled yet`,
            this.moduleName, statement.line, statement.column)
    }

    /** An assignment writes a name this compiler knows; a field or an element it does not. */
    private lowerTarget(statement: DealStmt): string {
        const target = statement.target
        if (target === undefined || target.kind !== DealExprKind.Name) {
            throw new DealDiagnostic(DealCode.E6005,
                `an assignment to '${target === undefined ? "…" : target.text()}' is not compiled — this compiler writes its own locals`,
                this.moduleName, statement.line, statement.column)
        }
        if (!this.declared.has(target.name)) {
            throw new DealDiagnostic(DealCode.E2001,
                `'${target.name}' is not declared in '${this.fn.name}'`,
                this.moduleName, statement.line, statement.column, target.name.length)
        }
        return target.name
    }

    private lowerValue(statement: DealStmt, context: LoweringContext): Expr | undefined {
        const value = statement.value
        return value === undefined ? undefined : lowerDealExpression(value, context)
    }

    private lowerCondition(statement: DealStmt, context: LoweringContext): Expr {
        const expression = statement.value
        if (expression === undefined) {
            // Likewise an invariant: every construct with a condition has one by
            // the time the parser is done with it.
            throw new ExtensionError("deal", "a condition is missing", statement.line, statement.column)
        }
        return lowerDealExpression(expression, context)
    }
}

/** What a statement kind is called when the compiler refuses it. */
function dealStatementName(kind: DealStmtKind): string {
    if (kind === DealStmtKind.For) return "the C-style 'for'"
    if (kind === DealStmtKind.ForOf) return "'for … of'"
    if (kind === DealStmtKind.Break) return "'break'"
    if (kind === DealStmtKind.Continue) return "'continue'"
    if (kind === DealStmtKind.Throw) return "'throw'"
    if (kind === DealStmtKind.Delete) return "'delete'"
    if (kind === DealStmtKind.Try) return "'try'"
    if (kind === DealStmtKind.Block) return "a bare block"
    if (kind === DealStmtKind.Function) return "a nested function declaration"
    if (kind === DealStmtKind.Class) return "a nested class declaration"
    return "this statement"
}

/** The whole compiler phase: a syntax tree in, the back end's module out. */
export function lowerToCapability(file: DealFile): ModuleAst {
    const klass: DealClass | undefined = file.classes.length > 0 ? file.classes[0] : undefined
    if (klass !== undefined) {
        throw new DealDiagnostic(DealCode.E6005,
            `classes are not compiled yet ('${klass.name}') — the interpreter reads them, the compiler does not`,
            file.moduleName, klass.line, klass.column, klass.name.length)
    }
    if (file.imports.length > 0) {
        const first = file.imports[0]
        throw new DealDiagnostic(DealCode.E6005, `imports are not compiled yet ('${first.path}')`,
            file.moduleName, first.line, first.column, first.path.length)
    }
    if (file.functions.length === 0) {
        throw new DealDiagnostic(DealCode.E6005,
            "the file declares no functions — nothing would be callable", file.moduleName, 1, 1)
    }
    const moduleAst = new ModuleAst()
    moduleAst.name = file.moduleName
    for (const extern_ of runtimeExterns()) {
        moduleAst.externs.push(extern_)
    }
    for (const fn of file.functions) {
        if (fn.external) {
            throw new DealDiagnostic(DealCode.E6006,
                `'${fn.name}' is declared without a body: it is a binding to a host function, and this compiler has no host for it`,
                file.moduleName, fn.line, fn.column, fn.name.length)
        }
        if (fn.isAsync) {
            throw new DealDiagnostic(DealCode.E6005,
                `'${fn.name}' is async — compiling 'await' is not done yet`,
                file.moduleName, fn.line, fn.column, fn.name.length)
        }
        moduleAst.functions.push(new FunctionLowering(fn, file.moduleName).lower())
    }
    return moduleAst
}

/** Parse and compile, for callers that want both phases at once. */
export function parseDealModule(source: string, moduleName: string = "deal",
    declarationFile: boolean = false): ModuleAst {
    return lowerToCapability(parseDealFile(source, moduleName, declarationFile))
}

/** The whole pipeline: `.deal` text in, a loaded extension out. */
export function compileDeal(source: string, moduleName: string = "deal",
    host?: ExtensionHost, declarationFile: boolean = false): Extension {
    const moduleAst = parseDealModule(source, moduleName, declarationFile)
    const generator = new ExtensionGenerator(host ?? dealHost())
    return generator.buildModule(moduleAst, source)
}
