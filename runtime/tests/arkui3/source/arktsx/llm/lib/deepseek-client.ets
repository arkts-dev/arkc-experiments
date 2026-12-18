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

// Default values
const DEFAULT_OPENAI_URL = "https://api.deepseek.com/v1/chat/completions"
const DEFAULT_ANTHROPIC_URL = "https://api.deepseek.com/anthropic"
const DEFAULT_API_KEY = "NO API KEY HAS BEEN LOADED"

/**
 * DeepSeek-specific options extending LLMOptions.
 */
export class DeepseekOptions extends LLMOptions {
    maxTokens?: int = undefined
    temperature: number = 0.7

    constructor(apiKey: string, openaiUrl: string, anthropicUrl?: string) {
        super()
        this.apiKey = apiKey
        this.openaiUrl = openaiUrl
        this.anthropicUrl = anthropicUrl
        this.apiUrl = openaiUrl  // Default to OpenAI format
        this.provider = "deepseek"
        this.model = getLlmModelForProvider("deepseek")
    }
}

/**
 * DeepSeek client implementing ChatGPT-compatible API.
 */
export class DeepSeekClient extends ChatGPTCompatibleClient {

    constructor(httpClient: HttpClientInterface, options: DeepseekOptions) {
        super(httpClient, options)
    }

    setOptions(options: DeepseekOptions): void {
        super.setOptions(options)
    }

    /**
     * Convenience constructor for backward compatibility.
     */
    static create(apiKey: string, apiUrl: string, httpClient: HttpClientInterface, provider?: string): DeepSeekClient {
        const options = new DeepseekOptions(apiKey, apiUrl)
        if (provider !== undefined && provider.length > 0) {
            options.provider = provider
        }
        return new DeepSeekClient(httpClient, options)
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
        request.max_tokens = (this.options as DeepseekOptions).maxTokens
        request.temperature = (this.options as DeepseekOptions).temperature
        request.stream = stream
        // DeepSeek V4 models reason by default and emit their thinking as
        // `reasoning_content` (which the SSE reader ignores), so nothing reaches
        // the UI until thinking ends. `reasoningEffort` defaults to "none" so the
        // answer streams as `content`; set it (e.g. "low"/"medium"/"high") to
        // re-enable reasoning.
        request.reasoning_effort = this.options.reasoningEffort
        return request
    }
}
