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
import { ExtensionHost } from "./host"
import { ExtensionModel, Proposal } from "./model"
import { extensionPrompt } from "./prompt"
import { Extension, ExtensionStore, ExtensionGenerator } from "./module"

/** A feature the program now has: a compiled module, and where it came from. */
export class AcquiredFeature {
    readonly name: string
    readonly functionNames: string[]
    readonly source: string
    readonly attempts: int
    /** The rejections that were fixed along the way, oldest first. */
    readonly repairs: string[]
    readonly extension: Extension

    constructor(name: string, functionNames: string[], source: string, attempts: int, repairs: string[], extension: Extension) {
        this.name = name
        this.functionNames = functionNames
        this.source = source
        this.attempts = attempts
        this.repairs = repairs
        this.extension = extension
    }

    has(fn: string): boolean {
        return this.extension.has(fn)
    }

    invoke(fn: string, args?: FixedArray<Any>): Any {
        return this.extension.invoke(fn, args)
    }
}

/** Why a request produced no feature. */
export class AcquisitionFailure {
    readonly request: string
    readonly attempts: int
    readonly lastError: string

    constructor(request: string, attempts: int, lastError: string) {
        this.request = request
        this.attempts = attempts
        this.lastError = lastError
    }
}

export class AcquisitionResult {
    readonly feature: AcquiredFeature | undefined
    readonly failure: AcquisitionFailure | undefined

    private constructor(feature: AcquiredFeature | undefined, failure: AcquisitionFailure | undefined) {
        this.feature = feature
        this.failure = failure
    }

    static installed(feature: AcquiredFeature): AcquisitionResult {
        return new AcquisitionResult(feature, undefined)
    }

    static rejected(failure: AcquisitionFailure): AcquisitionResult {
        return new AcquisitionResult(undefined, failure)
    }

    ok(): boolean {
        return this.feature !== undefined
    }
}

/**
 * The program's own feature set.
 *
 * This is the loop the design describes: ask a model for a module, put it
 * through the gates, hand back the rejection if it fails, and — only when it
 * passes — install it and write it to the store. Two properties matter most:
 *
 *  - **A rejection is a repair signal, not a failure.** The gate's message goes
 *    back to the model verbatim, which is why the gates name their phase and
 *    position.
 *  - **Installing the same feature name again is an upgrade, not a clash.** Each
 *    generation is a distinct class (the record name hashes the source), so the
 *    new one is loaded and the old one simply stops being referenced.
 */
export class CapabilityRegistry {
    readonly host: ExtensionHost
    readonly model: ExtensionModel
    private readonly store: ExtensionStore | undefined
    private readonly generator: ExtensionGenerator
    private readonly maxAttempts: int
    private features: Map<string, AcquiredFeature> = new Map<string, AcquiredFeature>()

    constructor(host: ExtensionHost, model: ExtensionModel, store?: ExtensionStore, maxAttempts: int = 3) {
        this.host = host
        this.model = model
        this.store = store
        this.generator = new ExtensionGenerator(host)
        this.maxAttempts = maxAttempts
    }

    has(name: string): boolean {
        return this.features.has(name)
    }

    feature(name: string): AcquiredFeature | undefined {
        return this.features.get(name)
    }

    names(): string[] {
        const names: string[] = []
        this.features.forEach((feature: AcquiredFeature, name: string): void => {
            names.push(name)
        })
        return names
    }

    /** Ask for a feature in words. */
    acquire(request: string): AcquisitionResult {
        let previousError = ""
        const repairs: string[] = []
        for (let attempt = 0; attempt < this.maxAttempts; attempt++) {
            const prompt = extensionPrompt(this.host, request, previousError)
            const source = this.model.propose(new Proposal(request, attempt, previousError, prompt))
            if (source === undefined) {
                const why = previousError.length > 0 ? previousError : "the model proposed nothing"
                return AcquisitionResult.rejected(new AcquisitionFailure(request, attempt, why))
            }
            try {
                return AcquisitionResult.installed(this.install(source, attempt + 1, repairs))
            } catch (error) {
                previousError = messageOf(error)
                repairs.push(previousError)
            }
        }
        return AcquisitionResult.rejected(new AcquisitionFailure(request, this.maxAttempts, previousError))
    }

    /** Install a module whose source is already in hand: no model involved. */
    install(source: string, attempts: int = 1, repairs: string[] = []): AcquiredFeature {
        const artifact = this.generator.compile(source)
        // Written down before it is loaded: a feature that would not survive a
        // restart is not a feature the program has.
        const store = this.store
        if (store !== undefined) {
            store.save(artifact)
        }
        const extension = this.generator.load(artifact)
        const feature = new AcquiredFeature(artifact.moduleName, artifact.functionNames, source, attempts, repairs, extension)
        artifact.close()
        this.features.set(feature.name, feature)
        return feature
    }

    /** Everything the store remembers, loaded back. No model, no compiler. */
    loadInstalled(): string[] {
        return this.restore().loaded
    }

    /**
     * The same, but with the names that would **not** load kept rather than
     * thrown: an app that says what it is has to include what it could not
     * bring back, and a feature whose bytecode no longer loads is still a
     * feature the app was given.
     *
     * The registry stays the single owner of "what this program has" — a caller
     * that wants the list *and* the reasons reads them from here rather than
     * keeping a second copy of the same state.
     */
    restore(): CapabilityRestore {
        const found: ExtensionStore | undefined = this.store
        if (found === undefined) {
            return new CapabilityRestore([], new Map<string, string>())
        }
        // Held in a fresh, non-nullable local: ArkTS does not carry a narrowing
        // of an optional property into the loop body.
        const store: ExtensionStore = found
        const loaded: string[] = []
        const failures: Map<string, string> = new Map<string, string>()
        for (const name of store.list()) {
            try {
                const extension: Extension = store.load(name)
                const feature = new AcquiredFeature(name, extension.functionNames, "", 0, [], extension)
                this.features.set(name, feature)
                loaded.push(name)
            } catch (error) {
                failures.set(name, messageOf(error))
            }
        }
        return new CapabilityRestore(loaded, failures)
    }
}

/** What a `restore` found: what came back, and why the rest did not. */
export class CapabilityRestore {
    readonly loaded: string[]
    private readonly failures: Map<string, string>

    constructor(loaded: string[], failures: Map<string, string>) {
        this.loaded = loaded
        this.failures = failures
    }

    problemOf(name: string): string {
        const found = this.failures.get(name)
        return found === undefined ? "" : found
    }

    refusedCount(): int {
        return this.failures.size
    }
}

function messageOf(error: Any): string {
    if (error instanceof ExtensionError) {
        return error.message
    }
    return `${error}`
}
