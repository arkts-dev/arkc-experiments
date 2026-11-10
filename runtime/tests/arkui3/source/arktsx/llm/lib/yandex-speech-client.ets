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

import { HttpClientInterface, RequestOptions, createUploadSource } from 'arktsx.http-client'
import { DirectBuffer } from 'arktsx.io'
import {
    MediaGenerationClient,
    MediaGenerationOptions,
    SpeechRequest,
    MediaResult,
    TranscriptionRequest,
    TranscriptionResult,
} from './media-client'

function deriveYandexFormat(mimeType: string): string {
    if (mimeType.includes("lpcm") || mimeType.includes("pcm") || mimeType.includes("wav")) {
        return "lpcm"
    }
    return "oggopus"
}

/**
 * Yandex SpeechKit text-to-speech client. Form-urlencoded POST to
 * /speech/v1/tts:synthesize, binary audio in the response.
 */
export class YandexTtsClient extends MediaGenerationClient {
    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
        this.options.authScheme = "Api-Key"
    }

    async generateSpeech(request: SpeechRequest): Promise<MediaResult> {
        this.checkShutdown()
        const format = request.format.length > 0 ? request.format : "lpcm"
        let body = `text=${encodeURIComponent(request.prompt)}&voice=${encodeURIComponent(request.voice)}&format=${format}&lang=${encodeURIComponent(request.language)}&speed=${request.speed}`
        if (format === "lpcm") {
            body = `${body}&sampleRateHertz=48000`
        }
        const options: RequestOptions = {
            body,
            headers: [
                "Content-Type: application/x-www-form-urlencoded",
                `Authorization: ${this.options.authScheme} ${this.options.apiKey}`
            ],
            timeout: this.options.timeout,
            connectTimeout: this.options.connectTimeout
        }
        const response = await this.httpClient.binaryRequest(this.options.apiUrl, "POST", options)
        const data = await this.readBinaryResponse(response)

        const result = new MediaResult()
        result.status = "completed"
        result.model = this.options.model
        result.data = data
        result.mimeType = format === "lpcm" ? "audio/lpcm" : "audio/ogg"
        return result
    }
}

/**
 * Yandex SpeechKit speech-to-text client. Raw binary audio POST to
 * /speech/v1/stt:recognize with lang/format/sampleRateHertz query params,
 * JSON {result} in the response.
 */
export class YandexAsrClient extends MediaGenerationClient {
    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
        this.options.authScheme = "Api-Key"
    }

    async transcribe(request: TranscriptionRequest): Promise<TranscriptionResult> {
        const audio = request.audio
        if (audio === undefined) {
            throw new Error("transcription request has no audio")
        }
        const lang = request.language ?? "ru-RU"
        const format = deriveYandexFormat(request.mimeType)
        let url = `${this.options.apiUrl}?lang=${encodeURIComponent(lang)}&format=${format}`
        if (format === "lpcm") {
            url = `${url}&sampleRateHertz=48000`
        }

        // Copy the caller's audio: the upload source owns (and closes) its buffer.
        const copy = new DirectBuffer(audio.length())
        copy.copyFrom(audio, 0, 0, audio.length())
        const options: RequestOptions = {
            body: createUploadSource(copy),
            headers: [
                `Authorization: ${this.options.authScheme} ${this.options.apiKey}`
            ],
            timeout: this.options.timeout,
            connectTimeout: this.options.connectTimeout
        }
        const response = await this.httpClient.request(url, "POST", options)
        const root = await this.readJsonResponse(response)

        const result = new TranscriptionResult()
        result.model = this.options.model
        const textElem = root.tryGetElement("result")
        if (textElem !== undefined) {
            if (textElem.jsonType === jsonx.JsonType.JsonString) {
                result.text = textElem.asString()
            }
        }
        return result
    }
}
