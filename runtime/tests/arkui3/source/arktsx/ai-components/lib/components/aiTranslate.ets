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
import { remember, scheduleCallback } from "arkui.incremental.runtime"
import { Row, Alignment, AmbientTheme, Text, VBox, SizePolicy } from "arktsx.ui"
import { Reader } from "arktsx.io"
import { TranslateRequest } from "arktsx.translate"
import { ambientAIController } from "../controller"
import { AIGenerationPhase, AIGenerationState, formatElapsedMs } from "../generation"
import { AiCopyButton } from "./aiCopyButton"
import { AISpinner } from "./aiSpinner"

/**
 * Translates [text] from [from] into [to]. When [from] is "auto" the source
 * language is detected automatically. Streams: renders partial translation as
 * chunks arrive.
 */
@memo
export function AITranslate(text: string, from: string = "auto", to: string = "en"): void {
    const controller = ambientAIController()
    const state = remember(() => new AIGenerationState())

    VBox({
        direction: "vertical",
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        onAppear: () => {
            state.start()
            const request = new TranslateRequest()
            request.text = text
            request.to = to
            request.from = from
            controller.translateStream(request).then(
                (stream: Reader<string>) => { pumpTranslation(stream, state) },
                (error: Error) => scheduleCallback(() => state.failed(error.message))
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
        } else if (state.content.value.length > 0) {
            Text(state.content.value)
        } else {
            AISpinner("Translating...")
        }
    }
}

/** Accumulates streamed translation chunks into [state], then marks it done. */
async function pumpTranslation(stream: Reader<string>, state: AIGenerationState): Promise<void> {
    let accumulated = ""
    try {
        while (true) {
            const chunk = await stream.read()
            if (chunk === undefined) break
            accumulated += chunk
            scheduleCallback(() => state.throttledUpdate(accumulated))
        }
        scheduleCallback(() => state.ready(accumulated))
    } catch (error) {
        scheduleCallback(() => state.failed(error.message))
    }
}
