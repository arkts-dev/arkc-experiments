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
import { Reader } from "arktsx.io"
import { AIConfig, createTextClient, LLMClient } from "arktsx.llm"
import { TranslateRequest, TranslateResult } from "./types"

// Cap on concurrent LLM round-trips in translateBatch. A batch of N with
// `from:"auto"` still issues 2N sequential calls per item (detect, then
// translate), so the cap bounds total in-flight requests, not just item count.
const TRANSLATE_BATCH_CONCURRENCY = 4

/**
 * LLM-backed translation. Wraps @arktsx/llm's text clients behind a plain
 * Promise/Reader API; UI-free so it is usable from CLI and headless programs.
 */
export class TranslateService {
    private readonly httpClient: HttpClientInterface
    private readonly config: AIConfig
    private textClient?: LLMClient = undefined

    constructor(httpClient: HttpClientInterface, config: AIConfig) {
        this.httpClient = httpClient
        this.config = config
    }

    async translate(request: TranslateRequest): Promise<TranslateResult> {
        const result = new TranslateResult()
        result.model = this.config.text.model
        if (request.from === "auto") {
            const detected = await this.detectLanguage(request.text)
            result.detectedLanguage = detected
            result.text = await this.ensureTextClient().sendMessage(this.buildPrompt(request, detected), false)
        } else {
            result.text = await this.ensureTextClient().sendMessage(this.buildPrompt(request, request.from), false)
        }
        return result
    }

    async translateStream(request: TranslateRequest): Promise<Reader<string>> {
        if (request.from === "auto") {
            const detected = await this.detectLanguage(request.text)
            return this.ensureTextClient().sendMessageReader(this.buildPrompt(request, detected), true)
        }
        return this.ensureTextClient().sendMessageReader(this.buildPrompt(request, request.from), true)
    }

    async detectLanguage(text: string): Promise<string> {
        const prompt = 'Identify the language of the text between <text> and </text>. Reply with only its ' +
            'ISO-639-1 code (for example "en", "zh", "de", "fr"), nothing else.\n\n<text>\n' + text + '\n</text>'
        const detected = await this.ensureTextClient().sendMessage(prompt, false)
        return detected.trim().toLowerCase()
    }

    async translateBatch(texts: string[], to: string, from?: string): Promise<TranslateResult[]> {
        const results: TranslateResult[] = []
        for (let start = 0; start < texts.length; start += TRANSLATE_BATCH_CONCURRENCY) {
            const chunk: Promise<TranslateResult>[] = []
            const end = start + TRANSLATE_BATCH_CONCURRENCY
            for (let i = start; i < end && i < texts.length; i++) {
                const request = new TranslateRequest()
                request.text = texts[i]
                request.to = to
                if (from !== undefined) {
                    request.from = from
                }
                chunk.push(this.translate(request))
            }
            const chunkResults = await Promise.all(chunk)
            for (let i = 0; i < chunkResults.length; i++) {
                results.push(chunkResults[i])
            }
        }
        return results
    }

    shutdown(): void {
        if (this.textClient !== undefined) {
            this.textClient!.shutdown()
        }
    }

    private buildPrompt(request: TranslateRequest, source: string): string {
        let prompt = `Translate the following text from ${source} to ${request.to}.\n`
        if (request.style.length > 0) {
            prompt += `Use a ${request.style} tone.\n`
        }
        const glossary = request.glossary
        if (glossary !== undefined) {
            if (glossary.length > 0) {
                prompt += "Respect this terminology glossary:\n" + glossary.join("\n") + "\n"
            }
        }
        const context = request.context
        if (context !== undefined) {
            if (context.length > 0) {
                prompt += `Context to disambiguate: ${context}\n`
            }
        }
        prompt += "Return only the translation, with no commentary, notes, or quotation marks.\n\n" +
            "Translate the text between <text> and </text>:\n<text>\n" + request.text + "\n</text>"
        return prompt
    }

    private ensureTextClient(): LLMClient {
        if (this.textClient === undefined) {
            this.textClient = createTextClient(this.httpClient, this.config)
        }
        return this.textClient!
    }
}
