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
import { ExternDecl } from "./ast"
import { pandasmType } from "./types"

/**
 * A host function an extension is permitted to call, already bound to the
 * pandasm symbol that implements it. This table is the *whole* authority of the
 * extension: the source cannot name a symbol that is not here, so "what can
 * generated code reach?" is answered by reading one list — deny by default, and
 * the denial is a compile error with a position, not a runtime surprise.
 */
export class HostFunction {
    readonly alias: string
    readonly record: string
    readonly method: string
    readonly paramTypes: string[]
    readonly returnType: string

    constructor(alias: string, record: string, method: string, paramTypes: string[], returnType: string) {
        this.alias = alias
        this.record = record
        this.method = method
        this.paramTypes = paramTypes
        this.returnType = returnType
    }

    symbol(): string {
        return `${this.record}.${this.method}`
    }

    /** The `record.method:(types)` form a `call` instruction names. */
    signature(): string {
        return `${this.record}.${this.method}:(${joinTypes(this.paramTypes)})`
    }
}

export class ExtensionHost {
    readonly functions: HostFunction[]

    constructor(functions: HostFunction[]) {
        this.functions = functions
    }

    /** An empty host: the extension may compute, but may not reach anything. */
    static sealed(): ExtensionHost {
        return new ExtensionHost([])
    }

    find(alias: string): HostFunction | undefined {
        for (const fn of this.functions) {
            if (fn.alias === alias) return fn
        }
        return undefined
    }

    /**
     * Reject an extern declaration the host did not grant. Every check is a
     * compile error, so a generated extension either matches the host's real
     * signature or never reaches the assembler.
     */
    check(decl: ExternDecl): HostFunction {
        const granted = this.find(decl.name)
        if (granted === undefined) {
            throw new ExtensionError("authority",
                `'${decl.name}' is not in the host's extension API`, decl.line, decl.column)
        }
        if (decl.params.length !== granted.paramTypes.length) {
            throw new ExtensionError("authority",
                `'${decl.name}' takes ${granted.paramTypes.length} argument(s), the declaration has ${decl.params.length}`,
                decl.line, decl.column)
        }
        for (let i = 0; i < decl.params.length; i++) {
            const declared = pandasmType(decl.params[i].type)
            if (declared !== granted.paramTypes[i]) {
                throw new ExtensionError("authority",
                    `'${decl.name}' argument ${i + 1} is ${granted.paramTypes[i]} in the host, declared ${declared}`,
                    decl.line, decl.column)
            }
        }
        const declaredReturn = pandasmType(decl.returnType)
        if (declaredReturn !== granted.returnType) {
            throw new ExtensionError("authority",
                `'${decl.name}' returns ${granted.returnType} in the host, declared ${declaredReturn}`,
                decl.line, decl.column)
        }
        return granted
    }
}

export function joinTypes(types: string[]): string {
    let result = ""
    for (let i = 0; i < types.length; i++) {
        if (i > 0) result += ","
        result += types[i]
    }
    return result
}
