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

import { memo } from "arkui.incremental.runtime.annotations"
import { contextLocalScope, contextLocalValue } from "arkui.incremental.runtime"
import { HttpClient } from "arktsx.http-client"
import { Reader } from "arktsx.io"
import {
    LLMClient,
    MediaClientFactory,
    MediaGenerationClient,
    MediaResult,
    MediaProviderConfig,
    UnsupportedMediaCapabilityError,
    ImageGenerationRequest,
    SpeechRequest,
    VideoGenerationRequest,
    AIConfig,
    LLMDescriptor,
    LlmVendor,
    createTextClient,
    mediaProviderConfigFor,
} from "arktsx.llm"
import { TranslateService, TranslateRequest, TranslateResult } from "arktsx.translate"
import { Size } from "arktsx.ui"

const AI_CONTROLLER_SCOPE = "arktsx.ai-components.controller"

/** Debug gate for the [trace] instrumentation; off in release. */
const traceEnabled = false

function unsupportedMediaResult(): MediaResult {
    const result = new MediaResult()
    result.status = "unsupported"
    return result
}

function trace(label: string): void {
    if (traceEnabled) {
        console.log(`[AI ${Date.now().toLong()}] ${label}`)
    }
}

/**
 * Owns LLM access for a WithAI subtree: API key, endpoints and models, plus the
 * lazily-built text client. The three media `generate*` methods are scaffold
 * seams that return a URL once the multimedia extension lands (see Part C).
 */
export class AIController {
    private readonly httpClient: HttpClient
    private readonly config: AIConfig
    private textClient?: LLMClient = undefined
    private imageClient?: MediaGenerationClient = undefined
    private speechClient?: MediaGenerationClient = undefined
    private videoClient?: MediaGenerationClient = undefined
    private translateService?: TranslateService = undefined

    constructor(httpClient: HttpClient, config: AIConfig) {
        this.httpClient = httpClient
        this.config = config
    }

    get providerConfig(): AIConfig {
        return this.config
    }

    /**
     * Raw single-message completion with no prompt templating. Used by A2UI and
     * other callers that build their own full prompt (e.g. system prompt + request).
     */
    async complete(prompt: string): Promise<string> {
        trace("complete start")
        const result = await this.ensureTextClient().sendMessage(prompt, false)
        trace("complete done")
        return result
    }

    async generateText(prompt: string, language: string, length: int, onProgress?: (content: string) => void): Promise<string> {
        trace("generateText start")
        const full = `Respond in ${language}. Length about ${length} words. Topic: ${prompt}`
        const result = await this.ensureTextClient().sendMessage(full, true, onProgress)
        trace("generateText done")
        return result
    }

    async generateMarkdown(prompt: string, language: string, length: int, onProgress?: (content: string) => void): Promise<string> {
        trace("generateMarkdown start")
        const full = `Write Markdown about: ${prompt} (in ${language}, about ${length} words). Return Markdown only.`
        const result = await this.ensureTextClient().sendMessage(full, true, onProgress)
        trace(`generateMarkdown done len=${result.length} preview=${result.substring(0, 120)}`)
        return result
    }

    async generateCode(prompt: string, language: string, onProgress?: (content: string) => void): Promise<string> {
        trace("generateCode start")
        const full = `Write ${language} code for: ${prompt}. Return code only, no commentary.`
        const result = await this.ensureTextClient().sendMessage(full, true, onProgress)
        trace(`generateCode done len=${result.length} preview=${result.substring(0, 120)}`)
        return result
    }

    async generateLayout(prompt: string): Promise<string> {
        trace("generateLayout start")
        const full = `Decide a UI layout direction for: ${prompt}. Reply with exactly one word: vertical or horizontal.`
        const result = await this.ensureTextClient().sendMessage(full, false)
        trace("generateLayout done")
        return result.trim().toLowerCase().includes("horizontal") ? "horizontal" : "vertical"
    }

    /** Streaming reader of raw response chunks — for A2UI and other incremental consumers. */
    async streamMessage(prompt: string): Promise<Reader<string>> {
        return this.ensureTextClient().sendMessageReader(prompt, true)
    }

    /**
     * Push-based streaming: onChunk receives each incremental delta of the
     * response as it arrives. Backed by sendMessage's onProgress (the pull
     * sendMessageReader path currently starves the SSE reader and yields no
     * chunks), so A2UI can drive its surface pipeline directly.
     */
    async streamChunks(prompt: string, onChunk: (chunk: string) => void): Promise<void> {
        let prev = ""
        await this.ensureTextClient().sendMessage(prompt, true, (fullContent: string) => {
            const delta = fullContent.substring(prev.length)
            prev = fullContent
            if (delta.length > 0) {
                onChunk(delta)
            }
        })
    }

    // ---- Media generation (backed by @arktsx/llm multimedia clients) ----

    async generateImage(prompt: string, generationSize: string): Promise<MediaResult> {
        trace("generateImage start")
        try {
            const request = new ImageGenerationRequest()
            request.prompt = prompt
            request.size = generationSize
            const result = await this.ensureImageClient().generateImage(request)
            trace("generateImage done")
            return result
        } catch (error) {
            if (error instanceof UnsupportedMediaCapabilityError) {
                trace("generateImage done (unsupported)")
                return unsupportedMediaResult()
            }
            throw error
        }
    }

    async generateSpeech(prompt: string, length: int, language: string = "en-US"): Promise<MediaResult> {
        trace("generateSpeech start")
        try {
            const request = new SpeechRequest()
            request.prompt = prompt
            request.length = length.toDouble()
            request.voice = this.speechVoice(language)
            request.format = this.config.ttsDefaults.format
            request.language = language
            request.speed = this.config.ttsDefaults.speed
            const result = await this.ensureSpeechClient().generateSpeech(request)
            trace("generateSpeech done")
            return result
        } catch (error) {
            if (error instanceof UnsupportedMediaCapabilityError) {
                trace("generateSpeech done (unsupported)")
                return unsupportedMediaResult()
            }
            throw error
        }
    }

    /** Resolves a TTS voice compatible with [language]. Yandex SpeechKit catalogues
        voices per language, so the default Russian "alena" would 400 on an English
        request — pick an English voice instead. */
    private speechVoice(language: string): string {
        if (this.config.vendorFor(this.config.textToSpeech) === LlmVendor.Yandex) {
            const normalized = language.toLowerCase()
            if (normalized.startsWith("en")) {
                return "john"
            }
            if (normalized.startsWith("ru")) {
                return "alena"
            }
        }
        return this.config.ttsDefaults.voice
    }

    async generateVideo(prompt: string, size: Size, length: int): Promise<MediaResult> {
        trace("generateVideo start")
        try {
            const request = new VideoGenerationRequest()
            request.prompt = prompt
            request.size = `${size.width.toInt()}x${size.height.toInt()}`
            request.lengthSeconds = length
            const result = await this.ensureVideoClient().generateVideo(request)
            trace("generateVideo done")
            return result
        } catch (error) {
            if (error instanceof UnsupportedMediaCapabilityError) {
                trace("generateVideo done (unsupported)")
                return unsupportedMediaResult()
            }
            throw error
        }
    }

    async translate(request: TranslateRequest): Promise<TranslateResult> {
        trace("translate start")
        const result = await this.ensureTranslateService().translate(request)
        trace("translate done")
        return result
    }

    async translateStream(request: TranslateRequest): Promise<Reader<string>> {
        return this.ensureTranslateService().translateStream(request)
    }

    async detectLanguage(text: string): Promise<string> {
        return this.ensureTranslateService().detectLanguage(text)
    }

    async translateBatch(texts: string[], to: string, from?: string): Promise<TranslateResult[]> {
        return this.ensureTranslateService().translateBatch(texts, to, from)
    }

    shutdown(): void {
        if (this.textClient !== undefined) {
            this.textClient!.shutdown()
        }
        if (this.translateService !== undefined) {
            this.translateService!.shutdown()
        }
        if (this.imageClient !== undefined) {
            this.imageClient!.shutdown()
        }
        if (this.speechClient !== undefined) {
            this.speechClient!.shutdown()
        }
        if (this.videoClient !== undefined) {
            this.videoClient!.shutdown()
        }
    }

    private mediaConfig(descriptor: LLMDescriptor): MediaProviderConfig {
        return mediaProviderConfigFor(this.config, descriptor)
    }

    private ensureImageClient(): MediaGenerationClient {
        if (this.imageClient === undefined) {
            this.imageClient = MediaClientFactory.createImageClient(this.mediaConfig(this.config.imageGeneration), this.httpClient)
        }
        return this.imageClient!
    }

    private ensureSpeechClient(): MediaGenerationClient {
        if (this.speechClient === undefined) {
            this.speechClient = MediaClientFactory.createSpeechClient(this.mediaConfig(this.config.textToSpeech), this.httpClient)
        }
        return this.speechClient!
    }

    private ensureVideoClient(): MediaGenerationClient {
        if (this.videoClient === undefined) {
            this.videoClient = MediaClientFactory.createVideoClient(this.mediaConfig(this.config.video), this.httpClient)
        }
        return this.videoClient!
    }

    private ensureTextClient(): LLMClient {
        if (this.textClient === undefined) {
            this.textClient = createTextClient(this.httpClient, this.config)
        }
        return this.textClient!
    }

    private ensureTranslateService(): TranslateService {
        if (this.translateService === undefined) {
            this.translateService = new TranslateService(this.httpClient, this.config)
        }
        return this.translateService!
    }
}

/**
 * Scopes an AIController to the wrapped subtree. AI components read it via
 * [ambientAIController] and fail when used outside this scope.
 */
@memo
export function WithAI(controller: AIController, @memo content: () => void): void {
    contextLocalScope(AI_CONTROLLER_SCOPE, controller, content)
}

/**
 * Returns the AIController provided by the nearest [WithAI]. Throws when none
 * is in scope — AI components are only valid inside a WithAI subtree.
 */
@memo
export function ambientAIController(): AIController {
    const controller = contextLocalValue<AIController>(AI_CONTROLLER_SCOPE)
    // @SuppressWarnings("constant-condition")
    if (controller === undefined) {
        throw new Error("[ambientAIController] AI components must be used inside WithAI(controller)")
    }
    return controller
}
