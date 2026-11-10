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

import { HttpClientInterface } from 'arktsx.http-client'
import { DirectBuffer, base64DecodeToBuffer } from 'arktsx.io'
import {
    MediaGenerationClient,
    MediaGenerationOptions,
    SpeechRequest,
    MediaResult,
} from './media-client'

function decodeBase64ToDirectBuffer(base64: string): DirectBuffer {
    const data = base64DecodeToBuffer(base64)
    const result = new DirectBuffer(data.length())
    result.copyFrom(data, 0, 0, data.length())
    data.close()
    return result
}

function mimeTypeForFormat(format: string): string {
    if (format === "wav") {
        return "audio/wav"
    } else if (format === "opus") {
        return "audio/opus"
    }
    return "audio/mpeg"
}

/**
 * OpenAI-compatible text-to-speech client (POST /audio/speech, binary body).
 */
export class OpenAISpeechClient extends MediaGenerationClient {
    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
    }

    async generateSpeech(request: SpeechRequest): Promise<MediaResult> {
        const body = new jsonx.JsonElement()
        body.setElement("model", jsonx.JsonElement.createString(this.options.model))
        body.setElement("input", jsonx.JsonElement.createString(request.prompt))
        body.setElement("voice", jsonx.JsonElement.createString(request.voice))
        if (request.speed !== 1.0) {
            body.setElement("speed", jsonx.JsonElement.createDouble(request.speed))
        }
        if (request.format.length > 0) {
            body.setElement("response_format", jsonx.JsonElement.createString(request.format))
        }

        const data = await this.requestBinary(this.options.apiUrl, body)

        const result = new MediaResult()
        result.status = "completed"
        result.model = this.options.model
        result.data = data
        result.mimeType = mimeTypeForFormat(request.format)
        return result
    }
}

/**
 * GLM text-to-speech client via chat/completions (glm-4-voice).
 * Response audio is base64 PCM, 44.1kHz 16-bit mono.
 */
export class GlmVoiceSpeechClient extends MediaGenerationClient {
    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
    }

    async generateSpeech(request: SpeechRequest): Promise<MediaResult> {
        const message = new jsonx.JsonElement()
        message.setElement("role", jsonx.JsonElement.createString("user"))
        message.setElement("content", jsonx.JsonElement.createString(request.prompt))

        const body = new jsonx.JsonElement()
        body.setElement("model", jsonx.JsonElement.createString(this.options.model))
        body.setElement("messages", jsonx.JsonElement.createArray([message]))
        body.setElement("stream", jsonx.JsonElement.createBoolean(false))

        const root = await this.requestJson(this.options.apiUrl, body)

        const result = new MediaResult()
        result.status = "completed"
        result.model = this.options.model
        result.mimeType = "audio/pcm"

        const choicesElem = root.tryGetElement("choices")
        if (choicesElem === undefined || choicesElem.jsonType !== jsonx.JsonType.JsonArray) {
            throw new Error("Error: Unexpected speech response format")
        }
        const choicesArray = choicesElem.asArray()
        if (choicesArray.length === 0) {
            throw new Error("Error: No choices in speech response")
        }
        const firstChoice = choicesArray[0]
        if (firstChoice.jsonType !== jsonx.JsonType.JsonObject) {
            throw new Error("Error: Invalid speech choice format")
        }
        const messageElem = firstChoice.tryGetElement("message")
        if (messageElem === undefined || messageElem.jsonType !== jsonx.JsonType.JsonObject) {
            throw new Error("Error: Missing message in speech choice")
        }
        const audioElem = messageElem.tryGetElement("audio")
        if (audioElem === undefined || audioElem.jsonType !== jsonx.JsonType.JsonObject) {
            throw new Error("Error: Missing audio in speech response")
        }
        const dataElem = audioElem.tryGetElement("data")
        if (dataElem !== undefined && dataElem.jsonType === jsonx.JsonType.JsonString) {
            result.data = decodeBase64ToDirectBuffer(dataElem.asString())
        }
        return result
    }
}
