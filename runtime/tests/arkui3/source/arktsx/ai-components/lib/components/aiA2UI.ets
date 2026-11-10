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

import { memo } from "arkui.incremental.runtime.annotations"
import { remember, rememberDisposable, scheduleCallback, RepeatByArray, toCallsiteID } from "arkui.incremental.runtime"
import { Row, Alignment, AmbientTheme, Text, VBox, Column, SizePolicy, withTheme, Container, roundedCorners } from "arktsx.ui"
import { JsonAccumulatingReader, Writer, BufferedChunkReader } from "arktsx.io"
import {
    SurfaceReaderScope,
    Surface,
    currentSurfaceManager,
    A2UIThemeLight,
    systemPrompt,
} from "arktsx.a2ui"
import { ambientAIController } from "../controller"
import { AIGenerationPhase, AIGenerationState, formatElapsedMs } from "../generation"
import { AiCopyButton } from "./aiCopyButton"
import { AISpinner } from "./aiSpinner"

/**
 * General-purpose A2UI surface generator: the LLM emits an A2UI JSONL stream
 * (see the a2ui system prompt), which is rendered through the a2ui
 * SurfaceReaderScope pipeline. Streams: surfaces appear incrementally as JSONL
 * lines arrive, instead of waiting for the whole response.
 */
@memo
export function A2UI(prompt: string): void {
    const controller = ambientAIController()
    const state = remember(() => new AIGenerationState())
    const source = rememberDisposable<BufferedChunkReader>(
        (): BufferedChunkReader => new BufferedChunkReader(),
        (s: BufferedChunkReader | undefined): void => { s?.close() })
    const reader = rememberDisposable<JsonAccumulatingReader>(
        (): JsonAccumulatingReader => new JsonAccumulatingReader(source),
        (r: JsonAccumulatingReader | undefined): void => { r?.close() })

    withTheme(A2UIThemeLight) {
        VBox({
            direction: "vertical",
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            onAppear: () => {
                state.start()
                let accumulated = ""
                controller.streamChunks(a2uiPrompt(prompt), (chunk: string) => {
                    source.addChunk(chunk)
                    accumulated += chunk
                    scheduleCallback(() => state.throttledUpdate(accumulated))
                }).then(
                    () => { source.addChunk(undefined); scheduleCallback(() => state.markDone()) },
                    (error: Error) => { source.addChunk(undefined); scheduleCallback(() => state.failed(error.message)) }
                )
            }
        }) {
            Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentAlignment: Alignment.EndCenter, contentGap: 10 }) {
                if (state.elapsedMs.value > 0) {
                    Text(formatElapsedMs(state.elapsedMs.value), { fontSize: 12, textColor: AmbientTheme().colors.foreground.level3 })
                }
                if (state.phase.value === AIGenerationPhase.Ready && state.content.value.length > 0) {
                    AiCopyButton(state.content.value)
                }
            }
            if (state.phase.value === AIGenerationPhase.Error) {
                Text(`Error: ${state.errorMessage.value}`)
            } else {
                if (state.content.value.length === 0) {
                    AISpinner("Generating UI...")
                }
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    corners: roundedCorners(12),
                }) {
                    A2UISurface(reader)
                }
            }
        }
    }
}

function a2uiPrompt(prompt: string): string {
    // systemPrompt teaches the model the exact A2UI JSONL schema (createSurface /
    // updateComponents envelopes). Without it the model hallucinates a generic
    // {"type":"createSurface",...} shape that the parser rejects, so no surface
    // renders. Ask for *several* updateComponents commands so the surface grows
    // line by line instead of arriving as one fully-formed update.
    return `${systemPrompt}\n\n` +
        `Generate one compact A2UI surface (JSONL, one JSON object per line) for: ${prompt}.\n` +
        `Keep it small enough to fit on one screen without scrolling: a header and two or ` +
        `three short rows only. No footers, no long lists, no nested sections. ` +
        `Do not emit Image components.`
}

@memo
function A2UISurface(reader: JsonAccumulatingReader): void {
    const writer = rememberDisposable<Writer<jsonx.JsonElement>>(
        (): Writer<jsonx.JsonElement> => {
            return {
                write: (item: jsonx.JsonElement): Promise<int> => Promise.resolve(0),
                close: (): void => {}
            }
        },
        (w: Writer<jsonx.JsonElement> | undefined): void => { w?.close() })

    SurfaceReaderScope(reader, writer, false) {
        const manager = currentSurfaceManager()
        Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            RepeatByArray(manager.surfaceIds.value,
                (id: string, index: int) => toCallsiteID(id),
                (id: string, index: int) => { Surface(id) })
        }
    }
}
