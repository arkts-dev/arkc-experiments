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
import { DirectBuffer, writeBufferToFile } from "arktsx.io"
import {
    AIConfig,
    MediaClientFactory,
    MediaGenerationClient,
    MediaProviderConfig,
    SpeechRequest,
    llmVendorResolverKey,
    mediaProviderConfigFor,
} from "arktsx.llm"
import { TtsRequest, TtsResult } from "./types"
import { TtsVoice, voicesForVendor } from "./voices"

/**
 * LLM-backed text-to-speech. Wraps @arktsx/llm's speech clients behind a plain
 * Promise API; UI-free so it is usable from CLI and headless programs.
 */
export class TtsService {
    private readonly httpClient: HttpClientInterface
    private readonly config: AIConfig
    private speechClient?: MediaGenerationClient = undefined

    constructor(httpClient: HttpClientInterface, config: AIConfig) {
        this.httpClient = httpClient
        this.config = config
    }

    async synthesize(request: TtsRequest): Promise<TtsResult> {
        const speech = new SpeechRequest()
        speech.prompt = request.text
        speech.voice = request.voice ?? this.config.ttsDefaults.voice
        speech.format = request.format ?? this.config.ttsDefaults.format
        speech.speed = request.speed ?? this.config.ttsDefaults.speed
        speech.language = request.language ?? this.config.ttsDefaults.language

        const media = await this.ensureSpeechClient().generateSpeech(speech)

        const result = new TtsResult()
        result.data = media.data
        result.mimeType = media.mimeType
        result.model = media.model
        result.provider = llmVendorResolverKey(this.config.vendorFor(this.config.textToSpeech))
        return result
    }

    /** Writes the synthesized audio to [path]. The path is caller-supplied and
     *  written verbatim; callers must not pass untrusted paths. */
    async synthesizeToFile(request: TtsRequest, path: string): Promise<void> {
        const result = await this.synthesize(request)
        if (result.data === undefined) {
            throw new Error("TTS returned no audio data")
        }
        const audio: DirectBuffer = result.data!
        try {
            writeBufferToFile(path, audio)
        } finally {
            audio.close()
        }
    }

    listVoices(): TtsVoice[] {
        return voicesForVendor(this.config.vendorFor(this.config.textToSpeech))
    }

    shutdown(): void {
        if (this.speechClient !== undefined) {
            this.speechClient!.shutdown()
        }
    }

    private ensureSpeechClient(): MediaGenerationClient {
        if (this.speechClient === undefined) {
            this.speechClient = MediaClientFactory.createSpeechClient(this.mediaConfig(), this.httpClient)
        }
        return this.speechClient!
    }

    private mediaConfig(): MediaProviderConfig {
        return mediaProviderConfigFor(this.config, this.config.textToSpeech)
    }
}
