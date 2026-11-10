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
import { ambientAIController } from "../controller"
import { AIGenerationPhase, AIGenerationState, formatElapsedMs } from "../generation"
import { AiCopyButton } from "./aiCopyButton"

/**
 * Lays out its children in a flow the LLM picks for the prompt: "vertical" or
 * "horizontal". Children come from the trailing lambda; they are re-invoked
 * inside the chosen container when the direction resolves.
 */
@memo
export function AILayout(prompt: string, @memo content: () => void): void {
    const controller = ambientAIController()
    const state = remember(() => new AIGenerationState())

    VBox({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        onAppear: () => {
            state.start()
            controller.generateLayout(prompt).then(
                (result: string) => scheduleCallback(() => state.ready(result)),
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
        } else {
            AILayoutContainer(state.content.value, content)
        }
    }
}

@memo
function AILayoutContainer(direction: string, @memo content: () => void): void {
    VBox({
        direction: direction === "horizontal" ? "horizontal" : "vertical",
        gap: 8,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped
    }) {
        content()
    }
}
