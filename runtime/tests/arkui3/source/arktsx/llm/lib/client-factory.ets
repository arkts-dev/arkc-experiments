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
import { AIConfig, LlmVendor } from './config'
import { LLMClient, LLMOptions } from './llm-client'
import { DeepSeekClient, DeepseekOptions } from './deepseek-client'
import { GLMClient, GLMOptions } from './glm-client'
import { YandexGPTClient } from './yandex-gpt-client'

/**
 * Builds the text LLM client for a config's `text` slot: the GLM client for GLM,
 * the ChatGPT-compatible DeepSeek client for every other vendor (DeepSeek, OpenAI,
 * OpenRouter, Groq all speak the same wire format). Shared by @arktsx/translate
 * and @arktsx/ai-components so the vendor→client mapping lives in one place.
 */
export function createTextClient(httpClient: HttpClientInterface, config: AIConfig): LLMClient {
    const descriptor = config.text
    const endpoint = descriptor.endpoint
    const model = descriptor.model
    const apiKey = config.keyFor(descriptor)
    if (config.vendorFor(descriptor) === LlmVendor.GLM) {
        const options = new GLMOptions(apiKey, endpoint)
        options.model = model
        options.timeout = config.timeout.toDouble()
        options.connectTimeout = config.connectTimeout.toDouble()
        return new GLMClient(httpClient, options)
    }
    if (config.vendorFor(descriptor) === LlmVendor.Yandex) {
        const options = new LLMOptions()
        options.apiKey = apiKey
        options.apiUrl = endpoint
        options.provider = "yandex"
        options.model = model
        options.folderId = config.folderId
        options.authScheme = "Api-Key"
        options.timeout = config.timeout.toDouble()
        options.connectTimeout = config.connectTimeout.toDouble()
        return new YandexGPTClient(httpClient, options)
    }
    const options = new DeepseekOptions(apiKey, endpoint)
    options.model = model
    options.timeout = config.timeout.toDouble()
    options.connectTimeout = config.connectTimeout.toDouble()
    return new DeepSeekClient(httpClient, options)
}
