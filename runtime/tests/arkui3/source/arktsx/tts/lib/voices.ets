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

import { LlmVendor } from "arktsx.llm"

export class TtsVoice {
    id: string = ""
    label: string = ""
}

function makeVoice(id: string, label: string): TtsVoice {
    const voice = new TtsVoice()
    voice.id = id
    voice.label = label
    return voice
}

/**
 * Static voice catalog for a vendor. Returns fresh instances per call so
 * callers never share (and cannot mutate) module-level state.
 */
export function voicesForVendor(vendor: LlmVendor): TtsVoice[] {
    if (vendor === LlmVendor.OpenAI || vendor === LlmVendor.OpenRouter) {
        return [
            makeVoice("alloy", "Alloy"),
            makeVoice("echo", "Echo"),
            makeVoice("fable", "Fable"),
            makeVoice("onyx", "Onyx"),
            makeVoice("nova", "Nova"),
            makeVoice("shimmer", "Shimmer"),
        ]
    }
    if (vendor === LlmVendor.Yandex) {
        return [
            makeVoice("alena", "Alena"),
            makeVoice("filipp", "Filipp"),
            makeVoice("ermil", "Ermil"),
            makeVoice("jane", "Jane"),
            makeVoice("madirus", "Madirus"),
            makeVoice("omazh", "Omazh"),
            makeVoice("zahar", "Zahar"),
            makeVoice("oksana", "Oksana"),
            makeVoice("lea", "Lea"),
            makeVoice("john", "John"),
        ]
    }
    // GLM glm-4-voice and the unsupported vendors have no catalogued voices yet.
    return []
}
