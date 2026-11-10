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

// What an app has taught itself, kept under a storage directory the app names.
//
// The loop is `CapabilityRegistry`'s; this is the part that makes it an *app's*
// loop rather than a program's: the directory is passed in by the app (the same
// `getStorageDirectory(appName)` its saved screens use), the list it produces is
// what the app's own self-report screen renders, and it is a plain object with
// no ambient context — so an app can hold one without a window.
//
// It lives here, beside the registry, rather than in a front end: it depends on
// nothing but this package, and an app that wants a capability store should not
// have to take on a language implementation to get one.
//
// The store's unit of record is the **source** (`<name>.cap`); the bytecode
// beside it is a cache of that source. So `hydrate` — loading everything back at
// boot — needs no model and no compiler: it is a file read and a linker, which
// is what makes a feature survive a restart, offline.
//
// The registry owns what the app *has*; this class owns what the app *reports*.
// The two are kept apart on purpose — the list a screen reads is cached here
// (a render must not do I/O), while `has`/`invoke` go to the registry, so there
// is still exactly one answer to "is this feature installed?".

import { Param } from "./ast"
import { ExtensionHost } from "./host"
import { ExtensionModel, ScriptedModel } from "./model"
import { AcquisitionResult, CapabilityRegistry } from "./registry"
import { ExtensionStore, identifyExtensionText } from "./module"
import { ValueType } from "./types"

/** One feature the app has, as the app's own screens read it. */
export class CapabilityRecord {
    readonly name: string
    readonly functions: string[]
    /** Why it is not usable, or empty when it is. */
    readonly problem: string
    /**
     * A list key for this feature, unique and stable for as long as the store
     * lists the name. Rows are reconciled by this rather than by position, so a
     * feature that moves keeps its row.
     */
    readonly key: int

    constructor(key: int, name: string, functions: string[], problem: string) {
        this.key = key
        this.name = name
        this.functions = functions
        this.problem = problem
    }

    available(): boolean {
        return this.problem.length === 0
    }
}

/** A declared function's name and parameters — what a call needs to be built. */
class FunctionSignature {
    readonly name: string
    readonly params: Param[]

    constructor(name: string, params: Param[]) {
        this.name = name
        this.params = params
    }
}

/**
 * How many parameters this will sample for a call. A source's declared
 * parameter list is text from a file, not a bound the VM enforces on the
 * caller's behalf, so it is bounded here before it sizes an allocation.
 */
const MAX_SAMPLED_PARAMS = 8

/** How much of a failure travels to a screen. */
const MAX_PROBLEM_LENGTH = 240

/**
 * The app's capability store.
 *
 * `directory` is passed in rather than derived here, so the app decides where
 * its capabilities live and a test can give them a temporary home — the same
 * reason `PlaygroundVersions` takes its directory from the caller.
 */
export class AppCapabilities {
    private readonly directory: string
    private readonly store: ExtensionStore
    private readonly registry: CapabilityRegistry
    /**
     * The list as the screens read it, rebuilt when the store changes. Cached
     * for two reasons: reading it is file I/O and it is read during a render,
     * and returning fresh `CapabilityRecord` objects every time would defeat the
     * row memoization that consumes them.
     */
    private cached: CapabilityRecord[] | undefined = undefined
    /** Why a feature the catalog lists could not be loaded; absent when it could. */
    private readonly problems: Map<string, string> = new Map<string, string>()
    /**
     * Row keys by feature name, assigned once and kept: a key is handed out on
     * first sight and never reused or changed, so a list rebuilt after an
     * install keeps every surviving row's identity.
     */
    private readonly keys: Map<string, int> = new Map<string, int>()

    /**
     * A model is optional because an app that is only *using* what it already
     * has needs none: `ScriptedModel` with nothing to say proposes nothing, so
     * `acquire` fails cleanly while install and hydrate never touch it.
     */
    constructor(directory: string, host: ExtensionHost, model?: ExtensionModel) {
        this.directory = directory
        this.store = new ExtensionStore(directory)
        this.registry = new CapabilityRegistry(host, model ?? new ScriptedModel(), this.store)
        this.hydrate()
    }

    directoryPath(): string {
        return this.directory
    }

    /** Everything the store holds, in catalog order, loadable or not. */
    records(): CapabilityRecord[] {
        const cached = this.cached
        if (cached !== undefined) {
            return cached
        }
        const out: CapabilityRecord[] = []
        for (const name of this.store.list()) {
            const feature = this.registry.feature(name)
            // Declared rather than written inline: an empty array literal in a
            // ternary has no element type to resolve.
            let functions: string[] = []
            if (feature !== undefined) {
                functions = feature.functionNames
            }
            out.push(new CapabilityRecord(this.keyOf(name), name, functions, this.problemOf(name)))
        }
        this.cached = out
        return out
    }

    /**
     * A name's row key, assigned on first sight. Assignment rather than a hash:
     * two different names can never land on one row, which a hash of bounded
     * width can always do — and a collision here is a row showing another
     * feature's contents.
     */
    private keyOf(name: string): int {
        const found = this.keys.get(name)
        if (found !== undefined) {
            return found
        }
        const assigned = this.keys.size + 1
        this.keys.set(name, assigned)
        return assigned
    }

    /** Answered by the registry, which is the one owner of "what this app has". */
    has(name: string): boolean {
        return this.registry.has(name)
    }

    /**
     * What loading the store found, as one line: how many features came back,
     * how many could not, and from where. This is the app's boot report — the
     * sentence that says a capability survived the process that acquired it.
     */
    summary(): string {
        let loaded = 0
        let refused = 0
        for (const record of this.records()) {
            if (record.available()) {
                loaded = loaded + 1
            } else {
                refused = refused + 1
            }
        }
        if (loaded === 0 && refused === 0) {
            return `nothing learned yet (${this.directory})`
        }
        const failed = refused === 0 ? "" : `, ${refused} refused`
        return `${loaded} feature(s) loaded${failed} from ${this.directory}`
    }

    invoke(name: string, functionName: string, args?: FixedArray<Any>): Any {
        const feature = this.registry.feature(name)
        if (feature === undefined) {
            throw new Error(`'${name}' is not one of this app's capabilities`)
        }
        return feature.invoke(functionName, args)
    }

    /**
     * Install a source already in hand: compile it, write it down, load it.
     * No model is involved, which is what lets the whole path be tested and
     * demonstrated without a network.
     */
    install(source: string): CapabilityRecord {
        const already = this.installedFrom(source)
        if (already !== undefined) {
            return already
        }
        const feature = this.registry.install(source)
        this.problems.delete(feature.name)
        this.cached = undefined
        return new CapabilityRecord(this.keyOf(feature.name), feature.name, feature.functionNames, "")
    }

    /**
     * Ask for a feature in words. This is the seam a model sits behind — the
     * loop, the gates and the store are `CapabilityRegistry`'s, unchanged.
     */
    acquire(request: string): AcquisitionResult {
        const result = this.registry.acquire(request)
        const feature = result.feature
        if (feature !== undefined) {
            this.problems.delete(feature.name)
            this.cached = undefined
        }
        return result
    }

    /**
     * Call a feature's first function with values its own signature accepts, and
     * say what came back.
     *
     * This is the app proving to itself, in its own words, that the bytecode it
     * reloaded at boot is not merely present but *callable* — the difference
     * between a stored artifact and a capability. The arguments are samples
     * chosen from the declared parameter types, since the point is the call
     * rather than the answer.
     */
    tryInvoke(name: string): string {
        const signature = this.firstFunctionOf(name)
        if (signature === undefined) {
            return `${name}: no function to call`
        }
        const params = signature.params
        if (params.length > MAX_SAMPLED_PARAMS) {
            return `${signature.name}: ${params.length} parameters is more than this samples`
        }
        const args = new FixedArray<Any>(params.length)
        let shown = ""
        for (let i = 0; i < params.length; i++) {
            const sample = sampleFor(params[i].type)
            args[i] = sample.value
            if (i > 0) {
                shown += ", "
            }
            shown += sample.text
        }
        try {
            const result = this.invoke(name, signature.name, args)
            return `${signature.name}(${shown}) = ${result}`
        } catch (error) {
            return `${signature.name}(${shown}) threw ${briefFailure(error)}`
        }
    }

    /** The first function the feature declares, in the order the source lists them. */
    private firstFunctionOf(name: string): FunctionSignature | undefined {
        const feature = this.registry.feature(name)
        if (feature === undefined) {
            return undefined
        }
        const declared = feature.functionNames
        if (declared.length === 0) {
            return undefined
        }
        // The declared parameters come off the AST the loader already read: the
        // bytecode beside the source is a cache of exactly that text, so there
        // is nothing here to read a second time.
        const params = feature.extension.paramsOf(declared[0])
        if (params === undefined) {
            return undefined
        }
        return new FunctionSignature(declared[0], params)
    }

    /**
     * A source that is already installed and usable, if there is one.
     *
     * Installing is idempotent by design — the record name hashes the source —
     * so re-installing an unchanged capability would only compile and link it
     * again, abandoning the linker it replaced. A capability that is present but
     * unusable is deliberately *not* short-circuited: re-installing it is how it
     * gets repaired.
     */
    private installedFrom(source: string): CapabilityRecord | undefined {
        let name = ""
        try {
            name = identifyExtensionText(source).moduleName
        } catch (error) {
            // Not readable as a module at all: let `install` report it properly.
            return undefined
        }
        const feature = this.registry.feature(name)
        if (feature === undefined || this.problems.has(name)) {
            return undefined
        }
        return new CapabilityRecord(this.keyOf(name), name, feature.functionNames, "")
    }

    private problemOf(name: string): string {
        const found = this.problems.get(name)
        return found === undefined ? "" : found
    }

    /**
     * Load everything the catalog lists. The registry does the loading and stays
     * the owner of what the app has; what is kept here is only the *reason* for
     * each name that would not come back, so the app can report it.
     */
    private hydrate(): void {
        const restored = this.registry.restore()
        for (const name of this.store.list()) {
            const problem = restored.problemOf(name)
            if (problem.length > 0) {
                this.problems.set(name, briefFailure(problem))
            }
        }
        this.cached = undefined
    }
}

/** One sample argument, and how it is spelled in the call the app reports. */
class Sample {
    readonly value: Any
    readonly text: string

    constructor(value: Any, text: string) {
        this.value = value
        this.text = text
    }
}

/**
 * As much of a failure as a screen can use.
 *
 * An assembler refusal carries the whole generated program with it — which is
 * the right thing for the repair loop, where a model reads it and tries again —
 * but a `Text` rendering a few thousand lines of pandasm is not a diagnostic.
 * So the full text stays on the error and this is what every screen-facing
 * message goes through, in one place rather than at each display site.
 */
export function briefFailure(error: Any): string {
    const text = `${error}`
    if (text.length <= MAX_PROBLEM_LENGTH) {
        return text
    }
    return text.substring(0, MAX_PROBLEM_LENGTH) + "..."
}

/**
 * A value the declared parameter type accepts. `bool` is an i32 at the ABI
 * level, as it is for compiled ArkTS, so a boolean parameter is passed 1 rather
 * than a boxed `true` — the same rule `Extension.invokeBool` reads results by.
 */
function sampleFor(type: ValueType): Sample {
    if (type === ValueType.F64) {
        const value: double = 2.5
        return new Sample(value, "2.5")
    }
    if (type === ValueType.I64) {
        const value: long = 3
        return new Sample(value, "3")
    }
    if (type === ValueType.STRING) {
        const value: string = "x"
        return new Sample(value, "\"x\"")
    }
    if (type === ValueType.BOOL) {
        return new Sample(1, "true")
    }
    return new Sample(3, "3")
}
