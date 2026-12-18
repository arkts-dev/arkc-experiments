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
import { ChatGPTCompatibleClient } from './chatgpt-client'
import { LLMOptions, ChatRequest } from './llm-client'
import { getLlmModelForProvider } from './utils'

// Default values for GLM (ChatGLM)
// OpenAI-compatible endpoint for GLM
const DEFAULT_OPENAI_URL = "https://open.bigmodel.cn/api/paas/v4/chat/completions"
// Anthropic-compatible endpoint for GLM
const DEFAULT_ANTHROPIC_URL = "https://open.bigmodel.cn/api/anthropic"
const DEFAULT_API_KEY = "NO API KEY HAS BEEN LOADED"

/**
 * GLM-specific options extending LLMOptions.
 */
export class GLMOptions extends LLMOptions {
    maxTokens: int = 800
    temperature: number = 0.7

    constructor(apiKey: string, openaiUrl: string, anthropicUrl?: string) {
        super()
        this.apiKey = apiKey
        this.openaiUrl = openaiUrl
        this.anthropicUrl = anthropicUrl
        this.apiUrl = openaiUrl  // Default to OpenAI format
        this.provider = "glm"
        this.model = getLlmModelForProvider("glm")  // "glm-5.2"
    }
}

/**
 * GLM client implementing ChatGPT-compatible API.
 * ChatGLM provides OpenAI-compatible API endpoint.
 */
export class GLMClient extends ChatGPTCompatibleClient {

    constructor(httpClient: HttpClientInterface, options: GLMOptions) {
        super(httpClient, options)
    }

    setOptions(options: GLMOptions): void {
        super.setOptions(options)
    }

    /**
     * Convenience constructor for backward compatibility.
     * @param apiKey API key for authentication
     * @param apiUrl OpenAI-compatible endpoint URL
     * @param httpClient HTTP client instance
     * @param provider Optional provider name override
     */
    static create(apiKey: string, apiUrl: string, httpClient: HttpClientInterface, provider?: string): GLMClient {
        const options = new GLMOptions(apiKey, apiUrl)
        if (provider !== undefined && provider.length > 0) {
            options.provider = provider
        }
        return new GLMClient(httpClient, options)
    }

    /**
     * Create with both OpenAI and Anthropic endpoints.
     * @param apiKey API key for authentication
     * @param openaiUrl OpenAI-compatible endpoint (/chat/completions)
     * @param anthropicUrl Anthropic-compatible endpoint (/messages or /anthropic)
     * @param httpClient HTTP client instance
     * @param provider Optional provider name override
     */
    static createWithEndpoints(
        apiKey: string,
        openaiUrl: string,
        anthropicUrl: string,
        httpClient: HttpClientInterface,
        provider?: string
    ): GLMClient {
        const options = new GLMOptions(apiKey, openaiUrl, anthropicUrl)
        if (provider !== undefined && provider.length > 0) {
            options.provider = provider
        }
        return new GLMClient(httpClient, options)
    }

    /**
     * Create a ChatRequest from options and message.
     */
    protected createChatRequest(message: string, stream: boolean): ChatRequest {
        const request = new ChatRequest()
        request.model = this.options.model
        request.messages = [{
            role: "user",
            content: message
        }]
        request.max_tokens = (this.options as GLMOptions).maxTokens
        request.temperature = (this.options as GLMOptions).temperature
        request.stream = stream
        return request
    }
}
