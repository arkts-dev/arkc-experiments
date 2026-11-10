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

import { ValueType } from "./types"

export enum ExprKind {
    IntLiteral,
    /** An integer literal carrying a 64-bit value; the source spells it `42L`. */
    LongLiteral,
    FloatLiteral,
    StringLiteral,
    BoolLiteral,
    Identifier,
    Unary,
    Binary,
    Call,
}

export class Expr {
    kind: ExprKind = ExprKind.Identifier
    line: int = 0
    column: int = 0
    intValue: int = 0
    longValue: long = 0
    floatValue: double = 0.0
    stringValue: string = ""
    boolValue: boolean = false
    name: string = ""
    op: string = ""
    operand: Expr | undefined = undefined
    left: Expr | undefined = undefined
    right: Expr | undefined = undefined
    args: Expr[] = []
}

export enum StmtKind {
    Let,
    Assign,
    If,
    While,
    Return,
    /** A bare call, for host functions that exist for their effect. */
    Expression,
}

export class Stmt {
    kind: StmtKind = StmtKind.Return
    line: int = 0
    column: int = 0
    name: string = ""
    value: Expr | undefined = undefined
    condition: Expr | undefined = undefined
    body: Stmt[] = []
    elseBody: Stmt[] = []
}

export class Param {
    name: string = ""
    type: ValueType = ValueType.I32

    constructor(name: string, type: ValueType) {
        this.name = name
        this.type = type
    }
}

export class FunctionDecl {
    name: string = ""
    line: int = 0
    column: int = 0
    params: Param[] = []
    returnType: ValueType = ValueType.VOID
    body: Stmt[] = []
}

/** A host function the extension is allowed to call, bound to a pandasm symbol. */
export class ExternDecl {
    name: string = ""
    line: int = 0
    column: int = 0
    params: Param[] = []
    returnType: ValueType = ValueType.VOID

    /**
     * `record.method`, exactly as the pandasm symbol is named. Kept as text
     * because that is what the host hands the generator (see host.ets) — the
     * source never invents a symbol, it only names one it was granted.
     */
    symbol: string = ""
}

export class ModuleAst {
    name: string = ""
    externs: ExternDecl[] = []
    functions: FunctionDecl[] = []

    functionNamed(name: string): FunctionDecl | undefined {
        for (const fn of this.functions) {
            if (fn.name === name) return fn
        }
        return undefined
    }

    externNamed(name: string): ExternDecl | undefined {
        for (const ex of this.externs) {
            if (ex.name === name) return ex
        }
        return undefined
    }
}
