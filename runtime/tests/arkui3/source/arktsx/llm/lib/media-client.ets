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

import { HttpClientInterface, HttpResponse, BinaryHttpResponse, RequestOptions } from 'arktsx.http-client'
import { DataBuffer, DirectBuffer } from 'arktsx.io'
import { BaseClient, LLMOptions } from './llm-client'
import { MultipartFormData } from './multipart'

// Upper bound on a JSON response body (e.g. base64 audio inside a JSON payload).
const MAX_JSON_RESPONSE_BYTES = 64 * 1024 * 1024

export enum MediaCapability {
    IMAGE = 0,
    SPEECH = 1,
    VIDEO = 2,
    SPEECH_TO_TEXT = 3,
}

/**
 * Options for media-generation clients. Per-request knobs live on the request
 * objects; this class only carries the shared connection/authentication state.
 */
export class MediaGenerationOptions extends LLMOptions {
}

export class MediaRequest {
    prompt: string = ""
}

export class ImageGenerationRequest extends MediaRequest {
    size: string = ""
    quality: string = ""
    n: int = 1
    responseFormat: string = ""
}

export class SpeechRequest extends MediaRequest {
    voice: string = ""
    language: string = ""
    length: double = 0
    speed: double = 1.0
    format: string = ""
}

export class VideoGenerationRequest extends MediaRequest {
    size: string = ""
    lengthSeconds: int = 0
}

export class TranscriptionRequest {
    audio: DataBuffer | undefined = undefined
    mimeType: string = ""
    filename: string = "audio.wav"
    language?: string
    prompt?: string
    responseFormat: string = "json"
}

export class TranscriptionResult {
    text: string = ""
    language: string = ""
    model: string = ""
}

export class MediaResult {
    url: string = ""
    data: DirectBuffer | undefined = undefined
    mimeType: string = ""
    jobId: string = ""
    status: string = ""
    model: string = ""
    width: int = 0
    height: int = 0
    durationSeconds: double = 0
}

export class UnsupportedMediaCapabilityError extends Error {
    readonly capability: MediaCapability
    readonly provider: string

    constructor(provider: string, capability: MediaCapability) {
        let capabilityName = "media generation"
        if (capability === MediaCapability.IMAGE) {
            capabilityName = "image generation"
        } else if (capability === MediaCapability.SPEECH) {
            capabilityName = "text-to-speech"
        } else if (capability === MediaCapability.SPEECH_TO_TEXT) {
            capabilityName = "speech-to-text"
        } else {
            capabilityName = "video generation"
        }
        super(`Provider "${provider}" does not support ${capabilityName}`)
        this.provider = provider
        this.capability = capability
    }
}

export abstract class MediaGenerationClient extends BaseClient {
    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
    }

    generateImage(request: ImageGenerationRequest): Promise<MediaResult> {
        throw new UnsupportedMediaCapabilityError(this.options.provider, MediaCapability.IMAGE)
    }

    generateSpeech(request: SpeechRequest): Promise<MediaResult> {
        throw new UnsupportedMediaCapabilityError(this.options.provider, MediaCapability.SPEECH)
    }

    generateVideo(request: VideoGenerationRequest): Promise<MediaResult> {
        throw new UnsupportedMediaCapabilityError(this.options.provider, MediaCapability.VIDEO)
    }

    transcribe(request: TranscriptionRequest): Promise<TranscriptionResult> {
        throw new UnsupportedMediaCapabilityError(this.options.provider, MediaCapability.SPEECH_TO_TEXT)
    }

    pollVideo(jobId: string): Promise<MediaResult> {
        throw new UnsupportedMediaCapabilityError(this.options.provider, MediaCapability.VIDEO)
    }

    protected async requestJson(endpoint: string, body: jsonx.JsonElement): Promise<jsonx.JsonElement> {
        this.checkShutdown()
        const json = JSON.stringifyJsonElement(body)
        const options = this.createRequestOptions(json, false)
        const response = await this.httpClient.request(endpoint, "POST", options)
        return this.readJsonResponse(response)
    }

    protected async requestMultipartJson(endpoint: string, form: MultipartFormData): Promise<jsonx.JsonElement> {
        this.checkShutdown()
        const options: RequestOptions = {
            body: form.source,
            headers: [
                form.contentType,
                `Authorization: ${this.options.authScheme} ${this.options.apiKey}`
            ],
            timeout: this.options.timeout,
            connectTimeout: this.options.connectTimeout
        }
        const response = await this.httpClient.request(endpoint, "POST", options)
        return this.readJsonResponse(response)
    }

    protected async readJsonResponse(response: HttpResponse): Promise<jsonx.JsonElement> {
        const reader = response.reader
        const chunks: string[] = []
        let totalBytes = 0
        while (true) {
            if (this.cancellationRequested) {
                throw new Error("Request cancelled")
            }
            const chunk = await reader.read()
            if (chunk === undefined) break
            chunks.push(chunk)
            totalBytes += chunk.length
            if (totalBytes > MAX_JSON_RESPONSE_BYTES) {
                throw new Error("Error: response too large")
            }
        }
        await reader.close()
        const statusCode = await response.getStatusCode()
        if (statusCode < 200 || statusCode >= 300) {
            const body = chunks.join("")
            throw new Error(`Error: HTTP ${statusCode}: ${body.substring(0, 300)}`)
        }
        return JSON.parseJsonElement(chunks.join(""))
    }

    protected async requestBinary(endpoint: string, body: jsonx.JsonElement): Promise<DirectBuffer> {
        this.checkShutdown()
        const json = JSON.stringifyJsonElement(body)
        const options = this.createRequestOptions(json, false)
        const response = await this.httpClient.binaryRequest(endpoint, "POST", options)
        return this.readBinaryResponse(response)
    }

    protected async readBinaryResponse(response: BinaryHttpResponse): Promise<DirectBuffer> {
        const reader = response.reader
        const chunk = new DirectBuffer(65536)
        const chunks: DirectBuffer[] = []
        const chunkSizes: int[] = []
        let totalSize = 0
        try {
            while (true) {
                if (this.cancellationRequested) {
                    throw new Error("Request cancelled")
                }
                const read = await reader.read(chunk, 0)
                if (read <= 0) break
                const copy = new DirectBuffer(read)
                copy.copyFrom(chunk, 0, 0, read)
                chunks.push(copy)
                chunkSizes.push(read)
                totalSize += read
            }
        } catch (e) {
            chunk.close()
            for (let i = 0; i < chunks.length; i++) {
                chunks[i].close()
            }
            throw e
        }
        chunk.close()
        await reader.close()
        const statusCode = await response.getStatusCode()
        if (statusCode < 200 || statusCode >= 300) {
            for (let i = 0; i < chunks.length; i++) {
                chunks[i].close()
            }
            throw new Error(`Error: HTTP ${statusCode}`)
        }
        const combined = new DirectBuffer(totalSize)
        let offset = 0
        for (let i = 0; i < chunks.length; i++) {
            combined.copyFrom(chunks[i], 0, offset, chunkSizes[i])
            chunks[i].close()
            offset += chunkSizes[i]
        }
        return combined
    }
}
