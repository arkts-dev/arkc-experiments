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
import { Row, Alignment, AmbientTheme, Text, VBox, SizePolicy, Button } from "arktsx.ui"
import { DirectBuffer } from "arktsx.io"
import { MediaResult } from "arktsx.llm"
import { AudioClient } from "arktsx.audio-client"
import { ambientAIController } from "../controller"
import { AIGenerationPhase, AIGenerationState, formatElapsedMs } from "../generation"
import { AiCopyButton } from "./aiCopyButton"
import { AISpinner } from "./aiSpinner"

/** Holds a generated audio clip and its playback parameters. */
class SpeechAudio {
    buffer: DirectBuffer | undefined = undefined
    mimeType: string = ""
    bytes: int = 0
    sampleRate: int = 44100
    channels: int = 1

    dispose(): void {
        this.buffer?.close()
        this.buffer = undefined
    }
}

function sampleRateForMime(mimeType: string): int {
    // Yandex SpeechKit LPCM is requested at 48 kHz; GLM voice returns 44.1 kHz PCM.
    if (mimeType.indexOf("lpcm") >= 0) {
        return 48000
    }
    return 44100
}

function audioDurationSeconds(audio: SpeechAudio): double {
    const bytesPerSecond = audio.sampleRate * audio.channels * 2
    if (bytesPerSecond <= 0) {
        return 0.0
    }
    return audio.bytes.toDouble() / bytesPerSecond.toDouble()
}

@memo
export function AISpeech(prompt: string, length: int = 30, language: string = "en-US"): void {
    const controller = ambientAIController()
    const state = remember(() => new AIGenerationState())
    const audioState = rememberMutableState<SpeechAudio | undefined>(undefined)
    const playing = rememberMutableState(false)
    const player = rememberDisposable(
        (): AudioClient => new AudioClient(),
        (c?: AudioClient): void => { c?.close() })
    rememberDisposable(
        (): MutableState<SpeechAudio | undefined> => audioState,
        (s?: MutableState<SpeechAudio | undefined>): void => { s?.value?.dispose() })

    VBox({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        onAppear: () => {
            state.start()
            controller.generateSpeech(prompt, length, language).then(
                (result: MediaResult) => scheduleCallback(() => {
                    if (result.data !== undefined) {
                        const audio = new SpeechAudio()
                        audio.buffer = result.data!
                        audio.bytes = result.data!.length()
                        audio.mimeType = result.mimeType
                        audio.sampleRate = sampleRateForMime(result.mimeType)
                        audioState.value = audio
                        state.ready(result.mimeType)
                    } else if (result.url.length > 0) {
                        state.ready(result.url)
                    } else {
                        state.failed("Speech generation unavailable for this provider")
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
        } else if (audioState.value !== undefined) {
            SpeechPlayer(audioState.value!, playing, player)
        } else {
            AISpinner("Generating speech...")
        }
    }
}

@memo
function SpeechPlayer(audio: SpeechAudio, playing: MutableState<boolean>, player: AudioClient): void {
    Row({ contentGap: 12, heightPolicy: SizePolicy.Wrapped, contentAlignment: Alignment.StartCenter }) {
        Button({
            text: playing.value ? "Stop" : "Play",
            onClick: () => {
                if (playing.value) {
                    player.stop()
                    playing.value = false
                } else {
                    const buffer = audio.buffer
                    if (buffer === undefined) {
                        return
                    }
                    player.onCompletion = () => { scheduleCallback(() => { playing.value = false }) }
                    player.playPcm(buffer, audio.bytes, audio.sampleRate, audio.channels)
                    playing.value = true
                }
            },
        })
        VBox({ direction: "vertical", gap: 2, widthPolicy: SizePolicy.Wrapped, heightPolicy: SizePolicy.Wrapped }) {
            Text("Speech synthesis", { fontSize: 13, textColor: AmbientTheme().colors.foreground.level1 })
            Text(`${audioDurationSeconds(audio).toFixed(1)}s · ${audio.mimeType}`, { fontSize: 12, textColor: AmbientTheme().colors.foreground.level3 })
        }
    }
}
