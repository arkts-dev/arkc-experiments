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

import { mutableState, MutableState } from "arkui.incremental.runtime"

/**
 * Lifecycle of an asynchronous AI generation, driven by MutableState so the
 * component re-renders when the phase flips to Ready/Error.
 */
export enum AIGenerationPhase {
    Loading = 0,
    Ready = 1,
    Error = 2,
}

/**
 * Reactive generation state shared by all AI components. Instantiate inside a
 * `@memo` body via `remember(() => new AIGenerationState())`.
 */
export class AIGenerationState {
    readonly phase: MutableState<AIGenerationPhase> = mutableState<AIGenerationPhase>(AIGenerationPhase.Loading)
    readonly content: MutableState<string> = mutableState<string>("")
    readonly errorMessage: MutableState<string> = mutableState<string>("")
    readonly elapsedMs: MutableState<long> = mutableState<long>(0)
    private startMs: long = 0
    private lastUpdateMs: long = 0

    /** Record the generation start time. Call once before kicking off the request. */
    start(): void {
        this.startMs = Date.now().toLong()
    }

    ready(content: string): void {
        this.content.value = content
        this.phase.value = AIGenerationPhase.Ready
        this.elapsedMs.value = Date.now().toLong() - this.startMs
    }

    /** Streaming progress: replaces content without flipping phase away from Loading. */
    update(content: string): void {
        this.content.value = content
    }

    /** Streaming progress coalesced to at most once per [minIntervalMs]; the
        final chunk is still delivered verbatim by [ready]. */
    throttledUpdate(content: string, minIntervalMs: long = 100): void {
        const now = Date.now().toLong()
        if (now - this.lastUpdateMs >= minIntervalMs) {
            this.lastUpdateMs = now
            this.content.value = content
        }
    }

    /** Mark a streamed generation as complete (keeps accumulated content). */
    markDone(): void {
        this.phase.value = AIGenerationPhase.Ready
        this.elapsedMs.value = Date.now().toLong() - this.startMs
    }

    failed(message: string): void {
        this.errorMessage.value = message
        this.phase.value = AIGenerationPhase.Error
        this.elapsedMs.value = Date.now().toLong() - this.startMs
    }
}

export function formatElapsedMs(ms: long): string {
    if (ms < 1000) {
        return `${ms}ms`
    }
    const tenths = ((ms + 50) / 100).toInt()
    const whole = tenths / 10
    const fraction = tenths % 10
    return `${whole}.${fraction}s`
}
