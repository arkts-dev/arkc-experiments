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

import { HttpClientInterface } from "arktsx.http-client"
import {
    AIConfig,
    MediaClientFactory,
    MediaGenerationClient,
    MediaProviderConfig,
    TranscriptionRequest,
    llmVendorResolverKey,
    mediaProviderConfigFor,
} from "arktsx.llm"
import { AsrRequest, AsrResult } from "./types"

/**
 * LLM-backed speech-to-text. Wraps @arktsx/llm's transcription client behind a
 * plain Promise API; UI-free so it is usable from CLI and headless programs.
 */
export class AsrService {
    private readonly httpClient: HttpClientInterface
    private readonly config: AIConfig
    private transcriptionClient?: MediaGenerationClient = undefined

    constructor(httpClient: HttpClientInterface, config: AIConfig) {
        this.httpClient = httpClient
        this.config = config
    }

    async transcribe(request: AsrRequest): Promise<AsrResult> {
        const audio = request.audio
        if (audio === undefined) {
            throw new Error("ASR request has no audio")
        }
        const transcription = new TranscriptionRequest()
        transcription.audio = audio
        transcription.mimeType = request.mimeType
        transcription.filename = request.filename
        transcription.language = request.language
        transcription.prompt = request.prompt
        transcription.responseFormat = request.responseFormat

        const media = await this.ensureClient().transcribe(transcription)

        const result = new AsrResult()
        result.text = media.text
        result.language = media.language
        result.model = media.model
        result.provider = llmVendorResolverKey(this.config.vendorFor(this.config.speechToText))
        return result
    }

    shutdown(): void {
        if (this.transcriptionClient !== undefined) {
            this.transcriptionClient!.shutdown()
        }
    }

    private ensureClient(): MediaGenerationClient {
        if (this.transcriptionClient === undefined) {
            this.transcriptionClient = MediaClientFactory.createTranscriptionClient(this.mediaConfig(), this.httpClient)
        }
        return this.transcriptionClient!
    }

    private mediaConfig(): MediaProviderConfig {
        return mediaProviderConfigFor(this.config, this.config.speechToText)
    }
}
