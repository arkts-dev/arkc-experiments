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

/**
 * Where source comes from.
 *
 * One method, because that is the whole contract: given a request — and, on a
 * retry, the error that rejected the last attempt — produce a module source, or
 * nothing. A runtime LLM, a recording of one, and a table written by hand are
 * all the same shape from here, which is what lets the loop be tested without a
 * network and run with one.
 */
export interface ExtensionModel {
    propose(proposal: Proposal): string | undefined
}

/** One model call: what was asked, how many times, and what was wrong last time. */
export class Proposal {
    readonly request: string
    readonly attempt: int
    readonly previousError: string
    readonly prompt: string

    constructor(request: string, attempt: int, previousError: string, prompt: string) {
        this.request = request
        this.attempt = attempt
        this.previousError = previousError
        this.prompt = prompt
    }
}

/** A hand-written model: one list of attempts per request, for tests and demos. */
export class ScriptedModel implements ExtensionModel {
    private attempts: Map<string, string[]> = new Map<string, string[]>()

    /** The answer the `attempt`-th time this request is made (0-based). */
    replies(request: string, sources: string[]): ScriptedModel {
        this.attempts.set(request, sources)
        return this
    }

    propose(proposal: Proposal): string | undefined {
        const sources = this.attempts.get(proposal.request)
        if (sources === undefined || proposal.attempt >= sources.length) {
            return undefined
        }
        return sources[proposal.attempt]
    }
}
