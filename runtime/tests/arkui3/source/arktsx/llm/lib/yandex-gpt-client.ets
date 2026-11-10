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

import { HttpClientInterface, RequestOptions, HttpResponse } from 'arktsx.http-client'
import { Reader, StringArrayReader, JsonAccumulatingReader } from 'arktsx.io'
import { LLMClient, LLMOptions } from './llm-client'

/**
 * YandexGPT text client (Foundation Models). Not OpenAI-compatible: posts a
 * `modelUri` + `messages` body to /foundationModels/v1/completion and reads
 * `result.alternatives[0].message.text`. Streaming responses are newline-
 * delimited JSON, each line carrying the accumulated text.
 */
export class YandexGPTClient extends LLMClient {
    constructor(httpClient: HttpClientInterface, options: LLMOptions) {
        super(httpClient, options)
        this.options.authScheme = "Api-Key"
    }

    async sendMessage(message: string, stream: boolean = false, onProgress?: (content: string) => void): Promise<string> {
        this.checkShutdown()
        const options = this.buildRequestOptions(message, stream)
        const response = await this.httpClient.request(this.options.apiUrl, "POST", options)
        const raw = await this.readText(response)
        const texts = this.extractTexts(raw)
        if (texts.length === 0) {
            throw new Error("Error: empty YandexGPT response")
        }
        if (onProgress !== undefined) {
            for (let i = 0; i < texts.length; i++) {
                onProgress(texts[i])
            }
        }
        return texts[texts.length - 1]
    }

    async sendMessageReader(message: string, stream: boolean = true): Promise<Reader<string>> {
        this.checkShutdown()
        const options = this.buildRequestOptions(message, true)
        const response = await this.httpClient.request(this.options.apiUrl, "POST", options)
        const statusCode = await response.getStatusCode()
        if (statusCode < 200 || statusCode >= 300) {
            const errorBody = await this.readRemaining(response.reader)
            throw new Error(`Error: HTTP ${statusCode}: ${errorBody.substring(0, 200)}`)
        }
        return new YandexTextReader(new JsonAccumulatingReader(response.reader))
    }

    private async readRemaining(reader: Reader<string>): Promise<string> {
        const chunks: string[] = []
        while (true) {
            const chunk = await reader.read()
            if (chunk === undefined) break
            chunks.push(chunk)
        }
        return chunks.join("")
    }

    private buildRequestOptions(message: string, stream: boolean): RequestOptions {
        const modelUri = `gpt://${this.options.folderId}/${this.options.model}/latest`

        const messageObj = new jsonx.JsonElement()
        messageObj.setElement("role", jsonx.JsonElement.createString("user"))
        messageObj.setElement("text", jsonx.JsonElement.createString(message))

        const completionOptions = new jsonx.JsonElement()
        completionOptions.setElement("stream", jsonx.JsonElement.createBoolean(stream))
        completionOptions.setElement("temperature", jsonx.JsonElement.createDouble(0.6))
        completionOptions.setElement("maxTokens", jsonx.JsonElement.createString("2000"))

        const body = new jsonx.JsonElement()
        body.setElement("modelUri", jsonx.JsonElement.createString(modelUri))
        body.setElement("completionOptions", completionOptions)
        body.setElement("messages", jsonx.JsonElement.createArray([messageObj]))

        return {
            body: JSON.stringifyJsonElement(body),
            headers: [
                "Content-Type: application/json",
                `Authorization: ${this.options.authScheme} ${this.options.apiKey}`
            ],
            timeout: this.options.timeout,
            connectTimeout: this.options.connectTimeout
        }
    }

    private async readText(response: HttpResponse): Promise<string> {
        const reader = response.reader
        const chunks: string[] = []
        while (true) {
            if (this.cancellationRequested) {
                throw new Error("Request cancelled")
            }
            const chunk = await reader.read()
            if (chunk === undefined) break
            chunks.push(chunk)
        }
        await reader.close()
        const statusCode = await response.getStatusCode()
        if (statusCode < 200 || statusCode >= 300) {
            throw new Error(`Error: HTTP ${statusCode}: ${chunks.join("").substring(0, 200)}`)
        }
        return chunks.join("")
    }

    private extractTexts(raw: string): string[] {
        const texts: string[] = []
        const lines = raw.split("\n")
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim()
            if (line.length === 0) continue
            const text = this.extractText(line)
            if (text !== undefined) {
                texts.push(text)
            }
        }
        // Non-streaming: a single JSON object (no newlines). Fall back to it.
        if (texts.length === 0) {
            const text = this.extractText(raw)
            if (text !== undefined) {
                texts.push(text)
            }
        }
        return texts
    }

    private extractText(jsonStr: string): string | undefined {
        let root: jsonx.JsonElement
        try {
            root = JSON.parseJsonElement(jsonStr)
        } catch (e) {
            // A streaming completion may yield a non-JSON chunk (e.g. a keep-alive
            // or partial line) — treat it as no content rather than failing the call.
            return undefined
        }
        const result = root.tryGetElement("result")
        if (result === undefined || result.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }
        const alternatives = result.tryGetElement("alternatives")
        if (alternatives === undefined || alternatives.jsonType !== jsonx.JsonType.JsonArray) {
            return undefined
        }
        const alts = alternatives.asArray()
        if (alts.length === 0) {
            return undefined
        }
        const first = alts[0]
        if (first.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }
        const message = first.tryGetElement("message")
        if (message === undefined || message.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }
        const text = message.tryGetElement("text")
        if (text !== undefined && text.jsonType === jsonx.JsonType.JsonString) {
            return text.asString()
        }
        return undefined
    }
}

/** Streaming reader that extracts YandexGPT text (`result.alternatives[0].message.text`) from each accumulated JSON object. */
class YandexTextReader implements Reader<string> {
    private source: Reader<jsonx.JsonElement>
    // YandexGPT streams the full accumulated text on every line, so emit only
    // the delta since the previous line. Consumers append deltas (translate,
    // A2UI); returning the accumulated text would duplicate the seen prefix.
    private previous: string = ""

    constructor(source: Reader<jsonx.JsonElement>) {
        this.source = source
    }

    async read(): Promise<string | undefined> {
        while (true) {
            const element = await this.source.read()
            if (element === undefined) return undefined
            const text = extractYandexText(element)
            if (text === undefined) continue
            const delta = text.startsWith(this.previous) ? text.substring(this.previous.length) : text
            this.previous = text
            if (delta.length === 0) continue
            return delta
        }
    }

    close(): void {
        this.source.close()
    }
}

function extractYandexText(element: jsonx.JsonElement): string | undefined {
    const result = element.tryGetElement("result")
    if (result === undefined || result.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const alternatives = result.tryGetElement("alternatives")
    if (alternatives === undefined || alternatives.jsonType !== jsonx.JsonType.JsonArray) return undefined
    const alts = alternatives.asArray()
    if (alts.length === 0) return undefined
    const first = alts[0]
    if (first.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const message = first.tryGetElement("message")
    if (message === undefined || message.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const text = message.tryGetElement("text")
    if (text !== undefined && text.jsonType === jsonx.JsonType.JsonString) return text.asString()
    return undefined
}
