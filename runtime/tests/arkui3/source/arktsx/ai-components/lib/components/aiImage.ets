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
import { remember, rememberMutableState, rememberDisposable, scheduleCallback, MutableState } from "arkui.incremental.runtime"
import { Row, Alignment, AmbientTheme, Text, Image, VBox, SizePolicy, Size, makeSkoalaImagePainter, ImagePainter, ImageCore } from "arktsx.ui"
import { Data, Image as SkoalaImage } from "arktsx.graphics"
import { MediaResult } from "arktsx.llm"
import { DirectBuffer } from "arktsx.io"
import { ambientAIController } from "../controller"
import { AIGenerationPhase, AIGenerationState, formatElapsedMs } from "../generation"
import { AiCopyButton } from "./aiCopyButton"
import { AISpinner } from "./aiSpinner"

/** Decoded in-memory image: the raw buffer stays alive because the painter's Skia Data wraps it without copying. */
class MemoryImage {
    buffer: DirectBuffer | undefined = undefined
    data: Data | undefined = undefined
    painter: ImagePainter | undefined = undefined

    dispose(): void {
        this.painter?.close()
        this.data?.close()
        this.buffer?.close()
        this.painter = undefined
        this.data = undefined
        this.buffer = undefined
    }
}

@memo
export function AIImage(prompt: string, size: Size, generationSize: string = "1024x1024"): void {
    const controller = ambientAIController()
    const state = remember(() => new AIGenerationState())
    const imageState = rememberMutableState<MemoryImage | undefined>(undefined)
    const urlState = rememberMutableState<string | undefined>(undefined)
    rememberDisposable(
        (): MutableState<MemoryImage | undefined> => imageState,
        (s?: MutableState<MemoryImage | undefined>): void => { s?.value?.dispose() })

    VBox({
        widthPolicy: SizePolicy.Fixed,
        heightPolicy: SizePolicy.Fixed,
        width: size.width,
        height: size.height,
        onAppear: () => {
            state.start()
            controller.generateImage(prompt, generationSize).then(
                (result: MediaResult) => scheduleCallback(() => {
                    if (result.data !== undefined) {
                        // Providers like YandexART return decoded bytes, not a URL —
                        // wrap them straight into a Skia Data and paint without touching disk.
                        const buffer = result.data!
                        const data = Data.makeWithoutCopy(buffer.address(), buffer.length())
                        const holder = new MemoryImage()
                        holder.buffer = buffer
                        holder.data = data
                        // The Skia Data wrapper is finalizable but not owned by
                        // the painter — hold and close it with the image so a
                        // regenerated one does not leak a native handle until GC.
                        holder.painter = makeSkoalaImagePainter(SkoalaImage.makeFromEncodedData(data))
                        imageState.value?.dispose()
                        imageState.value = holder
                        state.ready(result.mimeType)
                    } else if (result.url.length > 0) {
                        urlState.value = result.url
                        state.ready(result.url)
                    } else {
                        state.failed("Image generation unavailable for this provider")
                    }
                }),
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
        } else if (imageState.value !== undefined) {
            ImageCore(imageState.value!.painter)
        } else if (urlState.value !== undefined) {
            Image(urlState.value!)
        } else {
            AISpinner("Generating image...")
        }
    }
}
