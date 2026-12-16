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

import { HttpClientInterface, RequestOptions } from 'arktsx.http-client'
import { Reader } from 'arktsx.io'

/**
 * Base options for LLM clients.
 */
export class LLMOptions {
    apiKey: string = ""
    apiUrl: string = ""
    // OpenAI-compatible endpoint (/chat/completions format)
    openaiUrl?: string
    // Anthropic-compatible endpoint (/messages format)
    anthropicUrl?: string
    provider: string = ""
    model: string = ""      // LLM model name (e.g. "deepseek-v4-flash", "glm-4")
    /**
     * Reasoning effort for models that emit a thinking phase (DeepSeek V4,
     * OpenAI o-series). "none" turns reasoning off so the answer streams as
     * `content` directly — the SSE reader does not extract `reasoning_content`,
     * so any non-"none" value silently delays streaming until thinking ends.
     * Off by default.
     */
    reasoningEffort: string = "none"
    // Authorization scheme in the `Authorization` header. OpenAI-style providers
    // use "Bearer"; Yandex SpeechKit uses "Api-Key".
    authScheme: string = "Bearer"
    // Yandex Cloud folder ID, used to assemble model URIs like
    // `art://<folderId>/yandex-art/latest`.
    folderId: string = ""
    timeout: double = 600000.0
    connectTimeout: double = 60000.0
}

/**
 * Common data structures for LLM APIs.
 */
export class ChatMessage {
    role: string = ""
    content: string = ""
}

export class ChatRequest {
    model: string = ""
    messages: ChatMessage[] = []
    max_tokens?: int
    temperature?: number
    stream?: boolean
    /**
     * Reasoning effort for models that support a thinking phase (DeepSeek V4,
     * OpenAI o-series). "none" disables reasoning entirely so the model emits
     * `content` directly — without it a reasoning model streams a long
     * `reasoning_content` phase (which the SSE reader does not extract) before
     * any visible answer, breaking streaming for AI components.
     */
    reasoning_effort?: string
}

export class Choice {
    index: int = 0
    message: ChatMessage = new ChatMessage()
    finish_reason: string = ""
}

export class Usage {
    prompt_tokens: int = 0
    completion_tokens: int = 0
    total_tokens: int = 0
}

export class ApiError {
    message: string = ""
    type: string = ""
    code: string = ""
}

export class ErrorResponse {
    error: ApiError = new ApiError()
}

export class ChatResponse {
    id: string = ""
    @JSONRename("object") __object: string = ""
    created: long = 0
    model: string = ""
    choices: Choice[] = []
    usage: Usage = new Usage()
}

/**
 * Concrete base for HTTP-backed clients. Owns the HTTP lifecycle shared by
 * chat and media-generation clients: request options, cancellation, shutdown,
 * and progress dispatch.
 */
export class BaseClient {
    protected httpClient: HttpClientInterface
    protected options: LLMOptions
    protected shutdownFlag: boolean = false
    protected cancellationRequested: boolean = false
    protected currentReject: ((error: Error) => void) | undefined = undefined

    constructor(httpClient: HttpClientInterface, options: LLMOptions) {
        this.httpClient = httpClient
        this.options = options
    }

    setOptions(options: LLMOptions): void {
        this.options = options
    }

    getOptions(): LLMOptions {
        return this.options
    }

    cancel(): void {
        this.cancellationRequested = true
        if (this.currentReject) {
            this.currentReject!(new Error("Request cancelled"))
            this.currentReject = undefined
        }
    }

    resetCancellation(): void {
        this.cancellationRequested = false
    }

    shutdown(): void {
        this.shutdownFlag = true
    }

    isShutdown(): boolean {
        return this.shutdownFlag
    }

    protected checkShutdown(): void {
        if (this.shutdownFlag) {
            throw new Error("LLMClient has been shutdown")
        }
    }

    protected safeCallProgress(onProgress?: (content: string) => void, content?: string): void {
        // @SuppressWarnings("implicit-truthiness")
        if (!this.shutdownFlag && onProgress && content !== undefined) {
            onProgress(content)
        }
    }

    protected createRequestOptions(
        body: string,
        stream?: boolean,
        timeout?: number,
        connectTimeout?: number
    ): RequestOptions {
        const headers: string[] = [
            "Content-Type: application/json",
            `Authorization: ${this.options.authScheme} ${this.options.apiKey}`
        ]
        return {
            body,
            headers,
            timeout: timeout ?? this.options.timeout,
            connectTimeout: connectTimeout ?? this.options.connectTimeout
        }
    }
}

/**
 * Base class for LLM chat clients.
 */
export abstract class LLMClient extends BaseClient {
    constructor(httpClient: HttpClientInterface, options: LLMOptions) {
        super(httpClient, options)
    }

    abstract sendMessage(
        message: string,
        stream?: boolean,
        onProgress?: (content: string) => void
    ): Promise<string>

    abstract sendMessageReader(
        message: string,
        stream?: boolean
    ): Promise<Reader<string>>
}
