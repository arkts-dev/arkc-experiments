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

// The host API bridge: one way for an embedding program to give interpreted DEAL
// code callable modules, and the only way the interpreter learns what is callable.
//
// Everything outside the language arrives here. The stdlib is not special: `std/json`
// and `std/string` are modules a host provides, built with the same declarations an
// application uses to publish `app/camera` or `host/io`. That is deliberate — it
// means the language's own library exercises the same seam as an application's, so
// the seam cannot rot, and it is the shape the self-improving runtime needs: a
// capability is a host module, whether it was written by hand or compiled from a
// generated `.deal`.
//
// **The signature is the ABI, not documentation.** A `HostFunction` declares its
// parameters and its result as DEAL types, and the interpreter checks the arguments
// against those types and the result against that type on every call. That is what
// the language's own suite pins as E8010 ("parameter 2 type mismatch: expected
// bytes", "return value 1 type mismatch: expected int, got nothing") — a host that
// is handed the wrong values must be *told*, at the boundary, rather than left to
// fail somewhere inside itself.
//
// A host that fails deliberately raises `HostError` with the code the language
// should see, so it becomes the `Error` value a `catch` binds like any other.

import { Value } from "./runtime"
import { DealType, DealTypeKind } from "./deal-ast"

/**
 * One parameter of a host function. [type] is `undefined` when the host declares
 * no type for it — a codec takes a value of any shape (a scalar, an array, `null`),
 * which is not something DEAL's type language can name, so the bridge checks what
 * the host actually declared and nothing more. A declared type *is* checked, on
 * every call.
 */
export class HostParam {
    readonly name: string
    readonly type: DealType | undefined

    constructor(name: string, type: DealType | undefined = undefined) {
        this.name = name
        this.type = type
    }
}

/**
 * A function a host provides, with the signature the interpreter checks.
 *
 * [body] is called with values already checked against [params]; what it returns is
 * checked against [result] before the interpreted program sees it. A body that
 * wants to fail says so by raising [HostError].
 */
/**
 * Who is on the other side of a call, which decides which rule reports a bad
 * argument. The language's own library is *part of the language*: a value that does
 * not fit what `std/string.length` declared is the language's runtime type check
 * (E8001), the same code every other typed boundary in the interpreter raises. A
 * *host's* module is a boundary to foreign code, and there the suite pins the ABI's
 * own code and wording (E8010, "parameter 1 type mismatch: expected bytes"). One
 * mechanism, two rules, because they answer to different specifications.
 */
export enum HostBoundary {
    Language,
    Host,
}

export class HostFunction {
    readonly name: string
    readonly params: HostParam[]
    /** `undefined` = the host declares no result type, and owns the check. */
    readonly result: DealType | undefined
    readonly body: (args: Value[]) => Value
    /**
     * Whether the host declared this function `async`. Such a function must produce
     * an *async operation*, not a plain value — the language's own suite pins the
     * refusal ("host async function must return an async operation, got number"),
     * because an operation is what `await` is defined to consume.
     */
    readonly isAsync: boolean
    /** Set by the module this function is part of: see [HostBoundary]. */
    boundary: HostBoundary = HostBoundary.Host

    constructor(name: string, params: HostParam[], result: DealType | undefined,
        body: (args: Value[]) => Value, isAsync: boolean = false) {
        this.name = name
        this.params = params
        this.result = result
        this.body = body
        this.isAsync = isAsync
    }

    /** The function as a DEAL value, for a host function used as one. */
    asValue(): Value {
        return Value.ofFunction(this.name, this.params.length, this.body)
    }

    /** `name(a: int, b: string): boolean` — for a message, or for a reader. */
    signature(): string {
        const written: string[] = []
        for (const parameter of this.params) {
            const type = parameter.type
            written.push(`${parameter.name}: ${type === undefined ? "any" : type.text()}`)
        }
        const result = this.result
        return `(${written.join(", ")}) -> ${result === undefined ? "any" : result.text()}`
    }
}

/** A module a host provides, whatever its path. */
export class HostModule {
    readonly path: string
    /** The functions, in the order they were declared. */
    readonly functions: HostFunction[] = []

    constructor(path: string, functions: HostFunction[], language: boolean = false) {
        this.path = path
        for (const fn of functions) {
            // Every function answers to the rule its module does.
            fn.boundary = language ? HostBoundary.Language : HostBoundary.Host
            this.functions.push(fn)
        }
    }

    find(name: string): HostFunction | undefined {
        for (const fn of this.functions) {
            if (fn.name === name) return fn
        }
        return undefined
    }

    /** The module as the value an import binds. */
    asValue(): Value {
        const hostModule = Value.ofInstance(`module ${this.path}`)
        for (const fn of this.functions) {
            hostModule.set(fn.name, Value.ofFunction(fn.name, fn.params.length, fn.body))
        }
        return hostModule
    }
}

/** What an async host function returns: the operation `await` will complete with. */
export function operation(result: Value): Value {
    return Value.ofAsync(result)
}

/** A refusal a host raises deliberately, in the language's own terms. */
export class HostError extends Error {
    readonly errorCode: string
    /** The message alone — `Error.message` carries the code in front of it. */
    readonly text: string

    constructor(code: string, message: string) {
        super(`${code}: ${message}`)
        this.errorCode = code
        this.text = message
    }
}

/**
 * Everything an embedding program provides: the modules interpreted code may
 * import, and the bindings a file's own body-less declarations resolve to.
 *
 * The two are different jobs and worth keeping apart. A *module* is named by the
 * import that reaches it (`import * as json from "std/json"`); a *binding* answers
 * a declaration the file wrote (`export function log(x: string): null;`), where the
 * name is the file's own.
 */
export class DealHost {
    private readonly modules: Map<string, HostModule> = new Map<string, HostModule>()
    private readonly bindings: Map<string, HostFunction> = new Map<string, HostFunction>()

    constructor(modules: HostModule[], bindings: HostFunction[] = []) {
        for (const hostModule of modules) {
            this.modules.set(hostModule.path, hostModule)
        }
        for (const fn of bindings) {
            this.bindings.set(fn.name, fn)
        }
    }

    findModule(path: string): HostModule | undefined {
        return this.modules.get(path)
    }

    binding(name: string): HostFunction | undefined {
        return this.bindings.get(name)
    }

    /**
     * A function of *any* module, by bare name — `length(s)` rather than
     * `s.length(text)`. DEAL spells these qualified, so this is the interpreter's
     * convenience, and it is deliberately kept out of the way: the file's own names
     * are resolved first, so it can never change what one of them means.
     *
     * **It is also an authority hole, and its containment is the embedder's.** The
     * import a program writes is what a host would treat as the gate on a module,
     * and a bare name goes around it: anything registered here is callable from any
     * interpreted program without an import. So an embedder that cares which code
     * may call what must register a *minimal* host — which is the intent anyway —
     * rather than relying on imports to do the gating.
     */
    unqualified(name: string): HostFunction | undefined {
        let found: HostFunction | undefined = undefined
        this.modules.forEach((hostModule: HostModule): void => {
            if (found !== undefined) return
            found = hostModule.find(name)
        })
        return found
    }

    /** This host plus more modules or bindings — how an application extends it. */
    with(modules: HostModule[], bindings: HostFunction[] = []): DealHost {
        const merged: HostModule[] = []
        this.modules.forEach((hostModule: HostModule, path: string): void => {
            merged.push(hostModule)
        })
        const names: HostFunction[] = []
        this.bindings.forEach((fn: HostFunction, name: string): void => {
            names.push(fn)
        })
        for (const hostModule of modules) {
            merged.push(hostModule)
        }
        for (const fn of bindings) {
            names.push(fn)
        }
        return new DealHost(merged, names)
    }
}

// --- declaring one, without ceremony -----------------------------------------

/** A `HostParam`: a name, and the type it must be when the host declares one. */
export function param(name: string, type: DealType | undefined = undefined): HostParam {
    return new HostParam(name, type)
}

/** A host function: `hostFunction("length", [param("s", text())], int(), body)`. */
export function hostFunction(name: string, params: HostParam[], result: DealType | undefined,
    body: (args: Value[]) => Value, isAsync: boolean = false): HostFunction {
    return new HostFunction(name, params, result, body, isAsync)
}

/** The builtin types, as a host declares them. */
export function nullType(): DealType {
    return DealType.simple(DealTypeKind.Null, 0, 0)
}

export function boolType(): DealType {
    return DealType.simple(DealTypeKind.Bool, 0, 0)
}

export function intType(): DealType {
    return DealType.simple(DealTypeKind.Integer, 0, 0)
}

export function numberType(): DealType {
    return DealType.simple(DealTypeKind.Real, 0, 0)
}

export function textType(): DealType {
    return DealType.simple(DealTypeKind.Text, 0, 0)
}

export function bytesType(): DealType {
    return DealType.simple(DealTypeKind.Bytes, 0, 0)
}

export function tableType(): DealType {
    return DealType.simple(DealTypeKind.Table, 0, 0)
}

/** `T[]` — what a host declares when it takes or returns a list. */
export function arrayOf(element: DealType): DealType {
    return DealType.arrayOf(element, 0, 0)
}

/** `T | null` — a result a host may not have. */
export function nullableOf(element: DealType): DealType {
    return DealType.nullableOf(element, 0, 0)
}
