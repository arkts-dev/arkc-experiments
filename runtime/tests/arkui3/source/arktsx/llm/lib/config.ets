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

/**
 * Known LLM vendors with a predefined capability model mapping.
 */
export enum LlmVendor {
    DeepSeek = 0,
    GLM = 1,
    OpenAI = 2,
    OpenRouter = 3,
    Groq = 4,
    Yandex = 5,
}

/**
 * One capability's LLM + endpoint. An empty endpoint means "derive from the
 * vendor default"; an empty model means the capability is unsupported for that
 * vendor.
 */
export class LLMDescriptor {
    vendor?: LlmVendor = undefined
    model: string = ""
    endpoint: string = ""
    apiKey: string = ""
}

/**
 * Vendor-specific speech defaults. These are request parameters (voice, format,
 * speed) rather than endpoint wiring, so they live beside the capability
 * descriptors instead of on them.
 */
export class TtsDefaults {
    voice: string = ""
    format: string = "mp3"
    speed: double = 1.0
    language: string = ""
}

/**
 * Aggregated LLM access config: one slot per capability kind, each binding an
 * LLM to its endpoint, plus a shared API key fallback. Assembled from a vendor
 * and key via [getAIConfig].
 */
export class AIConfig {
    vendor: LlmVendor = LlmVendor.DeepSeek
    apiKey: string = ""
    folderId: string = ""
    text: LLMDescriptor = new LLMDescriptor()
    vision: LLMDescriptor = new LLMDescriptor()
    imageGeneration: LLMDescriptor = new LLMDescriptor()
    textToSpeech: LLMDescriptor = new LLMDescriptor()
    speechToText: LLMDescriptor = new LLMDescriptor()
    video: LLMDescriptor = new LLMDescriptor()
    ttsDefaults: TtsDefaults = new TtsDefaults()
    timeout: int = 600000
    connectTimeout: int = 60000

    vendorFor(descriptor: LLMDescriptor): LlmVendor {
        if (descriptor.vendor !== undefined) {
            return descriptor.vendor!
        }
        return this.vendor
    }

    keyFor(descriptor: LLMDescriptor): string {
        return descriptor.apiKey.length > 0 ? descriptor.apiKey : this.apiKey
    }
}

function descriptor(model: string, endpoint: string = ""): LLMDescriptor {
    const d = new LLMDescriptor()
    d.model = model
    d.endpoint = endpoint
    return d
}

export function llmVendorToString(vendor: LlmVendor): string {
    switch (vendor) {
        case LlmVendor.DeepSeek: return "deepseek"
        case LlmVendor.GLM: return "glm"
        case LlmVendor.OpenAI: return "openai"
        case LlmVendor.OpenRouter: return "openrouter"
        case LlmVendor.Groq: return "groq"
        case LlmVendor.Yandex: return "yandex"
        default: throw new Error(`Unknown LLM vendor id: ${vendor}`)
    }
}

/**
 * Maps a vendor to the resolver key used by this module's get*ForProvider
 * functions. Differs from [llmVendorToString] only for OpenAI, which the
 * provider registry keys as "chatgpt" — keep these two mappings next to each
 * other so the divergence is visible in one place.
 */
export function llmVendorResolverKey(vendor: LlmVendor): string {
    switch (vendor) {
        case LlmVendor.DeepSeek: return "deepseek"
        case LlmVendor.GLM: return "glm"
        case LlmVendor.OpenAI: return "chatgpt"
        case LlmVendor.OpenRouter: return "openrouter"
        case LlmVendor.Groq: return "groq"
        case LlmVendor.Yandex: return "yandex"
        default: throw new Error(`Unknown LLM vendor id: ${vendor}`)
    }
}

export function parseLlmVendor(value: string): LlmVendor {
    const normalized = value.trim().toLowerCase()
    if (normalized === "deepseek") return LlmVendor.DeepSeek
    if (normalized === "glm" || normalized === "zhipuai" || normalized === "zhipu") return LlmVendor.GLM
    if (normalized === "openai" || normalized === "chatgpt") return LlmVendor.OpenAI
    if (normalized === "openrouter") return LlmVendor.OpenRouter
    if (normalized === "groq") return LlmVendor.Groq
    if (normalized === "yandex") return LlmVendor.Yandex
    throw new Error(`Unknown LLM vendor: ${value}`)
}

/**
 * Derives the vendor from a model identifier (e.g. "openrouter/gpt-4o" → OpenRouter,
 * "cogview-3-flash" → GLM, "deepseek-v4-flash" → DeepSeek). The model names in the
 * provider registries encode their provider via prefix.
 */
export function vendorFromModel(model: string): LlmVendor {
    if (model.startsWith("openrouter/")) return LlmVendor.OpenRouter
    if (model.startsWith("openai/")) return LlmVendor.OpenAI
    if (model.startsWith("glm-") || model.startsWith("cogview-") || model.startsWith("chatglm")) return LlmVendor.GLM
    if (model.startsWith("deepseek-")) return LlmVendor.DeepSeek
    if (model.startsWith("gpt-") || model.startsWith("o1-") || model.startsWith("o3-") || model.startsWith("tts-")) return LlmVendor.OpenAI
    if (model.startsWith("playai/") || model.startsWith("groq/") || model.startsWith("whisper-large")) return LlmVendor.Groq
    if (model.startsWith("yandex")) return LlmVendor.Yandex
    return LlmVendor.DeepSeek
}

function aiConfigTemplate(vendor: LlmVendor): AIConfig {
    const config = new AIConfig()
    config.vendor = vendor
    switch (vendor) {
        case LlmVendor.DeepSeek:
            config.text = descriptor("deepseek-v4-flash", "https://api.deepseek.com/v1/chat/completions")
            config.vision = descriptor("")
            config.imageGeneration = descriptor("")
            config.textToSpeech = descriptor("")
            config.video = descriptor("")
            break
        case LlmVendor.GLM:
            config.text = descriptor("glm-5.2", "https://open.bigmodel.cn/api/paas/v4/chat/completions")
            config.vision = descriptor("glm-4.6v-flashx", "https://open.bigmodel.cn/api/paas/v4/chat/completions")
            config.imageGeneration = descriptor("cogview-3-flash", "https://open.bigmodel.cn/api/paas/v4/images/generations")
            config.textToSpeech = descriptor("glm-4-voice", "https://open.bigmodel.cn/api/paas/v4/chat/completions") // to verify
            config.video = descriptor("cogvideox", "https://open.bigmodel.cn/api/paas/v4/videos/generations") // to verify
            break
        case LlmVendor.OpenAI:
            config.text = descriptor("gpt-4o", "https://api.openai.com/v1/chat/completions")
            config.vision = descriptor("gpt-4o", "https://api.openai.com/v1/chat/completions")
            config.imageGeneration = descriptor("gpt-image-1", "https://api.openai.com/v1/images/generations")
            config.textToSpeech = descriptor("gpt-4o-mini-tts", "https://api.openai.com/v1/audio/speech")
            config.speechToText = descriptor("whisper-1", "https://api.openai.com/v1/audio/transcriptions")
            config.ttsDefaults.voice = "alloy"
            config.video = descriptor("sora-2", "https://api.openai.com/v1/video") // to verify
            break
        case LlmVendor.OpenRouter:
            config.text = descriptor("deepseek/deepseek-v4-flash", "https://openrouter.ai/api/v1/chat/completions")
            config.vision = descriptor("openrouter/gpt-4o", "https://openrouter.ai/api/v1/chat/completions")
            config.imageGeneration = descriptor("openrouter/gpt-image-1", "https://openrouter.ai/api/v1/images/generations") // to verify
            config.textToSpeech = descriptor("openai/tts-1", "https://openrouter.ai/api/v1/audio/speech")
            config.video = descriptor("") // to verify
            break
        case LlmVendor.Groq:
            config.text = descriptor("llama-3.3-70b-versatile", "https://api.groq.com/openai/v1/chat/completions")
            config.vision = descriptor("llama-3.2-90b-vision-preview", "https://api.groq.com/openai/v1/chat/completions")
            config.imageGeneration = descriptor("")
            config.textToSpeech = descriptor("playai/tts", "https://api.groq.com/openai/v1/audio/speech")
            config.speechToText = descriptor("whisper-large-v3-turbo", "https://api.groq.com/openai/v1/audio/transcriptions")
            config.video = descriptor("")
            break
        case LlmVendor.Yandex:
            config.text = descriptor("yandexgpt", "https://llm.api.cloud.yandex.net/foundationModels/v1/completion")
            config.vision = descriptor("")
            config.imageGeneration = descriptor("yandex-art", "https://llm.api.cloud.yandex.net/foundationModels/v1/imageGenerationAsync")
            config.textToSpeech = descriptor("", "https://tts.api.cloud.yandex.net/speech/v1/tts:synthesize")
            config.speechToText = descriptor("", "https://stt.api.cloud.yandex.net/speech/v1/stt:recognize")
            config.ttsDefaults.voice = "alena"
            config.ttsDefaults.format = "lpcm"
            config.ttsDefaults.language = "ru-RU"
            config.video = descriptor("")
            break
        default:
            throw new Error(`Unknown LLM vendor id: ${vendor}`)
    }
    // Stamp every capability descriptor with its vendor so per-capability
    // overrides (config.imageGeneration = getAIConfig(Yandex, …).imageGeneration)
    // keep routing to the right provider instead of falling back to config.vendor.
    config.text.vendor = vendor
    config.vision.vendor = vendor
    config.imageGeneration.vendor = vendor
    config.textToSpeech.vendor = vendor
    config.speechToText.vendor = vendor
    config.video.vendor = vendor
    return config
}

/**
 * Assemble a full config for a known vendor from just an API key.
 * An optional `model` overrides the default text LLM.
 */
export function getAIConfig(vendor: LlmVendor, apiKey: string, model?: string): AIConfig {
    const config = aiConfigTemplate(vendor)
    config.apiKey = apiKey
    // Stamp each capability descriptor with its key too, so a per-capability
    // override (config.imageGeneration = getAIConfig(Yandex, key).imageGeneration)
    // carries its own key instead of falling back to config.apiKey.
    config.text.apiKey = apiKey
    config.vision.apiKey = apiKey
    config.imageGeneration.apiKey = apiKey
    config.textToSpeech.apiKey = apiKey
    config.speechToText.apiKey = apiKey
    config.video.apiKey = apiKey
    if (model !== undefined && model.length > 0) {
        config.text.model = model
    }
    return config
}

/**
 * All four vendor templates with empty API keys — for settings UIs / pickers.
 */
export function aiConfigTemplates(): AIConfig[] {
    return [
        aiConfigTemplate(LlmVendor.DeepSeek),
        aiConfigTemplate(LlmVendor.GLM),
        aiConfigTemplate(LlmVendor.OpenAI),
        aiConfigTemplate(LlmVendor.OpenRouter),
        aiConfigTemplate(LlmVendor.Groq),
        aiConfigTemplate(LlmVendor.Yandex),
    ]
}

/**
 * A capability (service type) an LLM provider may or may not support. Mirrors
 * the AIConfig descriptor slots, so clients can ask "which vendors do TTS?".
 */
export enum AICapability {
    Text = 0,
    Vision = 1,
    ImageGeneration = 2,
    TextToSpeech = 3,
    SpeechToText = 4,
    Video = 5,
}

/** All known vendors in a stable display order. */
export function allVendors(): LlmVendor[] {
    return [
        LlmVendor.DeepSeek,
        LlmVendor.GLM,
        LlmVendor.OpenAI,
        LlmVendor.OpenRouter,
        LlmVendor.Groq,
        LlmVendor.Yandex,
    ]
}

/** Vendors whose template wires a non-empty model/endpoint for [capability]. */
export function getVendorsForCapability(capability: AICapability): LlmVendor[] {
    const result: LlmVendor[] = []
    const vendors = allVendors()
    for (let i = 0; i < vendors.length; i++) {
        const config = aiConfigTemplate(vendors[i])
        const descriptor = capabilityDescriptor(config, capability)
        if (descriptor.model.length > 0 || descriptor.endpoint.length > 0) {
            result.push(vendors[i])
        }
    }
    return result
}

function capabilityDescriptor(config: AIConfig, capability: AICapability): LLMDescriptor {
    switch (capability) {
        case AICapability.Text: return config.text
        case AICapability.Vision: return config.vision
        case AICapability.ImageGeneration: return config.imageGeneration
        case AICapability.TextToSpeech: return config.textToSpeech
        case AICapability.SpeechToText: return config.speechToText
        case AICapability.Video: return config.video
        default: return new LLMDescriptor()
    }
}
