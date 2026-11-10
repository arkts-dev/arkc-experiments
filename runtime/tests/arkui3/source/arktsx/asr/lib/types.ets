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

import { DirectBuffer } from "arktsx.io"

/**
 * Per-call speech-to-text knobs. `audio` is the raw sample data; `mimeType`
 * tells the provider how to decode it.
 */
export class AsrRequest {
    audio: DirectBuffer | undefined = undefined
    mimeType: string = ""
    filename: string = "audio.wav"
    language?: string
    prompt?: string
    responseFormat: string = "json"
}

/**
 * Transcribed speech.
 */
export class AsrResult {
    text: string = ""
    language: string = ""
    model: string = ""
    provider: string = ""
}
