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

// The interpreter: the same syntax tree, executed instead of compiled.
//
// It is the third reader of `deal-ast.ets` — after the parser that built it and
// the compiler that lowers it — and the reason there is a tree at all rather than
// a lowering pass. Two jobs, both of them the point of the phase split:
//
//  - **It runs what the compiler cannot.** Types whose values would need run-time
//    checks (arrays, tables, classes, nullable), `try`/`catch`, `throw`, closures,
//    `for … of`, `has`/`delete`, the stdlib. A capability can therefore exist and
//    be used *before* anything compiles it, which is what makes the compiled tier
//    an optimisation rather than a precondition.
//  - **It is the oracle for the compiler.** Where both tiers can run the same
//    function, they must agree on every input; where they cannot, the compiler's
//    own discipline says it refuses rather than approximates. Two places where it
//    does not yet are recorded in `docs/second-brain/30_Support_Libraries/Deal_UI.md`
//    and pinned by tests: DEAL's `int` is 32-bit ([−2³¹, 2³¹−1], overflow is the
//    runtime error E8004) and the back end carries it in a 64-bit register, and
//    `+` is not a join — `"a" + 1` is an error in DEAL, while the compiled tier
//    formats it. Both are the interpreter's behaviour here, because the spec and
//    the language's own conformance suite are the authority, not the back end.
//
// Types are used *dynamically*: the interpreter has no checker, but the spec's
// run-time checks happen exactly where it names them — assignment, `return`,
// argument passing, a condition, an array element write, and construction — so
// the declared types in the tree are read at those points and a value that does
// not fit raises the language's own error (E8001 "expected int", E8003 "array
// element 1 type mismatch", …) with its position. That is also what lets an
// object literal be a class instance in one context and a `table` in another:
// the same contextual rule the spec states for construction.
//
// Errors are the language's, not the interpreter's: `DealRuntimeError` carries a
// code (E8001…E8013, the suite's own numbering) and becomes the `Error` value a
// `catch` binds; `throw` carries the record it was given. An error with no
// `catch` around it escapes to the host.

import { Value, ValueKind, Env } from "./runtime"
import { standardHost } from "./deal-std"
import { DealHost, HostBoundary, HostError, HostFunction, HostModule } from "./deal-host"
import { DealSourceReader, resolveModulePath, isDeclarationFile } from "./deal-modules"
import { decode, encode } from "./deal-json"
import { scalarLength, isHighSurrogate, isLowSurrogate } from "./deal-runtime"
import {
    DealClass, DealExpr, DealExprKind, DealField, DealFile, DealFunction, DealParam,
    DealStmt, DealStmtKind, DealType, DealTypeKind, parseDealFile,
    signatureText, declaredSignatureText,
} from "./deal-ast"

/** DEAL's `int`, exactly: signed 32-bit, and out of that range is a runtime error. */
const INT_MIN = -2147483648
const INT_MAX = 2147483647

/** The largest buffer `bytes(n)` will allocate, and the most steps a run may take. */
const MAX_BYTES = 67108864
const MAX_STEPS = 50000000

/** How deep a DEAL call may nest before the interpreter gives up. */
const MAX_DEPTH = 200

// --- what an interpretation can raise ---------------------------------------

/** Anything a `catch` clause binds. The language has one error channel. */
export class DealSignal extends Error {
    constructor(message: string) {
        super(message)
    }
}

/**
 * A runtime error the language defines: the position is part of the value, so a
 * `catch (e)` can report where it happened and a host can print it.
 */
export class DealRuntimeError extends DealSignal {
    /** The language's error code (`E8001`…). Not `code`: `Error` already has that. */
    readonly errorCode: string
    /**
     * The message on its own, without the code and the position that `toString`
     * adds — which is the text the language's own error *value* carries, and what
     * a conformance expectation records.
     */
    readonly text: string
    readonly line: int
    readonly column: int
    /**
     * What the boundary required, and what it got — the pair, on its own, for the
     * failures where the difference *is* the fault. Empty where the fault is not a
     * difference between two things (an out-of-range index, a missing module), so
     * a reader can tell "no pair applies" from "the pair is empty strings".
     *
     * This is what makes a boundary failure repairable rather than merely
     * reportable: the reference implementation's host-boundary path carries the
     * same pair, and refuses to fabricate one where none applies.
     */
    readonly expected: string
    readonly actual: string

    constructor(code: string, message: string, line: int = 0, column: int = 0,
        expected: string = "", actual: string = "") {
        super(`${code}: ${message} (line ${line}, column ${column})`)
        this.errorCode = code
        this.text = message
        this.line = line
        this.column = column
        this.expected = expected
        this.actual = actual
    }

    /** Whether this failure is a difference between two things. */
    hasExpectedActual(): boolean {
        return this.expected.length > 0
    }

    /**
     * A failure at a declared boundary, where a value was checked against a type:
     * the pair is carried beside the message rather than only inside it.
     */
    static boundary(code: string, what: string, expected: string, actual: string,
        line: int, column: int): DealRuntimeError {
        return new DealRuntimeError(code, `${what}: expected ${expected}, got ${actual}`,
            line, column, expected, actual)
    }

    /** The `Error` value `catch (e)` binds. */
    asValue(): Value {
        return errorValue(this.errorCode, this.text)
    }
}

/** A `throw`. DEAL throws an `Error` value; it is carried, not copied. */
export class DealThrown extends DealSignal {
    readonly value: Value

    constructor(value: Value, line: int, column: int) {
        super(`a thrown Error (line ${line}, column ${column})`)
        this.value = value
    }

    /** What the host prints, when nothing caught it. */
    thrownCode(): string {
        return stringFieldOf(this.value, "code")
    }

    thrownMessage(): string {
        return stringFieldOf(this.value, "message")
    }

    asValue(): Value {
        return errorValue(this.thrownCode(), this.thrownMessage())
    }
}

/** The language's `Error` shape: `{ code: string, message: string }`. */
function errorValue(code: string, message: string): Value {
    const error = Value.ofInstance("Error")
    error.set("code", Value.ofString(code))
    error.set("message", Value.ofString(message))
    return error
}

function stringFieldOf(value: Value, name: string): string {
    const field = value.get(name)
    if (field === undefined) return ""
    if (field.kind === ValueKind.StringValue) return field.stringValue
    return `${field.longValue}`
}

function runtimeError(code: string, message: string, line: int, column: int): DealRuntimeError {
    return new DealRuntimeError(code, message, line, column)
}

/**
 * Where a write goes, once its operands have been evaluated: the receiver of a
 * field or element write, and the index of an element write. Both are absent for
 * a name, whose place is its slot. Holding them here is what lets the operands be
 * evaluated *before* the value — the order v1.2 fixes and a side effect can see.
 */
class WritePlace {
    /** The receiver, for a field or an element write; absent for a name. */
    readonly container: Value | undefined
    /** The element's index, for an element write. */
    readonly index: Value | undefined

    constructor(container: Value | undefined, index: Value | undefined) {
        this.container = container
        this.index = index
    }
}

// --- one runtime's modules ---------------------------------------------------

/**
 * What a runtime needs to follow an import that is not a std module: the text of
 * other files, and the table of modules already initialized.
 *
 * One host is shared by every interpreter in a runtime, because the spec says a
 * module initializes **at most once** and later imports must see the *same* module
 * — the same closures, the same captured state. Depth-first in import order falls
 * out of the recursion; a cycle is refused rather than half-initialized, and a
 * module whose initialization raised is marked failed so later imports re-raise
 * the original error instead of trying again.
 */
export class DealModuleHost {
    private readonly reader: DealSourceReader
    private readonly host: DealHost
    private readonly values: Map<string, Value> = new Map<string, Value>()
    private readonly failures: Map<string, Throwable> = new Map<string, Throwable>()
    /** The modules currently being initialized, innermost last — the cycle check. */
    private readonly loading: string[] = []

    constructor(reader: DealSourceReader, host?: DealHost) {
        this.reader = reader
        this.host = host ?? standardHost()
    }

    /** An interpreter over a file already in hand, with this host behind it. */
    interpreter(source: string, path: string, moduleName: string): DealInterpreter {
        return new DealInterpreter(parseDealFile(source, moduleName, isDeclarationFile(path)),
            this.host, this, path)
    }

    /**
     * The value an `import` in [fromPath] binds: the module's export table,
     * initialized now if this is the first import of it.
     */
    imported(specifier: string, fromPath: string): Value {
        const path = resolveModulePath(specifier, fromPath,
            (candidate: string): boolean => this.reader(candidate) !== undefined)
        if (path === undefined) {
            throw runtimeError("E8011", `missing host module '${specifier}'`, 0, 0)
        }
        const initialized = this.values.get(path)
        if (initialized !== undefined) {
            return initialized
        }
        const failed = this.failures.get(path)
        if (failed !== undefined) {
            throw failed
        }
        if (this.loading.includes(path)) {
            throw runtimeError("E8016",
                `module cycle: ${this.loading.join(" -> ")} -> ${path}`, 0, 0)
        }
        const source = this.reader(path)
        if (source === undefined) {
            throw runtimeError("E8011", `missing host module '${specifier}'`, 0, 0)
        }
        this.loading.push(path)
        try {
            const exports = this.interpreter(source, path, path).exportTable()
            // Visible only now, after it initialized: nothing sees half a module.
            this.values.set(path, exports)
            return exports
        } catch (error) {
            this.failures.set(path, error)
            throw error
        } finally {
            this.loading.pop()
        }
    }

    /** How many modules this runtime has initialized — for a host that reports. */
    initialized(): int {
        let count = 0
        this.values.forEach((_value: Value, _path: string): void => {
            count = count + 1
        })
        return count
    }
}

// --- how a statement finishes ----------------------------------------------

enum Flow {
    Normal,
    Return,
    Break,
    Continue,
}

class Completion {
    readonly flow: Flow
    readonly value: Value

    private constructor(flow: Flow, value: Value) {
        this.flow = flow
        this.value = value
    }

    static normal(): Completion {
        return new Completion(Flow.Normal, Value.ofNull())
    }

    static returning(value: Value): Completion {
        return new Completion(Flow.Return, value)
    }

    static breaking(): Completion {
        return new Completion(Flow.Break, Value.ofNull())
    }

    static continuing(): Completion {
        return new Completion(Flow.Continue, Value.ofNull())
    }
}

// --- declared types, alongside the values ------------------------------------

/**
 * The *declared* type of each name, in the same shape as `Env`. It exists because
 * the spec's run-time checks are contextual: `let u: User = { … }` builds a User
 * rather than a table, and an assignment to a variable declared `User` must do the
 * same. The checker would call this static knowledge; without a checker the
 * interpreter carries it as it goes.
 */
class TypeEnv {
    private readonly parent: TypeEnv | undefined
    private readonly types: Map<string, DealType> = new Map<string, DealType>()

    constructor(parent?: TypeEnv) {
        this.parent = parent
    }

    define(name: string, type: DealType): void {
        this.types.set(name, type)
    }

    lookup(name: string): DealType | undefined {
        const found = this.types.get(name)
        if (found !== undefined) return found
        const parent = this.parent
        return parent === undefined ? undefined : parent.lookup(name)
    }
}

// --- the interpreter ---------------------------------------------------------

export class DealInterpreter {
    private readonly file: DealFile
    private readonly host: DealHost
    private readonly classes: Map<string, DealClass> = new Map<string, DealClass>()
    private readonly functions: Map<string, DealFunction> = new Map<string, DealFunction>()
    /**
     * One `Value` per declared function, so a declaration read twice is the *same*
     * function. Reference identity is observable (`f === id`, and a module whose
     * `makeId()` hands back one shared wrapper), so a declaration cannot mint a new
     * value per read. Only the file's top-level declarations are in here: they are
     * the ones whose closure is always the globals. A function *expression* is
     * deliberately not — it closes over the environment it was evaluated in, so a
     * fresh value per evaluation is what makes it distinct from a declaration.
     */
    private readonly declaredValues: Map<string, Value> = new Map<string, Value>()
    private readonly globals: Env = new Env()
    private readonly globalTypes: TypeEnv = new TypeEnv()
    /** One `Value` per host function, so a bare stdlib name does not allocate. */
    private readonly hostValues: Map<HostFunction, Value> = new Map<HostFunction, Value>()
    /**
     * Which function *values* are host functions.
     *
     * A member call — `json.stringify(x)` — reaches the interpreter as a value read
     * out of the module, so the bridge has to be able to recognize that value again
     * at the call. Holding the map here rather than on the value keeps `runtime.ets`
     * free of any knowledge of the bridge (which is what keeps the two from
     * importing each other).
     */
    private readonly hostCalls: Map<Value, HostFunction> = new Map<Value, HostFunction>()
    /** Where this file's own imports are resolved from, when a host is present. */
    private readonly modules: DealModuleHost | undefined
    /** The path of the file being interpreted, for relative imports. */
    private readonly path: string
    private depth: int = 0
    /**
     * How many statements and loop iterations this run has taken. The language
     * cannot express "stop", and the source may be written by a model, so the
     * interpreter has to be able to end the run itself.
     */
    private steps: int = 0
    /** The declared return type of the function being run, for `return` checks. */
    private returnType: DealType | undefined = undefined

    constructor(file: DealFile, host?: DealHost, modules?: DealModuleHost, path: string = "") {
        this.file = file
        this.host = host ?? standardHost()
        this.modules = modules
        this.path = path
        this.classes.set("Error", builtinErrorClass())
        for (const klass of file.classes) {
            this.classes.set(klass.name, klass)
        }
        for (const fn of file.functions) {
            this.functions.set(fn.name, fn)
        }
        // The per-class JSON helpers, as names in the file's own scope: the corpus
        // calls `User$fromJson(...)` unqualified, right beside the class.
        for (const klass of file.classes) {
            this.defineJsonHelpers(klass)
        }
        // An import alias is a name in the module scope, and it is how a program
        // reaches the stdlib: `import * as s from "std/string"; s.length(t)`.
        for (const imported of file.imports) {
            const hostModule = this.host.findModule(imported.path)
            if (hostModule !== undefined) {
                this.globals.define(imported.alias, this.hostModuleValue(hostModule))
                continue
            }
            const moduleHost = this.modules
            if (moduleHost !== undefined) {
                // A source module: the host reads, parses and initializes it once,
                // and hands back the same export table to every importer.
                this.globals.define(imported.alias, moduleHost.imported(imported.path, this.path))
                continue
            }
            // Left unbound it would read as an undeclared name much later, at
            // whichever line first used the alias. Saying so here says where.
            throw runtimeError("E8011",
                `missing host module '${imported.path}' (imported as '${imported.alias}')`,
                imported.line, imported.column)
        }
    }

    /** Parse a file and make an interpreter for it. */
    static of(source: string, moduleName: string = "deal", host?: DealHost): DealInterpreter {
        return new DealInterpreter(parseDealFile(source, moduleName), host)
    }

    /**
     * What an importer sees: the file's **exported** functions, as a value. A
     * declaration that is not exported is this module's own business, which is why
     * the table is built from the flags rather than from every declaration.
     */
    exportTable(): Value {
        const exports = Value.ofInstance(`module ${this.path}`)
        for (const fn of this.file.functions) {
            if (fn.exported) {
                exports.set(fn.name, this.declaredValue(fn.name, fn))
            }
        }
        // A module that exports a class exports its JSON too: `Lib.Widget$fromJson`
        // is how an importer reads a document into a class it did not define.
        for (const klass of this.file.classes) {
            if (!klass.exported) {
                continue
            }
            for (const helper of [`${klass.name}$fromJson`, `${klass.name}$toJson`]) {
                const value = this.globals.lookup(helper)
                if (value !== undefined) {
                    exports.set(helper, value)
                }
            }
            // ...and its constructor, for the same reason: a type name is not enough
            // to *build* an instance, because a field's default may call a name this
            // module never exports. The consumer asks for the instance instead of
            // assembling one it cannot finish.
            exports.set(this.classConstructorName(klass), this.constructorValue(klass))
        }
        return exports
    }

    /**
     * The two functions a class's JSON comes with: `C$fromJson(s): C | null` and
     * `C$toJson(v: C): string`.
     *
     * The pragma is a *checker's* gate — it is what makes a non-jsonable field an
     * error at the declaration — while these exist for every class, because the
     * language's own runtime cases call them on classes with no pragma. What the
     * interpreter can honour is the behaviour, and that is where the rules are: a
     * document whose keys are not exactly the declared fields is refused, an omitted
     * required field gets the default its declaration gives it, an omitted optional
     * field stays absent, and any failure is `null` rather than a throw. `toJson`
     * writes a *plain* object — no tags, because `fromJson` would reject them — and
     * raises for a value JSON cannot hold, which is the asymmetry the spec states.
     */
    private defineJsonHelpers(klass: DealClass): void {
        const fromName = `${klass.name}$fromJson`
        const toName = `${klass.name}$toJson`
        this.globals.define(fromName, Value.ofFunction(fromName, 1, (args: Value[]): Value => {
            return this.fromJsonValue(klass, args[0].stringValue)
        }))
        this.globals.define(toName, Value.ofFunction(toName, 1, (args: Value[]): Value => {
            // `toJson` *raises* for a value JSON cannot hold, unlike `fromJson`,
            // which answers `null` — and the refusal comes from the codec as a host
            // error, so it is re-raised as the language's own.
            try {
                return Value.ofString(encode(this.jsonShapeOfValue(args[0], klass, [])))
            } catch (error) {
                if (error instanceof HostError) {
                    const refusal = error
                    throw runtimeError(refusal.errorCode, refusal.text, 0, 0)
                }
                throw error
            }
        }))
    }

    /** `C$fromJson`: the class, or `null` — it never throws. */
    private fromJsonValue(klass: DealClass, text: string): Value {
        let document: Value
        try {
            document = decode(text)
        } catch (error) {
            return Value.ofNull()
        }
        const instance = this.instanceFrom(klass, document)
        return instance === undefined ? Value.ofNull() : instance
    }

    /** The instance a document describes, or `undefined` when it does not describe one. */
    private instanceFrom(klass: DealClass, document: Value): Value | undefined {
        if (document.kind !== ValueKind.ObjectValue) {
            return undefined
        }
        // A class is described by an *object*, and an array is not one: a document
        // that carries integer keys is a JSON array, and `fromJson("[1,2]")` is the
        // null the corpus pins. An *empty* array carries no keys at all and so is
        // indistinguishable from `{}` — the two decode alike, which is the collapse
        // the same case documents rather than an oversight.
        if (document.intCount() > 0) {
            return undefined
        }
        // The keys must be the declared fields and nothing else: an extra key is a
        // document about something else.
        let unknown = false
        document.fields.forEach((_field: Value, key: string): void => {
            if (this.fieldNamed(klass, key) === undefined) unknown = true
        })
        if (unknown) {
            return undefined
        }
        const instance = Value.ofInstance(this.instanceNameOf(klass))
        for (const field of klass.fields) {
            const present = document.get(field.name)
            if (present === undefined) {
                if (field.optional) {
                    continue
                }
                if (field.initial === undefined) {
                    instance.set(field.name, defaultValueOf(field.type))
                    continue
                }
                instance.set(field.name,
                    this.check(this.evaluate(field.initial, this.globals, this.globalTypes),
                        field.type, `field '${field.name}'`, field))
                continue
            }
            const decoded = this.valueFromJson(present, field.type)
            if (decoded === undefined) {
                return undefined
            }
            instance.set(field.name, decoded)
        }
        return instance
    }

    /** A JSON value as a declared DEAL type, or `undefined` when it is not one. */
    private valueFromJson(document: Value, type: DealType): Value | undefined {
        const kind = type.kind
        if (kind === DealTypeKind.Null) {
            return document.kind === ValueKind.Null ? document : undefined
        }
        if (kind === DealTypeKind.Bool) {
            return document.kind === ValueKind.Bool ? document : undefined
        }
        if (kind === DealTypeKind.Integer) {
            // JSON has one number type: a whole one is this field's int, whether the
            // reader called it an int or an integral number.
            if (document.kind === ValueKind.IntValue) return document
            if (document.kind === ValueKind.DoubleValue && isWhole(document.doubleValue)) {
                return Value.ofInt(document.doubleValue.toLong())
            }
            return undefined
        }
        if (kind === DealTypeKind.Real) {
            if (document.kind === ValueKind.DoubleValue) return document
            if (document.kind === ValueKind.IntValue) return Value.ofDouble(document.longValue.toDouble())
            return undefined
        }
        if (kind === DealTypeKind.Text) return document.kind === ValueKind.StringValue ? document : undefined
        if (kind === DealTypeKind.Bytes) return undefined
        if (kind === DealTypeKind.Table) {
            // A table field is untyped, JSON-shaped data — and only an object is one.
            return document.kind === ValueKind.ObjectValue ? document : undefined
        }
        if (kind === DealTypeKind.Array) {
            const element = type.element
            if (element === undefined) return undefined
            // The sequence this field declares, from either shape it arrives in: a
            // JSON array is a table keyed by integers, while an array the program
            // itself built is an array. Both are read element by element against the
            // declared element type below. Note that an empty JSON array and an empty
            // JSON object are one value here, exactly as they are in the reference's
            // own table model — `[]` and `{}` differ in spelling, not in kind.
            const items: Value[] = []
            if (document.kind === ValueKind.ArrayValue) {
                for (const item of document.elements) {
                    items.push(item)
                }
            } else if (document.kind === ValueKind.ObjectValue && document.className.length === 0) {
                const keys = document.intKeysAscending()
                for (let i = 0; i < keys.length; i++) {
                    items.push(document.intAt(keys[i])!)
                }
            } else {
                return undefined
            }
            // A local with the type spelled out: ArkTS does not carry a narrowing of
            // an optional into a loop body.
            const elementType: DealType = element
            const list = Value.ofArray()
            for (const item of items) {
                const decoded = this.valueFromJson(item, elementType)
                if (decoded === undefined) return undefined
                list.push(decoded)
            }
            return list
        }
        if (kind === DealTypeKind.Nullable) {
            if (document.kind === ValueKind.Null) return document
            const element = type.element
            if (element === undefined) return undefined
            return this.valueFromJson(document, element)
        }
        if (kind === DealTypeKind.Named) {
            const klass = this.classNamed(type)
            return klass === undefined ? undefined : this.instanceFrom(klass, document)
        }
        return undefined
    }

    /**
     * A value as the JSON-shaped value `toJson` writes for it: the declared fields,
     * in declaration order, with an absent optional field left out. A class field is
     * a plain object of *its* fields — not the tagged form `std/json` uses — because
     * `fromJson` validates keys strictly and would refuse a tag it did not declare.
     */
    private jsonShapeOfValue(value: Value, klass: DealClass, path: Value[]): Value {
        if (!this.fits(value, DealType.named(klass.name, 0, 0))) {
            throw runtimeError("E8001",
                `${klass.name}$toJson: expected an instance of ${klass.name}, got ${describe(value)}`, 0, 0)
        }
        // The cycle check the codec cannot make for us: this walk happens *before*
        // `encode` sees anything, so a class field that reaches back to its own
        // instance would recurse here until the stack was gone — a crash where the
        // codec's rule is "cyclic value cannot be encoded as JSON".
        for (const seen of path) {
            if (seen === value) {
                throw runtimeError("E8001", "cyclic value cannot be encoded as JSON", 0, 0)
            }
        }
        path.push(value)
        const written = Value.ofObject()
        for (const field of klass.fields) {
            const held = value.get(field.name)
            if (held === undefined) {
                continue
            }
            written.set(field.name, this.jsonShapeOfField(held, field.type, field.name, path))
        }
        path.pop()
        return written
    }

    private jsonShapeOfField(value: Value, type: DealType, what: string, path: Value[]): Value {
        const kind = type.kind
        if (kind === DealTypeKind.Null) return Value.ofNull()
        if (kind === DealTypeKind.Array) {
            const element = type.element
            const elementType: DealType | undefined = element
            const list = Value.ofArray()
            for (const item of value.elements) {
                if (elementType === undefined) {
                    list.push(item)
                    continue
                }
                list.push(this.jsonShapeOfField(item, elementType, what, path))
            }
            return list
        }
        if (kind === DealTypeKind.Nullable) {
            if (value.kind === ValueKind.Null) return value
            const element = type.element
            if (element === undefined) return value
            return this.jsonShapeOfField(value, element, what, path)
        }
        if (kind === DealTypeKind.Named) {
            const nested = this.classNamed(type)
            if (nested === undefined) {
                throw runtimeError("E8001", `'${what}' is not jsonable: '${type.text()}' is unknown`, 0, 0)
            }
            return this.jsonShapeOfValue(value, nested, path)
        }
        // Everything else is written as it stands, and the codec is what refuses a
        // value JSON cannot hold — bytes, a function, a cycle.
        return value
    }

    /**
     * A host module as the value an import binds — with every function in it
     * remembered, so that a call through the alias goes back through the bridge's
     * checks rather than straight into the host's body.
     */
    private hostModuleValue(hostModule: HostModule): Value {
        const value = Value.ofInstance(`module ${hostModule.path}`)
        for (const fn of hostModule.functions) {
            const fnValue = fn.asValue()
            this.hostCalls.set(fnValue, fn)
            value.set(fn.name, fnValue)
        }
        return value
    }

    /** Whether the file defines or declares this function. */
    has(name: string): boolean {
        return this.functions.has(name)
    }

    names(): string[] {
        const found: string[] = []
        this.functions.forEach((fn: DealFunction, name: string): void => {
            found.push(name)
        })
        return found
    }

    /** Call one of the file's functions. The way in, and the way out. */
    call(name: string, args: Value[]): Value {
        const fn = this.functions.get(name)
        if (fn === undefined) {
            throw runtimeError("E8011", `missing host export '${name}'`, 0, 0)
        }
        return this.invoke(fn, args, this.globals, this.globalTypes)
    }

    // --- calls -------------------------------------------------------------

    private invoke(fn: DealFunction, args: Value[], closure: Env, closureTypes: TypeEnv): Value {
        if (this.depth >= MAX_DEPTH) {
            throw runtimeError("E8014", `call depth ${MAX_DEPTH} exceeded`, fn.line, fn.column)
        }
        this.depth = this.depth + 1
        if (fn.external) {
            // Declared without a body: the *host* implements it, by that name.
            // Deliberately not the stdlib table — std is what an `import` reaches,
            // and a declaration in the file is a binding to whatever embeds the
            // interpreter. Conflating the two would let `function log(x: string):
            // null;` quietly mean `std/console.log`.
            const binding = this.host.binding(fn.name)
            this.depth = this.depth - 1
            if (binding === undefined) {
                throw runtimeError("E8011", `missing host export '${fn.name}'`, fn.line, fn.column)
            }
            return binding.body(args)
        }
        if (args.length !== fn.params.length) {
            throw runtimeError("E8010",
                `${fn.name} takes ${fn.params.length} argument(s), got ${args.length}`, fn.line, fn.column)
        }
        const scope = new Env(closure)
        const types = new TypeEnv(closureTypes)
        for (let i = 0; i < fn.params.length; i++) {
            const parameter = fn.params[i]
            // Strict: a parameter's declared type is not the callee's to widen, so
            // an arity-extended value is refused here rather than adapted.
            scope.define(parameter.name,
                this.check(args[i], parameter.type, `parameter '${parameter.name}'`, fn, true))
            types.define(parameter.name, parameter.type)
        }
        const outer = this.returnType
        this.returnType = fn.returnType
        let completion: Completion
        try {
            completion = this.run(fn.body, scope, types)
        } finally {
            this.depth = this.depth - 1
            this.returnType = outer
        }
        // (the external path returns above, so its depth is unwound there)
        const returned = completion.flow === Flow.Return ? completion.value : Value.ofNull()
        // The declared return type is a run-time boundary: falling off the end of a
        // function that returns `int` is the same fault as returning a string.
        if (completion.flow !== Flow.Return && fn.returnType.kind !== DealTypeKind.Null) {
            throw runtimeError("E8010",
                `return value type mismatch: expected ${fn.returnType.text()}, got nothing`, fn.line, fn.column)
        }
        return this.check(returned, fn.returnType, `the result of '${fn.name}'`, fn)
    }

    /** A DEAL function as a value — what a function expression, or a name, holds. */
    private functionValue(name: string, fn: DealFunction, closure: Env, closureTypes: TypeEnv): Value {
        // The value carries the signature the declaration gave it, so a later
        // boundary can compare descriptors rather than count parameters.
        return Value.ofFunction(name, fn.params.length, (args: Value[]): Value => {
            const called = this.invoke(fn, args, closure, closureTypes)
            // A function *value* is the same declaration as a function called by
            // name, so it produces an operation too — otherwise the same source
            // would mean two things depending on how it was reached.
            return fn.isAsync ? Value.ofAsync(called) : called
        }, declaredSignatureText(fn.params, fn.returnType, fn.isAsync))
    }

    /**
     * The one value a top-level declaration denotes, made on first use.
     *
     * A name read twice has to be one function: `let f: (b: bytes) => bytes = id`
     * then `f === id` is true, and two calls to a module's `makeId()` — which
     * returns `id` — hand back one shared wrapper so a `sameId(f, g)` across the
     * module boundary sees them equal. A declaration is not a closure over a
     * call site, so remembering it per name is sound: the closure is always the
     * globals. A function *expression* goes through `functionValue` instead and
     * stays a fresh value, which is what keeps it distinct from the declaration
     * it resembles.
     */
    private declaredValue(name: string, fn: DealFunction): Value {
        const existing = this.declaredValues.get(name)
        if (existing !== undefined) {
            return existing
        }
        const value = this.functionValue(name, fn, this.globals, this.globalTypes)
        this.declaredValues.set(name, value)
        return value
    }

    // --- statements --------------------------------------------------------

    private run(statements: DealStmt[], env: Env, types: TypeEnv): Completion {
        // Nested function declarations are bound before the block runs, so a
        // function below its caller is still callable — the same forward reference
        // the top level allows.
        for (const statement of statements) {
            if (statement.kind === DealStmtKind.Function) {
                const fn = statement.fn!
                env.define(fn.name, this.functionValue(fn.name, fn, env, types))
            }
        }
        for (const statement of statements) {
            this.takeStep()
            const completion = this.execute(statement, env, types)
            if (completion.flow !== Flow.Normal) {
                return completion
            }
        }
        return Completion.normal()
    }

    private execute(statement: DealStmt, env: Env, types: TypeEnv): Completion {
        const kind = statement.kind
        if (kind === DealStmtKind.Let) {
            const declared = statement.type
            const value = this.evaluate(statement.value, env, types, declared)
            env.define(statement.name, declared === undefined
                ? value
                : this.check(value, declared, `'${statement.name}'`, statement))
            types.define(statement.name, declared ?? typeOfValue(value))
            return Completion.normal()
        }
        if (kind === DealStmtKind.Assign) {
            const target = statement.target!
            const declared = this.typeOfTarget(target, types)
            const place = this.resolveWritePlace(target, env, types)
            const value = this.evaluate(statement.value, env, types, declared)
            this.store(target, place, value, env, types)
            return Completion.normal()
        }
        if (kind === DealStmtKind.If) {
            if (this.condition(statement.value, env, types)) {
                return this.run(statement.body, new Env(env), new TypeEnv(types))
            }
            return this.run(statement.elseBody, new Env(env), new TypeEnv(types))
        }
        if (kind === DealStmtKind.While) {
            // A literal endless loop with an empty body can never make progress.
            const loopCondition = statement.value
            if (loopCondition !== undefined && loopCondition.kind === DealExprKind.Bool &&
                loopCondition.boolValue && statement.body.length === 0) {
                throw runtimeError("E8017",
                    `the run took more than ${MAX_STEPS} steps and was stopped`, statement.line, statement.column)
            }
            while (this.condition(statement.value, env, types)) {
                this.takeStep()
                const completion = this.run(statement.body, new Env(env), new TypeEnv(types))
                if (completion.flow === Flow.Break) break
                if (completion.flow === Flow.Return) return completion
            }
            return Completion.normal()
        }
        if (kind === DealStmtKind.For) {
            return this.runFor(statement, env, types)
        }
        if (kind === DealStmtKind.ForOf) {
            return this.runForOf(statement, env, types)
        }
        if (kind === DealStmtKind.Return) {
            return Completion.returning(this.evaluate(statement.value, env, types, this.returnType))
        }
        if (kind === DealStmtKind.Break) return Completion.breaking()
        if (kind === DealStmtKind.Continue) return Completion.continuing()
        if (kind === DealStmtKind.Throw) {
            const value = this.evaluate(statement.value, env, types)
            throw new DealThrown(value, statement.line, statement.column)
        }
        if (kind === DealStmtKind.Delete) {
            this.deleteTarget(statement.target!, env, types)
            return Completion.normal()
        }
        if (kind === DealStmtKind.Try) {
            try {
                return this.run(statement.body, new Env(env), new TypeEnv(types))
            } catch (error) {
                if (!(error instanceof DealSignal)) {
                    throw error
                }
                const scope = new Env(env)
                const scopeTypes = new TypeEnv(types)
                scope.define(statement.name, this.asError(error))
                scopeTypes.define(statement.name, DealType.named("Error", statement.line, statement.column))
                return this.run(statement.catchBody, scope, scopeTypes)
            }
        }
        if (kind === DealStmtKind.Block) {
            return this.run(statement.body, new Env(env), new TypeEnv(types))
        }
        if (kind === DealStmtKind.Function) {
            // Bound for the whole block already; executing the statement is a no-op.
            return Completion.normal()
        }
        if (kind === DealStmtKind.Class) {
            // A nested class is available to the whole file by name.
            const klass = statement.klass!
            this.classes.set(klass.name, klass)
            return Completion.normal()
        }
        if (kind === DealStmtKind.Expr) {
            this.evaluate(statement.value, env, types)
            return Completion.normal()
        }
        throw runtimeError("E8014", "this statement cannot be interpreted yet",
            statement.line, statement.column)
    }

    /** `for (let i: int = 0; i < n; i = i + 1)` — and the empty header. */
    private runFor(statement: DealStmt, env: Env, types: TypeEnv): Completion {
        const loopEnv = new Env(env)
        const loopTypes = new TypeEnv(types)
        const init = statement.init
        if (init !== undefined) {
            this.execute(init, loopEnv, loopTypes)
        }
        while (statement.value === undefined || this.condition(statement.value, loopEnv, loopTypes)) {
            this.takeStep()
            // A fresh binding per iteration, so a closure made inside the body sees
            // the value that iteration had: the spec's `for`-loop rule, and the
            // reason `fs[fs.length] = function(): int { return i; }` works.
            const body = new Env(loopEnv)
            const bodyTypes = new TypeEnv(loopTypes)
            this.copyBinding(statement.init, loopEnv, body, loopTypes, bodyTypes)
            const completion = this.run(statement.body, body, bodyTypes)
            if (completion.flow === Flow.Break) break
            if (completion.flow === Flow.Return) return completion
            const update = statement.update
            if (update !== undefined) {
                this.execute(update, loopEnv, loopTypes)
            }
        }
        return Completion.normal()
    }

    /**
     * The loop variable, re-bound for the iteration. A `for` whose init declares a
     * name gives each iteration its own binding; one whose init assigns does not.
     */
    private copyBinding(init: DealStmt | undefined, from: Env, to: Env,
        fromTypes: TypeEnv, toTypes: TypeEnv): void {
        if (init === undefined || init.kind !== DealStmtKind.Let) {
            return
        }
        const value = from.lookup(init.name)
        if (value !== undefined) {
            to.define(init.name, value)
        }
        const type = fromTypes.lookup(init.name)
        if (type !== undefined) {
            toTypes.define(init.name, type)
        }
    }

    /** `for (let x: int of xs)`, over an array or the scalars of a string. */
    private runForOf(statement: DealStmt, env: Env, types: TypeEnv): Completion {
        const sequence = this.evaluate(statement.value, env, types)
        const elementType = statement.type ?? DealType.simple(DealTypeKind.Null, statement.line, statement.column)
        if (sequence.kind === ValueKind.StringValue) {
            const text = sequence.stringValue
            let at: int = 0
            while (at < text.length) {
                this.takeStep()
                const width = scalarWidthAt(text, at)
                const completion = this.iterate(Value.ofString(text.substring(at, at + width)),
                    elementType, statement, env, types)
                if (completion.flow === Flow.Break) break
                if (completion.flow === Flow.Return) return completion
                at = at + width
            }
            return Completion.normal()
        }
        if (sequence.kind !== ValueKind.ArrayValue) {
            throw runtimeError("E8001", "for … of needs an array or a string",
                statement.line, statement.column)
        }
        for (const element of sequence.elements) {
            this.takeStep()
            // A deleted element ends the walk. `delete xs[2]` leaves a hole, and
            // iteration stops there rather than binding it — which is what the
            // language's own `for-of` case asserts (`delete xs[2]` over five
            // elements yields two).
            if (element.kind === ValueKind.Null) {
                break
            }
            const completion = this.iterate(element, elementType, statement, env, types)
            if (completion.flow === Flow.Break) break
            if (completion.flow === Flow.Return) return completion
        }
        return Completion.normal()
    }

    private iterate(element: Value, elementType: DealType, statement: DealStmt,
        env: Env, types: TypeEnv): Completion {
        const scope = new Env(env)
        const scopeTypes = new TypeEnv(types)
        scope.define(statement.name, element)
        scopeTypes.define(statement.name, elementType)
        return this.run(statement.body, scope, scopeTypes)
    }

    // --- expressions -------------------------------------------------------

    private evaluate(expression: DealExpr | undefined, env: Env, types: TypeEnv,
        expected?: DealType): Value {
        if (expression === undefined) {
            return Value.ofNull()
        }
        const kind = expression.kind
        if (kind === DealExprKind.Null) return Value.ofNull()
        if (kind === DealExprKind.Bool) return Value.ofBool(expression.boolValue)
        if (kind === DealExprKind.IntLiteral) return Value.ofInt(expression.intValue)
        if (kind === DealExprKind.NumberLiteral) return Value.ofDouble(expression.numberValue)
        if (kind === DealExprKind.StringLiteral) return Value.ofString(expression.stringValue)
        if (kind === DealExprKind.Template) return this.evaluateTemplate(expression, env, types)
        if (kind === DealExprKind.Name) return this.evaluateName(expression, env, types)
        if (kind === DealExprKind.Member) return this.evaluateMember(expression, env, types)
        if (kind === DealExprKind.Index) return this.evaluateIndex(expression, env, types)
        if (kind === DealExprKind.Call) return this.evaluateCall(expression, env, types)
        if (kind === DealExprKind.Unary) return this.evaluateUnary(expression, env, types)
        if (kind === DealExprKind.Await) {
            // DEAL defines no concurrent start, no scheduling and no promise: an
            // async call *is* the operation, and the operation completes during the
            // call. So there is nothing for this interpreter to suspend on — a call
            // runs to completion, and `await` yields what it completed with. An
            // `Error` raised inside the call propagates from here, which is what
            // makes `try { await f() } catch (e)` work.
            const awaited = this.evaluate(expression.target, env, types)
            const completed = awaited.completed
            return awaited.kind === ValueKind.Async && completed !== undefined ? completed : awaited
        }
        if (kind === DealExprKind.Binary) return this.evaluateBinary(expression, env, types)
        if (kind === DealExprKind.Assign) {
            const target = expression.target!
            const declared = this.typeOfTarget(target, types)
            const place = this.resolveWritePlace(target, env, types)
            const value = this.evaluate(expression.value, env, types, declared)
            this.store(target, place, value, env, types)
            return value
        }
        if (kind === DealExprKind.Array) return this.evaluateArray(expression, env, types, expected)
        if (kind === DealExprKind.ObjectLiteral) return this.evaluateObject(expression, env, types, expected)
        if (kind === DealExprKind.Function) {
            const fn = new DealFunction("<function>", expression.params, expression.result!,
                expression.body, false, expression.isAsync, false,
                expression.line, expression.column)
            return this.functionValue("<function>", fn, env, types)
        }
        if (kind === DealExprKind.Has) return this.evaluateHas(expression, env, types)
        throw runtimeError("E8014", "this expression cannot be interpreted yet",
            expression.line, expression.column)
    }

    private evaluateName(expression: DealExpr, env: Env, types: TypeEnv): Value {
        const value = env.lookup(expression.name)
        if (value !== undefined) {
            return value
        }
        // A function used as a value: `let f: (a: int) => int = add;`
        const fn = this.functions.get(expression.name)
        if (fn !== undefined) {
            return this.declaredValue(fn.name, fn)
        }
        // The conversions are values too: `let toInt: (x: number) => int = int;`
        // and `applyNumber(number, 7)` are both in the language's own suite.
        if (expression.name === "int" || expression.name === "number" || expression.name === "bytes") {
            const name = expression.name
            return Value.ofFunction(name, 1, (args: Value[]): Value => {
                return this.convert(name, args, expression)
            })
        }
        const hostFunction = this.host.unqualified(expression.name)
        if (hostFunction !== undefined) {
            // The same `Value` every time: a fresh one per evaluation would grow
            // `hostValues`/`hostCalls` for as long as the program runs.
            const cached = this.hostValues.get(hostFunction)
            if (cached !== undefined) {
                return cached
            }
            const value = hostFunction.asValue()
            this.hostValues.set(hostFunction, value)
            this.hostCalls.set(value, hostFunction)
            return value
        }
        throw runtimeError("E8001", `'${expression.name}' is not declared`,
            expression.line, expression.column)
    }

    private evaluateMember(expression: DealExpr, env: Env, types: TypeEnv): Value {
        const target = this.evaluate(expression.target, env, types)
        const name = expression.name
        if (target.kind === ValueKind.ArrayValue) {
            // `length` is a compiler-resolved intrinsic on arrays (and bytes), not
            // a field: it is answered here rather than found.
            if (name === "length") {
                return Value.ofInt(target.elements.length.toLong())
            }
            throw runtimeError("E8001", `an array has no field '${name}'`,
                expression.line, expression.column)
        }
        if (target.kind === ValueKind.Bytes) {
            // `length` is the same compiler-resolved intrinsic arrays have: bytes
            // is the other type it is available on.
            if (name === "length") {
                const buffer = target.bytes
                return Value.ofInt(buffer === undefined ? 0 : buffer.length.toLong())
            }
            throw runtimeError("E8001", `bytes have no field '${name}'`,
                expression.line, expression.column)
        }
        if (target.className.startsWith("module ")) {
            // A module member is a *statically known* export, not a table read:
            // there is no "null for a name that is not there" to fall back on.
            const member = target.get(name)
            if (member === undefined) {
                const path = target.className.substring("module ".length)
                if (this.host.findModule(path) !== undefined) {
                    // A host module: the language's own words for this are the E8011
                    // "missing host export", which is what the suite pins.
                    throw runtimeError("E8011", `missing host export '${name}'`,
                        expression.line, expression.column)
                }
                throw runtimeError("E2004", `'${path}' does not export '${name}'`,
                    expression.line, expression.column)
            }
            return member
        }
        if (target.kind === ValueKind.ObjectValue) {
            const field = target.get(name)
            // A field that is not there reads as null, which is what makes an
            // optional field nullable at the read site and what a deleted field
            // reads as; the target's type check is where that becomes an error.
            return field === undefined ? Value.ofNull() : field
        }
        throw runtimeError("E8001", `cannot read '${name}' from ${describe(target)}`,
            expression.line, expression.column)
    }

    private evaluateIndex(expression: DealExpr, env: Env, types: TypeEnv): Value {
        const target = this.evaluate(expression.target, env, types)
        const index = this.evaluate(expression.index, env, types)
        if (target.kind === ValueKind.ArrayValue) {
            const at = this.arrayIndex(index, expression, "negative array index")
            if (at >= target.elements.length) {
                // Past the end reads as null, and the target's type check is what
                // reports it — E8001 "expected int" rather than a bounds error.
                return Value.ofNull()
            }
            return target.elements[at]
        }
        if (target.kind === ValueKind.Bytes) {
            const buffer = target.bytes
            const at = this.byteIndex(buffer, index, expression)
            return Value.ofInt(buffer![at].toLong())
        }
        if (target.kind === ValueKind.ObjectValue) {
            // A table addresses its two key spaces by their own spellings: `t[1]` is
            // the *integer* key 1 and `t["1"]` the string key "1", and neither
            // reaches the other. That separation is what keeps an array-like table
            // (a parsed JSON array) distinct from one with named fields.
            if (index.kind === ValueKind.IntValue) {
                const element = target.intAt(index.longValue.toInt())
                return element === undefined ? Value.ofNull() : element
            }
            if (index.kind !== ValueKind.StringValue) {
                throw runtimeError("E8001", "a table index must be a string or an int",
                    expression.line, expression.column)
            }
            const field = target.get(index.stringValue)
            return field === undefined ? Value.ofNull() : field
        }
        throw runtimeError("E8001", `cannot index ${describe(target)}`,
            expression.line, expression.column)
    }

    private evaluateTemplate(expression: DealExpr, env: Env, types: TypeEnv): Value {
        let text = ""
        for (let i = 0; i < expression.elements.length; i++) {
            text += expression.texts[i]
            const hole = this.evaluate(expression.elements[i], env, types,
                DealType.simple(DealTypeKind.Text, expression.line, expression.column))
            // A hole is a string: DEAL has no implicit conversion, so an `int` here
            // is the same fault as passing one where a string is expected.
            if (hole.kind !== ValueKind.StringValue) {
                throw runtimeError("E8001", `a template hole must be a string, got ${describe(hole)}`,
                    expression.line, expression.column)
            }
            text += hole.stringValue
        }
        text += expression.texts[expression.texts.length - 1]
        return Value.ofString(text)
    }

    private evaluateUnary(expression: DealExpr, env: Env, types: TypeEnv): Value {
        const operand = this.evaluate(expression.target, env, types)
        if (expression.name === "!") {
            if (operand.kind !== ValueKind.Bool) {
                throw runtimeError("E8001", `'!' needs a boolean, got ${describe(operand)}`,
                    expression.line, expression.column)
            }
            return Value.ofBool(!operand.boolValue)
        }
        if (operand.kind === ValueKind.IntValue) {
            return Value.ofInt(this.checkedInt(-operand.longValue, expression))
        }
        if (operand.kind === ValueKind.DoubleValue) {
            return Value.ofDouble(-operand.doubleValue)
        }
        throw runtimeError("E8001", `unary '-' needs a number, got ${describe(operand)}`,
            expression.line, expression.column)
    }

    private evaluateBinary(expression: DealExpr, env: Env, types: TypeEnv): Value {
        const op = expression.name
        // The two that do not evaluate both sides.
        if (op === "&&" || op === "||") {
            const left = this.asBoolean(this.evaluate(expression.left, env, types), expression)
            if (op === "&&" && !left) return Value.ofBool(false)
            if (op === "||" && left) return Value.ofBool(true)
            return Value.ofBool(this.asBoolean(this.evaluate(expression.right, env, types), expression))
        }
        const left = this.evaluate(expression.left, env, types)
        const right = this.evaluate(expression.right, env, types)
        if (op === "===" || op === "!==") {
            const equal = this.equal(left, right)
            return Value.ofBool(op === "===" ? equal : !equal)
        }
        if (op === "<" || op === "<=" || op === ">" || op === ">=") {
            return Value.ofBool(this.compare(op, left, right, expression))
        }
        return this.arith(op, left, right, expression)
    }

    private evaluateArray(expression: DealExpr, env: Env, types: TypeEnv, expected?: DealType): Value {
        const array = Value.ofArray()
        const elementType = expected !== undefined && expected.kind === DealTypeKind.Array
            ? expected.element : undefined
        for (const item of expression.elements) {
            array.push(this.evaluate(item, env, types, elementType))
        }
        if (elementType !== undefined) {
            for (let i = 0; i < array.elements.length; i++) {
                // The spec checks an array's elements against its element type at
                // the boundary; the message is the suite's, with the place added.
                const element = array.elements[i]
                const fits = this.fits(element, elementType)
                if (!fits) {
                    throw runtimeError("E8003",
                        `array element ${i + 1} type mismatch: expected ${elementType.text()}, got ${describe(element)}`,
                        expression.line, expression.column)
                }
            }
        }
        return array
    }

    /**
     * An object literal is two things, and which one is the context's answer: a
     * `table` on its own, a class instance where a class type is expected. The
     * defaults are evaluated per construction, so two instances never share an
     * array or a nested object.
     */
    private evaluateObject(expression: DealExpr, env: Env, types: TypeEnv, expected?: DealType): Value {
        const named = expected === undefined ? undefined : this.classNamed(expected)
        if (named === undefined) {
            // A class this file only names through an import alias (`P.Provider`):
            // it has to be built by the module that declares it, since a default may
            // call a name that module keeps private. The literal's properties are
            // evaluated here — they are written here — and travel with the request.
            const foreign = expected === undefined ? undefined : this.foreignConstructor(expected)
            if (foreign !== undefined) {
                const provided = Value.ofObject()
                for (const property of expression.properties) {
                    provided.set(property.name, this.evaluate(property.value, env, types))
                }
                return foreign.call!([provided])
            }
            const table = Value.ofObject()
            for (const property of expression.properties) {
                table.set(property.name, this.evaluate(property.value, env, types))
            }
            return table
        }
        // Held in a fresh, non-nullable local: ArkTS does not carry the narrowing
        // of an optional into the code below the guard.
        const klass: DealClass = named
        // The nominal name the value carries: `@module/Class`. It is what the JSON
        // tag writes (`__classname`), and it keeps two classes that happen to share
        // a name in two modules from being the same class.
        const instance = Value.ofInstance(this.instanceNameOf(klass))
        for (const field of klass.fields) {
            if (field.initial === undefined && field.optional) {
                // `nick?: string` is a field that may simply not be there: omitting
                // it leaves it absent, which is what makes `has (u.nick)` false and
                // a read null. Only a field with a default has one.
                continue
            }
            const value = field.initial !== undefined
                ? this.evaluate(field.initial, env, types, field.type)
                : defaultValueOf(field.type)
            instance.set(field.name, this.check(value, field.type, `field '${field.name}'`, expression))
        }
        for (const property of expression.properties) {
            const field = this.fieldNamed(klass, property.name)
            if (field === undefined) {
                throw runtimeError("E8007", `extra field '${property.name}' in class '${klass.name}'`,
                    expression.line, expression.column)
            }
            const value = this.evaluate(property.value, env, types, field.type)
            instance.set(property.name,
                this.check(value, field.type, `field '${property.name}'`, expression))
        }
        return instance
    }

    private evaluateHas(expression: DealExpr, env: Env, types: TypeEnv): Value {
        const target = this.evaluate(expression.target, env, types)
        if (target.kind === ValueKind.ArrayValue || target.kind === ValueKind.Bytes) {
            return Value.ofBool(expression.name === "length")
        }
        if (target.kind === ValueKind.ObjectValue) {
            return Value.ofBool(target.get(expression.name) !== undefined)
        }
        return Value.ofBool(false)
    }

    /** The argument values of a call, in order. */
    private argumentsOf(expression: DealExpr, env: Env, types: TypeEnv): Value[] {
        const args: Value[] = []
        for (const argument of expression.elements) {
            args.push(this.evaluate(argument, env, types))
        }
        return args
    }

    private evaluateCall(expression: DealExpr, env: Env, types: TypeEnv): Value {
        const callee = expression.target!
        // The callee is resolved *before* the arguments are evaluated, whichever
        // kind it is: an argument may reassign the very name or field the callee is
        // read from, and the language pins the read to happen first (spec
        // Operational semantics rule 1 — for `box.cbMaybe(retarget(box).x)` the call
        // invokes the binding the field held *before* the argument reassigned it).
        // A name is a lookup, so nothing is evaluated for it; a member is an
        // expression, and its value is read here and kept for the dispatch below.
        if (callee.kind === DealExprKind.Name) {
            const local = env.lookup(callee.name)
            // The compiler-provided conversions first: they are the language's, not
            // the stdlib's, and they are the only calls the spec names by type.
            if (callee.name === "int" || callee.name === "number" || callee.name === "bytes") {
                return this.convert(callee.name, this.argumentsOf(expression, env, types), expression)
            }
            const args = this.argumentsOf(expression, env, types)
            if (local !== undefined) {
                const hostFn = this.hostCalls.get(local)
                if (hostFn !== undefined) {
                    return this.callHost(hostFn, args, expression)
                }
                if (local.kind !== ValueKind.Function) {
                    throw runtimeError("E8001", `'${callee.name}' is not callable — it holds ${describe(local)}`,
                        expression.line, expression.column)
                }
                return this.callValue(local, args, expression)
            }
            // The file's own functions come first, body-less ones included: a
            // declaration is satisfied by a host *binding* and by nothing else, so
            // it must not be shadowed by a stdlib function of the same name.
            const declared = this.functions.get(callee.name)
            if (declared !== undefined) {
                return this.declaredValue(declared.name, declared).call!(args)
            }
            // Then the stdlib by bare name — `length(s)`, which the compiled tier
            // and the `.dealui` language both accept. DEAL spells it qualified, so
            // this is a convenience, and it is deliberately *after* the file's own
            // names so that it can never change what a declaration means.
            const hostFunction = this.host.unqualified(callee.name)
            if (hostFunction !== undefined) {
                return this.callHost(hostFunction, args, expression)
            }
            throw runtimeError("E8011", `missing host export '${callee.name}'`,
                expression.line, expression.column)
        }
        // `s.length(text)`: the callee is a member, so the module is a value. Read
        // before the arguments, per the rule above — this is the read the corpus
        // observes when an argument reassigns the field being called.
        const member = this.evaluate(callee, env, types)
        const args = this.argumentsOf(expression, env, types)
        const hostFn = this.hostCalls.get(member)
        if (hostFn !== undefined) {
            return this.callHost(hostFn, args, expression)
        }
        if (member.kind === ValueKind.Function) {
            return this.callValue(member, args, expression)
        }
        throw runtimeError("E8001", `${callee.text()} is not callable`,
            expression.line, expression.column)
    }

    private callValue(fn: Value, args: Value[], expression: DealExpr): Value {
        const body = fn.call
        if (body === undefined) {
            throw runtimeError("E8001", "expected function", expression.line, expression.column)
        }
        const arity = fn.longValue.toInt()
        if (args.length !== arity) {
            throw runtimeError("E8010",
                `${fn.stringValue} takes ${arity} argument(s), got ${args.length}`,
                expression.line, expression.column)
        }
        return body(args)
    }

    /**
     * Calling a host function — the boundary the bridge exists for.
     *
     * The host's *declaration* is the ABI: an argument is checked against each
     * declared parameter type, and the result against the declared result type, so
     * a host is never handed a value it did not ask for and the interpreted program
     * never receives one it cannot represent. A parameter or result the host left
     * untyped is the host's own business, and a host that refuses says so by raising
     * `HostError` — which becomes the `Error` value a `catch` binds, like any other
     * fault the language has.
     */
    private callHost(fn: HostFunction, args: Value[], expression: DealExpr): Value {
        if (args.length !== fn.params.length) {
            throw runtimeError("E8010",
                `${fn.name} takes ${fn.params.length} argument(s), got ${args.length}`,
                expression.line, expression.column)
        }
        for (let i = 0; i < args.length; i++) {
            const declared = fn.params[i].type
            if (declared !== undefined && !this.fits(args[i], declared)) {
                // Two rules, because the two sides answer to different
                // specifications: the language's own library is the language, so a
                // bad argument is its runtime type check (E8001, "expected table");
                // a host module is a boundary to foreign code, where the suite pins
                // the ABI's code and wording (E8010, "parameter 1 type mismatch:
                // expected bytes").
                if (fn.boundary === HostBoundary.Language) {
                    throw runtimeError("E8001",
                        `parameter ${i + 1}: expected ${declared.text()}, got ${describe(args[i])}`,
                        expression.line, expression.column)
                }
                throw runtimeError("E8010",
                    `parameter ${i + 1} type mismatch: expected ${declared.text()}`,
                    expression.line, expression.column)
            }
        }
        let result: Value
        try {
            result = fn.body(args)
        } catch (error) {
            if (error instanceof HostError) {
                const refusal = error
                throw runtimeError(refusal.errorCode, refusal.text, expression.line, expression.column)
            }
            throw error
        }
        if (fn.isAsync && result.kind !== ValueKind.Async) {
            // The language's own wording for this: an operation is what `await` is
            // defined to consume, so a host that declared itself async and returned
            // a plain value has not answered the call.
            throw runtimeError("E8010",
                `host async function must return an async operation, got ${describe(result)}`,
                expression.line, expression.column)
        }
        const declared = fn.result
        if (declared !== undefined && !this.fits(result, declared)) {
            if (fn.boundary === HostBoundary.Language) {
                throw runtimeError("E8001",
                    `${fn.name}: expected ${declared.text()} back, got ${describe(result)}`,
                    expression.line, expression.column)
            }
            throw runtimeError("E8010",
                `return value 1 type mismatch: expected ${declared.text()}, got ${describe(result)}`,
                expression.line, expression.column)
        }
        return result
    }

    /** `int(x)`, `number(x)`, `bytes(n)` — the language's own conversions. */
    private convert(name: string, args: Value[], expression: DealExpr): Value {
        if (args.length !== 1) {
            throw runtimeError("E8010", `${name} takes one argument`, expression.line, expression.column)
        }
        const value = args[0]
        if (name === "bytes") {
            if (value.kind !== ValueKind.IntValue) {
                throw runtimeError("E8001", `expected int, got ${describe(value)}`,
                    expression.line, expression.column)
            }
            // Checked on the value that is *used*: a long outside int32 could pass a
            // `long < 0` test and then truncate to a negative size for the allocator.
            const size = value.longValue.toInt()
            if (size < 0) {
                // The suite's own code and wording for this one.
                throw runtimeError("E8012", "bytes length must be non-negative",
                    expression.line, expression.column)
            }
            if (size > MAX_BYTES) {
                // An allocation a program can ask for is an allocation it can be
                // denied: the interpreted tier runs code nobody reviewed.
                throw runtimeError("E8001",
                    `bytes length ${size} is past the ${MAX_BYTES} this interpreter will allocate`,
                    expression.line, expression.column)
            }
            return Value.ofBytes(size)
        }
        if (name === "int") {
            if (value.kind === ValueKind.IntValue) return value
            if (value.kind === ValueKind.Null) {
                throw runtimeError("E8001", "cannot convert null to int", expression.line, expression.column)
            }
            if (value.kind !== ValueKind.DoubleValue) {
                throw runtimeError("E8001", `expected int, got ${describe(value)}`,
                    expression.line, expression.column)
            }
            const numeric = value.doubleValue
            if (Number.isNaN(numeric)) {
                throw runtimeError("E8001", "expected int, got NaN", expression.line, expression.column)
            }
            if (!Number.isFinite(numeric)) {
                throw runtimeError("E8001", "expected int, got infinity",
                    expression.line, expression.column)
            }
            if (numeric !== Math.floor(numeric)) {
                throw runtimeError("E8001", "expected int, got non-integer number",
                    expression.line, expression.column)
            }
            const whole = numeric.toLong()
            if (whole < INT_MIN.toLong() || whole > INT_MAX.toLong()) {
                throw runtimeError("E8004", "int out of range", expression.line, expression.column)
            }
            return Value.ofInt(whole)
        }
        if (value.kind === ValueKind.DoubleValue) return value
        if (value.kind === ValueKind.Null) {
            throw runtimeError("E8001", "cannot convert null to number", expression.line, expression.column)
        }
        if (value.kind !== ValueKind.IntValue) {
            throw runtimeError("E8001", `expected number, got ${describe(value)}`,
                expression.line, expression.column)
        }
        return Value.ofDouble(value.longValue.toDouble())
    }

    // --- assignment --------------------------------------------------------

    /**
     * The receiver and the index of a write, evaluated once, in the order the
     * language fixes: the receiver, then the index. It is observable order — a
     * side-effecting receiver, index and right-hand side record themselves in
     * exactly that sequence (the corpus's `bytes-write-single-evaluation`) — so
     * the place is resolved *before* the value is evaluated, not inside the
     * write. A name has no receiver and no index: its place is the slot itself.
     */
    private resolveWritePlace(target: DealExpr, env: Env, types: TypeEnv): WritePlace {
        const kind = target.kind
        if (kind === DealExprKind.Name) {
            return new WritePlace(undefined, undefined)
        }
        if (kind === DealExprKind.Member) {
            return new WritePlace(this.evaluate(target.target, env, types), undefined)
        }
        if (kind === DealExprKind.Index) {
            const container = this.evaluate(target.target, env, types)
            return new WritePlace(container, this.evaluate(target.index, env, types))
        }
        // The parser admits only a name, a field or an element as a target, so
        // this arm is unreachable — it is here so the miss is a sentence.
        throw runtimeError("E8014", "this assignment target cannot be interpreted yet",
            target.line, target.column)
    }

    private store(target: DealExpr, place: WritePlace, value: Value, env: Env, types: TypeEnv): void {
        const kind = target.kind
        if (kind === DealExprKind.Name) {
            const declared = types.lookup(target.name)
            const checked = declared === undefined
                ? value : this.check(value, declared, `'${target.name}'`, target)
            // A slot that exists is written in place, so a closure that captured the
            // name sees the new value — capture is by binding, not by value.
            if (!writeInto(env, target.name, checked)) {
                env.define(target.name, checked)
            }
            return
        }
        if (kind === DealExprKind.Member) {
            const container = place.container!
            if (container.kind !== ValueKind.ObjectValue) {
                throw runtimeError("E8001", `cannot write '${target.name}' into ${describe(container)}`,
                    target.line, target.column)
            }
            if (container.className.startsWith("module ")) {
                // A module is what the host published: writing it would change what
                // every later import binds, and the host's own call checks are keyed
                // to the values it handed out.
                throw runtimeError("E8001",
                    `'${container.className.substring("module ".length)}' is a module — its exports cannot be assigned`,
                    target.line, target.column)
            }
            container.set(target.name, value)
            return
        }
        if (kind === DealExprKind.Index) {
            const container = place.container!
            const index = place.index!
            if (container.kind === ValueKind.ArrayValue) {
                const at = index.kind === ValueKind.IntValue ? index.longValue.toInt() : -1
                if (index.kind !== ValueKind.IntValue || at < 0 || at > container.elements.length) {
                    throw runtimeError("E8002", "array index out of bounds", target.line, target.column)
                }
                const declared = this.elementTypeOf(target.target!, types)
                const checked = declared === undefined
                    ? value : this.check(value, declared, "an array element", target)
                if (at === container.elements.length) {
                    container.elements.push(checked)
                } else {
                    container.elements[at] = checked
                }
                return
            }
            if (container.kind === ValueKind.Bytes) {
                const buffer = container.bytes
                const at = this.byteIndex(buffer, index, target)
                if (value.kind !== ValueKind.IntValue) {
                    throw runtimeError("E8001", `a byte must be an int, got ${describe(value)}`,
                        target.line, target.column)
                }
                // `byte` is a predefined type name in ArkTS, so the local is not
                // called that.
                const octet = value.longValue
                if (octet < 0 || octet > 255) {
                    throw runtimeError("E8013", "bytes value out of range",
                        target.line, target.column)
                }
                buffer![at] = octet.toByte()
                return
            }
            if (container.kind === ValueKind.ObjectValue) {
                if (index.kind === ValueKind.IntValue) {
                    container.setInt(index.longValue.toInt(), value)
                    return
                }
                if (index.kind !== ValueKind.StringValue) {
                    throw runtimeError("E8001", "a table index must be a string or an int", target.line, target.column)
                }
                container.set(index.stringValue, value)
                return
            }
            throw runtimeError("E8001", `cannot index ${describe(container)}`, target.line, target.column)
        }
        throw runtimeError("E8014", "this assignment target cannot be interpreted yet",
            target.line, target.column)
    }

    /** `delete t.k` removes a field; `delete xs[i]` nils the element. */
    private deleteTarget(target: DealExpr, env: Env, types: TypeEnv): void {
        if (target.kind === DealExprKind.Member) {
            const container = this.evaluate(target.target, env, types)
            if (container.kind !== ValueKind.ObjectValue) {
                throw runtimeError("E8001", `cannot delete from ${describe(container)}`,
                    target.line, target.column)
            }
            if (container.className.startsWith("module ")) {
                throw runtimeError("E8001",
                    `'${container.className.substring("module ".length)}' is a module — its exports cannot be deleted`,
                    target.line, target.column)
            }
            container.fields.delete(target.name)
            return
        }
        if (target.kind === DealExprKind.Index) {
            const container = this.evaluate(target.target, env, types)
            const index = this.evaluate(target.index, env, types)
            if (container.kind === ValueKind.ArrayValue) {
                const at = this.arrayIndex(index, target, "negative array index")
                if (at > container.elements.length) {
                    throw runtimeError("E8002", "array index out of bounds", target.line, target.column)
                }
                if (at === container.elements.length) {
                    // Deleting where a write would append does nothing at all —
                    // it is not a write, so the length does not change.
                    return
                }
                container.elements[at] = Value.ofNull()
                return
            }
            if (container.kind === ValueKind.ObjectValue) {
                if (index.kind === ValueKind.IntValue) {
                    // The integer delete, and the string one below, are different
                    // keys: `delete t["1"]` cannot remove the integer key 1.
                    container.intFields.delete(index.longValue.toInt())
                    return
                }
                if (index.kind !== ValueKind.StringValue) {
                    throw runtimeError("E8001", "a table index must be a string or an int", target.line, target.column)
                }
                container.fields.delete(index.stringValue)
                return
            }
        }
        throw runtimeError("E8014", "this delete target cannot be interpreted yet",
            target.line, target.column)
    }

    /**
     * A byte subscript: an int, and inside the buffer. Both directions are
     * rejected by the spec (`0 <= i < b.length`), where an *array* read past the
     * end yields null and lets the target's type check complain — the two types
     * really do differ here.
     */
    private byteIndex(buffer: Uint8Array | undefined, index: Value, expression: DealExpr): int {
        if (index.kind !== ValueKind.IntValue) {
            throw runtimeError("E8001", `a bytes index must be an int, got ${describe(index)}`,
                expression.line, expression.column)
        }
        const at = index.longValue
        const size = buffer === undefined ? 0 : buffer.length
        if (at < 0 || at >= size.toLong()) {
            throw runtimeError("E8012", "bytes index out of bounds",
                expression.line, expression.column)
        }
        return at.toInt()
    }

    /** An array subscript, refused when it is negative. */
    private arrayIndex(index: Value, expression: DealExpr, negativeMessage: string): int {
        if (index.kind !== ValueKind.IntValue) {
            throw runtimeError("E8001", `an array index must be an int, got ${describe(index)}`,
                expression.line, expression.column)
        }
        const at = index.longValue
        if (at < 0) {
            throw runtimeError("E8002", negativeMessage, expression.line, expression.column)
        }
        return at.toInt()
    }

    private typeOfTarget(target: DealExpr, types: TypeEnv): DealType | undefined {
        if (target.kind === DealExprKind.Name) {
            return types.lookup(target.name)
        }
        if (target.kind === DealExprKind.Member) {
            const objectType = this.typeOfTarget(target.target!, types)
            const klass = objectType === undefined ? undefined : this.classNamed(objectType)
            const field = klass === undefined ? undefined : this.fieldNamed(klass, target.name)
            return field === undefined ? undefined : field.type
        }
        if (target.kind === DealExprKind.Index) {
            return this.elementTypeOf(target.target!, types)
        }
        return undefined
    }

    private elementTypeOf(target: DealExpr, types: TypeEnv): DealType | undefined {
        const declared = this.typeOfTarget(target, types)
        if (declared !== undefined && declared.kind === DealTypeKind.Array) {
            return declared.element
        }
        return undefined
    }

    // --- operators ---------------------------------------------------------

    private asBoolean(value: Value, expression: DealExpr): boolean {
        if (value.kind !== ValueKind.Bool) {
            // DEAL has no implicit truthiness: a condition is a boolean, and a
            // table read used as one is checked at the condition.
            throw runtimeError("E8001", `expected boolean, got ${describe(value)}`,
                expression.line, expression.column)
        }
        return value.boolValue
    }

    private condition(expression: DealExpr | undefined, env: Env, types: TypeEnv): boolean {
        const value = this.evaluate(expression, env, types,
            DealType.simple(DealTypeKind.Bool, 0, 0))
        return this.asBoolean(value, expression!)
    }

    /** `===`, by value for scalars and by identity for everything else. */
    private equal(left: Value, right: Value): boolean {
        if (left.kind === ValueKind.Null || right.kind === ValueKind.Null) {
            return left.kind === right.kind
        }
        if (left.kind !== right.kind) {
            return false
        }
        if (left.kind === ValueKind.IntValue) return left.longValue === right.longValue
        if (left.kind === ValueKind.DoubleValue) return left.doubleValue === right.doubleValue
        if (left.kind === ValueKind.StringValue) return left.stringValue === right.stringValue
        if (left.kind === ValueKind.Bool) return left.boolValue === right.boolValue
        return left === right
    }

    private compare(op: string, left: Value, right: Value, expression: DealExpr): boolean {
        if (left.kind === ValueKind.IntValue && right.kind === ValueKind.IntValue) {
            const a = left.longValue
            const b = right.longValue
            if (op === "<") return a < b
            if (op === "<=") return a <= b
            if (op === ">") return a > b
            return a >= b
        }
        if (left.kind === ValueKind.DoubleValue && right.kind === ValueKind.DoubleValue) {
            const a = left.doubleValue
            const b = right.doubleValue
            // IEEE 754: NaN makes every relational comparison false.
            if (Number.isNaN(a) || Number.isNaN(b)) return false
            if (op === "<") return a < b
            if (op === "<=") return a <= b
            if (op === ">") return a > b
            return a >= b
        }
        if (left.kind === ValueKind.StringValue && right.kind === ValueKind.StringValue) {
            const order = compareScalars(left.stringValue, right.stringValue)
            if (op === "<") return order < 0
            if (op === "<=") return order <= 0
            if (op === ">") return order > 0
            return order >= 0
        }
        throw runtimeError("E8001",
            `'${op}' cannot compare ${describe(left)} with ${describe(right)}`,
            expression.line, expression.column)
    }

    /** `+ - * / % **`, on two ints or two numbers and on nothing else. */
    private arith(op: string, left: Value, right: Value, expression: DealExpr): Value {
        if (left.kind !== right.kind) {
            // `"a" + 1` is an error in DEAL: there is no implicit conversion, and
            // `+` is not a join.
            throw runtimeError("E8001",
                `'${op}' cannot mix ${describe(left)} and ${describe(right)} — DEAL converts nothing implicitly`,
                expression.line, expression.column)
        }
        if (left.kind === ValueKind.IntValue) {
            return Value.ofInt(this.intArith(op, left.longValue, right.longValue, expression))
        }
        if (left.kind === ValueKind.DoubleValue) {
            return Value.ofDouble(this.numberArith(op, left.doubleValue, right.doubleValue, expression))
        }
        // `string + string` is the one other thing `+` does, and it is a
        // concatenation; every other `+` is an error, which is what the two
        // guards above and this one together say.
        if (left.kind === ValueKind.StringValue && op === "+") {
            return Value.ofString(left.stringValue + right.stringValue)
        }
        throw runtimeError("E8001", `'${op}' needs numbers, got ${describe(left)}`,
            expression.line, expression.column)
    }

    private intArith(op: string, a: long, b: long, expression: DealExpr): long {
        if (op === "+") return this.checkedInt(a + b, expression)
        if (op === "-") return this.checkedInt(a - b, expression)
        if (op === "*") return this.checkedInt(a * b, expression)
        if (op === "/") {
            if (b === 0) {
                throw runtimeError("E8005", "integer division by zero", expression.line, expression.column)
            }
            // Rounded toward zero, which is what integer division already does.
            return this.checkedInt(a / b, expression)
        }
        if (op === "%") {
            if (b === 0) {
                throw runtimeError("E8005", "integer division by zero", expression.line, expression.column)
            }
            return a % b
        }
        if (op === "**") {
            if (b < 0) {
                throw runtimeError("E8006", "integer exponent must be non-negative",
                    expression.line, expression.column)
            }
            // Raised in floating point, as the reference does: an exponent large
            // enough to leave the type entirely is *not* an int-range overflow but a
            // value that is not an int at all, and the suite says E8001 for it
            // ("expected int, got infinity") while a finite overflow is E8004.
            const power = Math.pow(a.toDouble(), b.toDouble())
            if (Number.isNaN(power)) {
                throw runtimeError("E8001", "expected int, got NaN", expression.line, expression.column)
            }
            if (!Number.isFinite(power)) {
                throw runtimeError("E8001", "expected int, got infinity", expression.line, expression.column)
            }
            return this.checkedInt(power.toLong(), expression)
        }
        throw runtimeError("E8014", `'${op}' is not an operator`,
            expression.line, expression.column)
    }

    private numberArith(op: string, a: double, b: double, expression: DealExpr): double {
        if (op === "+") return a + b
        if (op === "-") return a - b
        if (op === "*") return a * b
        // IEEE division: by zero this is an infinity or a NaN, not an error.
        if (op === "/") return a / b
        // Floored, not truncated: `-5.0 % 2.0` is `1.0` and `5.0 % -2.0` is `-1.0`,
        // the sign following the divisor. DEAL says `int %` is a *truncated*
        // remainder, which is what makes this one the odd case rather than the rule.
        if (op === "%") {
            if (b === 0.0) return a % b
            return a - Math.floor(a / b) * b
        }
        if (op === "**") return Math.pow(a, b)
        throw runtimeError("E8014", `'${op}' is not an operator`,
            expression.line, expression.column)
    }

    /** The spec's range rule: 32 bits, and out of them is E8004. */
    private checkedInt(value: long, expression: DealExpr): long {
        if (value < INT_MIN.toLong() || value > INT_MAX.toLong()) {
            throw runtimeError("E8004", "int out of safe range", expression.line, expression.column)
        }
        return value
    }

    /** One more step, and the budget that ends a run which will not end itself. */
    private takeStep(): void {
        this.steps = this.steps + 1
        if (this.steps > MAX_STEPS) {
            throw runtimeError("E8017",
                `the run took more than ${MAX_STEPS} steps and was stopped`, 0, 0)
        }
    }

    // --- the run-time type checks -----------------------------------------

    private check(value: Value, type: DealType, what: string, site: DealExpr | DealStmt | DealFunction | DealField,
        strict: boolean = false): Value {
        const extended = this.extendArity(value, type, what, site, strict)
        if (extended !== undefined) {
            return extended
        }
        const sequence = this.asSequence(value, type, site)
        if (sequence !== undefined) {
            return sequence
        }
        if (this.fits(value, type)) {
            return value
        }
        throw DealRuntimeError.boundary("E8001", what, type.text(), describe(value),
            // @SuppressWarnings("union-property")
            site.line, site.column)
    }

    /**
     * A table with integer keys, read as the array a declared `T[]` boundary asks
     * for.
     *
     * The language has one container, so a document JSON described as an array
     * arrives as a *table* whose keys are integers — `keys()` reports none of them
     * and a string delete cannot reach them. Assigning such a value to a `T[]` is
     * where it becomes a sequence, and where its elements are checked one by one:
     * the failure is the array's own code (E8003, "array element N type mismatch")
     * rather than the boundary's E8001, which is what makes "the array has a bad
     * element" tellable from "this is not an array".
     *
     * The conversion is deliberately **not** recursive: an element that is itself a
     * table does not become the nested array its element type asks for. The corpus
     * pins that — `bytes[][]` given `[["x"],["y"]]` fails at the first element with
     * `expected "[bytes]", actual "table"` — so at this boundary a table element is
     * a table, and `fits` decides, exactly as it does for an element of a literal.
     *
     * Returns `undefined` when this is not a table arriving at an array type, so the
     * ordinary check continues.
     */
    private asSequence(value: Value, type: DealType, site: DealExpr | DealStmt | DealFunction | DealField): Value | undefined {
        if (type.kind !== DealTypeKind.Array) {
            return undefined
        }
        // A class instance is not a sequence however it is keyed, and a table with
        // no integer keys is not one either — an empty `{}` is a table.
        if (value.kind !== ValueKind.ObjectValue || value.className.length > 0) {
            return undefined
        }
        const keys = value.intKeysAscending()
        if (keys.length === 0) {
            return undefined
        }
        const elementType = type.element
        const list = Value.ofArray()
        for (let i = 0; i < keys.length; i++) {
            const at = keys[i]
            const element = value.intAt(at)!
            if (elementType !== undefined && !this.fits(element, elementType)) {
                throw DealRuntimeError.boundary("E8003", `array element ${at + 1} type mismatch`,
                    // @SuppressWarnings("union-property")
                    elementType.text(), describe(element), site.line, site.column)
            }
            list.push(element)
        }
        return list
    }

    /**
     * Arity extension, which is the one place a function value's type and its
     * implementation may differ: a function taking M parameters may be used where
     * N >= M are expected, and the extra arguments are *silently ignored*. So the
     * value is wrapped in a function of the target's arity that passes the first M
     * through. The other direction is a mismatch, and is refused.
     *
     * Returns `undefined` when this is not a function type or not a function
     * value, so the ordinary check continues.
     */
    private extendArity(value: Value, type: DealType,
        what: string, site: DealExpr | DealStmt | DealFunction | DealField,
        strict: boolean): Value | undefined {
        if (type.kind !== DealTypeKind.Function || value.kind !== ValueKind.Function) {
            return undefined
        }
        const declared = value.longValue.toInt()
        const target = type.params.length
        if (declared === target) {
            // Same arity, so nothing to adapt — but the *types* may still differ,
            // and a value whose carried descriptor is not the declared one is the
            // E8010 the corpus pins. This is the case that was silently accepted
            // before: arity was all that was compared.
            this.checkSignature(value, type, what, site)
            return undefined
        }
        if (declared > target) {
            throw runtimeError("E8010",
                `${what}: function signature mismatch — the value takes ${declared} parameter(s), the type ${target}`,
                // @SuppressWarnings("union-property")
                site.line, site.column)
        }
        // Arity extension is allowed where a *value* is being given a wider type
        // (`let f: (int, int) => int = one` — the spec's compatibility rule), and
        // refused where the type was declared by someone else: a call argument
        // whose parameter says `(bytes, int) => bytes` does not accept a
        // `(bytes) => bytes`, and the corpus pins that as E8010. The difference is
        // the boundary, not the value, which is why it is the caller that says.
        if (strict) {
            throw new DealRuntimeError("E8010",
                `${what}: function signature mismatch — the value is '${value.signature}', the type '${signatureText(type)}'`,
                // @SuppressWarnings("union-property")
                site.line, site.column, signatureText(type), value.signature)
        }
        const inner = value
        return Value.ofFunction(inner.stringValue, target, (args: Value[]): Value => {
            const body = inner.call
            if (body === undefined) {
                return Value.ofNull()
            }
            return body(args.slice(0, declared))
        }, signatureText(type))
    }

    /**
     * A function value's *descriptor*, against the type a boundary declared.
     *
     * Arity is not a signature: `(int) => int` and `(bytes) => bytes` both take one
     * argument, and a boundary that only counted parameters would let either be
     * used as the other. The signature is carried as canonical text — the moment
     * it is built, not when it is compared — so this is a string comparison, and a
     * value with no signature (a builtin whose type is declared nowhere) is never a
     * mismatch: an unknown is not a difference.
     */
    private checkSignature(value: Value, type: DealType, what: string, site: DealExpr | DealStmt | DealFunction | DealField): void {
        const carried = value.signature
        if (carried.length === 0) {
            return
        }
        const expected = signatureText(type)
        if (carried !== expected) {
            throw new DealRuntimeError("E8010",
                `${what}: function signature mismatch — the value is '${carried}', the type '${expected}'`,
                // @SuppressWarnings("union-property")
                site.line, site.column, expected, carried)
        }
    }

    /** Whether a value is one the type admits — the spec's run-time check. */
    private fits(value: Value, type: DealType): boolean {
        const kind = type.kind
        if (kind === DealTypeKind.Null) return value.kind === ValueKind.Null
        if (kind === DealTypeKind.Bool) return value.kind === ValueKind.Bool
        if (kind === DealTypeKind.Integer) return value.kind === ValueKind.IntValue
        if (kind === DealTypeKind.Real) return value.kind === ValueKind.DoubleValue
        if (kind === DealTypeKind.Text) return value.kind === ValueKind.StringValue
        if (kind === DealTypeKind.Array) return value.kind === ValueKind.ArrayValue
        if (kind === DealTypeKind.Bytes) return value.kind === ValueKind.Bytes
        if (kind === DealTypeKind.Table) {
            return value.kind === ValueKind.ObjectValue && value.className.length === 0
        }
        if (kind === DealTypeKind.Nullable) {
            if (value.kind === ValueKind.Null) return true
            const element = type.element
            return element === undefined ? false : this.fits(value, element)
        }
        if (kind === DealTypeKind.Named) {
            if (value.kind !== ValueKind.ObjectValue) return false
            const klass = this.classNamed(type)
            if (klass === undefined) {
                // A class this file does not define: an imported type name, or one the
                // reader could not resolve to a declaration. The simple name is all
                // that is left to compare, and it is better than refusing a value
                // whose identity this file cannot spell.
                return classOf(value.className) === simpleNameOf(type.name)
            }
            // The identity is the *module-qualified* one, spelled the way an instance
            // carries it — so `lib_a`'s `Point` is not `lib_b`'s `Point` even though
            // both are named `Point`, which is what crossing one through an untyped
            // table into the other's check has to refuse.
            return value.className === this.instanceNameOf(klass)
        }
        if (kind === DealTypeKind.Function) {
            // Arity extension is handled by [extendArity] before this is reached,
            // so by here the arity must be exact.
            return value.kind === ValueKind.Function && value.longValue.toInt() <= type.params.length
        }
        if (kind === DealTypeKind.Error) {
            // The builtin `Error`, by the same class-name rule every other nominal
            // type uses — an instance built in any module is that class.
            return value.kind === ValueKind.ObjectValue && classOf(value.className) === "Error"
        }
        // `bytes`, and anything else the interpreter has no value for yet.
        return false
    }

    private asError(signal: DealSignal): Value {
        if (signal instanceof DealThrown) {
            return signal.asValue()
        }
        if (signal instanceof DealRuntimeError) {
            return signal.asValue()
        }
        return errorValue("E8014", signal.message)
    }

    /**
     * The name an instance of a class this file defines carries. The module is part
     * of it, because a class's identity is module-qualified (v1.2): two modules that
     * each declare a `Point` declare two classes, and this is the spelling that tells
     * them apart wherever an instance is compared. `lib_b`'s check refuses `lib_a`'s
     * `Point` for exactly this reason, and the corpus's own descriptor names both.
     */
    private instanceNameOf(klass: DealClass): string {
        return `@${this.file.moduleName}/${klass.name}`
    }

    /** The name a module publishes a class's constructor under, beside its JSON. */
    private classConstructorName(klass: DealClass): string {
        return `${klass.name}$new`
    }

    /**
     * `Class$new(properties)`: an instance built **here**, where the class is
     * declared.
     *
     * A consumer that imports the class can name its type but cannot evaluate its
     * defaults — a default may call a function the declaring module never exports
     * (`Provider`'s `internalDefault()` in the corpus is exactly that, and the
     * consumer has no binding for the name at all). So the instance is *asked for*
     * rather than assembled, and whatever the consumer's literal did supply travels
     * with the request.
     */
    private constructorValue(klass: DealClass): Value {
        const name = this.classConstructorName(klass)
        return Value.ofFunction(name, 1, (args: Value[]): Value => {
            return this.construct(klass, args[0])
        })
    }

    /**
     * An instance of a class this module defines, with the consumer's literal
     * overriding the declared defaults.
     *
     * The defaults run against this module's own globals, which is the whole point:
     * they are *this* file's expressions and may reach names only this file binds.
     * The provided values were evaluated in the consumer's module, and are checked
     * against the field types here, where those types are declared.
     */
    private construct(klass: DealClass, provided: Value): Value {
        const instance = Value.ofInstance(this.instanceNameOf(klass))
        for (const field of klass.fields) {
            if (field.initial === undefined && field.optional) {
                continue
            }
            const value = field.initial !== undefined
                ? this.evaluate(field.initial, this.globals, this.globalTypes, field.type)
                : defaultValueOf(field.type)
            instance.set(field.name, this.check(value, field.type, `field '${field.name}'`, field))
        }
        provided.fields.forEach((value: Value, key: string): void => {
            const field = this.fieldNamed(klass, key)
            if (field === undefined) {
                // The sighting belongs to the consumer's literal, whose position this
                // module cannot see. Reported at the declaration rather than invented:
                // 0:0 reads as "unstamped", which is true, where a guessed line would
                // send a reader to the wrong place.
                throw runtimeError("E8007", `extra field '${key}' in class '${klass.name}'`, 0, 0)
            }
            instance.set(key, this.check(value, field.type, `field '${key}'`, field))
        })
        return instance
    }

    /**
     * The constructor a module publishes for a class this file only *names* —
     * `P.Provider`, reached through the alias the import bound. `undefined` when the
     * name is not qualified, the alias holds something that is not a module, or the
     * module publishes no such class; the caller then falls back to a plain table,
     * which is what an untyped literal is.
     */
    private foreignConstructor(type: DealType): Value | undefined {
        if (type.kind !== DealTypeKind.Named) {
            return undefined
        }
        const name = type.name
        const dot = name.indexOf(".")
        if (dot <= 0 || dot === name.length - 1) {
            return undefined
        }
        const hostModule = this.globals.lookup(name.substring(0, dot))
        if (hostModule === undefined || !hostModule.className.startsWith("module ")) {
            return undefined
        }
        // `constructor` is a hard keyword in ArkTS, so the local is not called that.
        const published = hostModule.get(`${name.substring(dot + 1)}$new`)
        return published !== undefined && published.kind === ValueKind.Function
            ? published : undefined
    }

    private classNamed(type: DealType): DealClass | undefined {
        // `Error` is a builtin class, and the parser reads it as a builtin *type*
        // kind rather than a name — so it is looked up by the same route a user
        // class is, which is what gives an Error literal its `code: ""` default.
        if (type.kind === DealTypeKind.Error) {
            return this.classes.get("Error")
        }
        if (type.kind !== DealTypeKind.Named) {
            return undefined
        }
        return this.classes.get(simpleNameOf(type.name))
    }

    private fieldNamed(klass: DealClass, name: string): DealField | undefined {
        for (const field of klass.fields) {
            if (field.name === name) return field
        }
        return undefined
    }
}

/**
 * The builtin `Error`, as the spec describes it: `class Error { code: string = "";
 * message: string = ""; }`. It is a class here rather than a special case, so that
 * `let e: Error = { message: "x" };` fills in the same `code: ""` default a user
 * class would and `e.code` reads an empty string rather than nothing.
 */
function builtinErrorClass(): DealClass {
    const fields: DealField[] = [
        new DealField("code", false, DealType.simple(DealTypeKind.Text, 0, 0), stringLiteral(""), 0, 0),
        new DealField("message", false, DealType.simple(DealTypeKind.Text, 0, 0), stringLiteral(""), 0, 0),
    ]
    return new DealClass("Error", fields, false, 0, 0)
}

function stringLiteral(text: string): DealExpr {
    const node = new DealExpr()
    node.kind = DealExprKind.StringLiteral
    node.stringValue = text
    return node
}

/** Whether a number is whole — JSON has no `int`, so a whole number is one. */
function isWhole(value: double): boolean {
    return !Number.isNaN(value) && Number.isFinite(value) && value === Math.floor(value)
}

/**
 * The class part of a nominal name: `@module/Class` reads as `Class`, and a bare
 * name is its own. The module is what makes the name unique; the class is what a
 * declared type means by it.
 */
export function classOf(className: string): string {
    const slash = className.lastIndexOf("/")
    if (slash >= 0) {
        return className.substring(slash + 1)
    }
    return className
}

/** `M.Imported` names the class `Imported`: one file's classes are one namespace here. */
function simpleNameOf(name: string): string {
    const dot = name.lastIndexOf(".")
    return dot < 0 ? name : name.substring(dot + 1)
}

/**
 * The type a value has on its own, for a `let` the writer left unannotated.
 * Nothing is checked against it; it is only what a later assignment to the same
 * name is checked against, which is the closest a dynamic tier gets to inference.
 */
function typeOfValue(value: Value): DealType {
    const kind = value.kind
    if (kind === ValueKind.Bool) return DealType.simple(DealTypeKind.Bool, 0, 0)
    if (kind === ValueKind.IntValue) return DealType.simple(DealTypeKind.Integer, 0, 0)
    if (kind === ValueKind.DoubleValue) return DealType.simple(DealTypeKind.Real, 0, 0)
    if (kind === ValueKind.StringValue) return DealType.simple(DealTypeKind.Text, 0, 0)
    if (kind === ValueKind.ArrayValue) return DealType.simple(DealTypeKind.Array, 0, 0)
    if (kind === ValueKind.Bytes) return DealType.simple(DealTypeKind.Bytes, 0, 0)
    if (kind === ValueKind.ObjectValue) {
        return value.className.length === 0
            ? DealType.simple(DealTypeKind.Table, 0, 0)
            : DealType.named(classOf(value.className), 0, 0)
    }
    return DealType.simple(DealTypeKind.Null, 0, 0)
}

/** The value a field with no initialiser starts as: the type's own zero. */
function defaultValueOf(type: DealType): Value {
    const kind = type.kind
    if (kind === DealTypeKind.Bool) return Value.ofBool(false)
    if (kind === DealTypeKind.Integer) return Value.ofInt(0)
    if (kind === DealTypeKind.Real) return Value.ofDouble(0.0)
    if (kind === DealTypeKind.Text) return Value.ofString("")
    // A mutable default is constructed per instance, which is what makes two
    // instances of `class Bag { items: string[] = []; }` independent.
    if (kind === DealTypeKind.Array) return Value.ofArray()
    if (kind === DealTypeKind.Table) return Value.ofObject()
    return Value.ofNull()
}

/**
 * Write into the scope that owns the name, if one does — so a closure's captured
 * binding is the one that changes. Returns false when no scope has it yet.
 */
function writeInto(env: Env, name: string, value: Value): boolean {
    return env.assignExisting(name, value)
}

/** The UTF-16 width of the scalar at `index`: 2 for a surrogate pair. */
function scalarWidthAt(text: string, index: int): int {
    if (!isHighSurrogate(text.charCodeAt(index).toInt())) {
        return 1
    }
    if (index + 1 >= text.length) {
        return 1
    }
    return isLowSurrogate(text.charCodeAt(index + 1).toInt()) ? 2 : 1
}

/**
 * Strings compare by Unicode scalar value, not by UTF-16 code unit: an astral
 * character sorts above every BMP character, which is the rule the spec states and
 * the reason the compiled tier refuses string ordering rather than getting it
 * subtly wrong.
 */
function compareScalars(left: string, right: string): int {
    let a: int = 0
    let b: int = 0
    while (a < left.length && b < right.length) {
        const one = scalarAt(left, a)
        const two = scalarAt(right, b)
        if (one !== two) {
            return one < two ? -1 : 1
        }
        a = a + scalarWidthAt(left, a)
        b = b + scalarWidthAt(right, b)
    }
    if (a < left.length) return 1
    if (b < right.length) return -1
    return 0
}

/** The scalar at `index` as a number: the pair combined when it is a surrogate pair. */
function scalarAt(text: string, index: int): long {
    const first = text.charCodeAt(index).toLong()
    if (scalarWidthAt(text, index) === 1) {
        return first
    }
    const second = text.charCodeAt(index + 1).toLong()
    return 0x10000 + ((first - 0xD800) * 0x400) + (second - 0xDC00)
}

/** How a value reads inside a message. */
function describe(value: Value): string {
    const kind = value.kind
    if (kind === ValueKind.Null) return "null"
    if (kind === ValueKind.Bool) return value.boolValue ? "true" : "false"
    if (kind === ValueKind.IntValue) return `int ${value.longValue}`
    if (kind === ValueKind.DoubleValue) return `number ${value.doubleValue}`
    if (kind === ValueKind.StringValue) return `string "${value.stringValue}"`
    if (kind === ValueKind.ArrayValue) return `an array of ${value.elements.length}`
    if (kind === ValueKind.Bytes) {
        const buffer = value.bytes
        return `bytes of ${buffer === undefined ? 0 : buffer.length}`
    }
    if (kind === ValueKind.Async) return "an async operation"
    if (kind === ValueKind.Function) return "a function"
    if (value.className.length > 0) return `an instance of ${classOf(value.className)}`
    return "a table"
}
