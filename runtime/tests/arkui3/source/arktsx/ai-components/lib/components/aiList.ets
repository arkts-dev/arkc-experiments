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
import { Row, Alignment, AmbientTheme, Text, VBox, SizePolicy, TextAlignment } from "arktsx.ui"
import { ambientAIController } from "../controller"
import { AIGenerationPhase, AIGenerationState, formatElapsedMs } from "../generation"
import { AiCopyButton } from "./aiCopyButton"
import { AISpinner } from "./aiSpinner"

@memo
export function AIList(prompt: string, language: string = "English", count: int = 5): void {
    const controller = ambientAIController()
    const state = remember(() => new AIGenerationState())

    VBox({
        direction: "vertical",
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        contentAlignment: Alignment.StartCenter,
        onAppear: () => {
            state.start()
            controller.generateText(`List ${count} items about ${prompt}, one item per line`, language, count * 8, (partial: string) => scheduleCallback(() => state.throttledUpdate(partial))).then(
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
        } else if (state.content.value.length > 0) {
            Text(state.content.value, { textAlign: TextAlignment.Start })
        } else {
            AISpinner("Generating list...")
        }
    }
}
