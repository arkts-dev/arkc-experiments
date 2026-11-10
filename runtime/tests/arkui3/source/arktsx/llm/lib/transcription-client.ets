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
import {
    MediaGenerationClient,
    MediaGenerationOptions,
    TranscriptionRequest,
    TranscriptionResult,
} from './media-client'
import { buildMultipartFormData, MultipartField, MultipartFile } from './multipart'

/**
 * OpenAI-compatible speech-to-text client (POST /audio/transcriptions,
 * multipart/form-data with a binary audio file, JSON response).
 */
export class OpenAITranscriptionClient extends MediaGenerationClient {
    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
    }

    async transcribe(request: TranscriptionRequest): Promise<TranscriptionResult> {
        const audio = request.audio
        if (audio === undefined) {
            throw new Error("transcription request has no audio")
        }

        const fields: MultipartField[] = []
        const pushField = (name: string, value: string | undefined): void => {
            if (value === undefined) {
                return
            }
            if (value.length === 0) {
                return
            }
            const field = new MultipartField()
            field.name = name
            field.value = value
            fields.push(field)
        }

        pushField("model", this.options.model)
        pushField("language", request.language)
        pushField("prompt", request.prompt)
        pushField("response_format", request.responseFormat)

        const file = new MultipartFile()
        file.name = "file"
        file.filename = request.filename
        file.contentType = request.mimeType
        file.data = audio

        const root = await this.requestMultipartJson(this.options.apiUrl, buildMultipartFormData(fields, file))

        const result = new TranscriptionResult()
        result.model = this.options.model
        const textElem = root.tryGetElement("text")
        if (textElem !== undefined) {
            if (textElem.jsonType === jsonx.JsonType.JsonString) {
                result.text = textElem.asString()
            }
        }
        const languageElem = root.tryGetElement("language")
        if (languageElem !== undefined) {
            if (languageElem.jsonType === jsonx.JsonType.JsonString) {
                result.language = languageElem.asString()
            }
        }
        return result
    }
}
