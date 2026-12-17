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

// ---- Centralized model registry ----
// Single source of truth for available models and their display labels.
// Users select a fast model and a smart model independently; both are
// sent to smarty, which chooses the appropriate model per task.

// All available model identifiers (provider-agnostic, for UI popdowns)
// "openrouter/" prefix means routed through openrouter.ai
const ALL_MODELS: string[] = [
    // --- LiteLLM proxy (UIF team) ---
    "UIF/deepseek-v4-pro[1m]",
    "UIF/deepseek-v4-flash",
    "UIF/GLM-5.2",
    "UIF/GLM-5.3",
    "UIF/GLM-5-Turbo",
    "UIF/GLM-4.7",
    "UIF/GLM-5.3-Flash",
    "UIF/openrouter/free",
    // --- Direct DeepSeek ---
    "deepseek-v4-flash",
    "deepseek-v4-pro",
    // --- Direct GLM ---
    "glm-4",
    "glm-5.2",
    "glm-5.3",
    // --- OpenRouter: fast/cheap ---
    "openrouter/deepseek-v4-flash",
    "openrouter/gemini-2.5-flash",
    "openrouter/claude-haiku-4.5",
    "openrouter/gpt-4.1-mini",
    // --- OpenRouter: smart/powerful ---
    "openrouter/deepseek-v4-pro",
    "openrouter/gpt-4o",
    "openrouter/gpt-4.1",
    "openrouter/claude-sonnet-4",
    "openrouter/claude-opus-4",
    "openrouter/gemini-2.5-pro",
]

const MODEL_LABELS: Map<string, string> = {
    // LiteLLM proxy (UIF)
    "UIF/deepseek-v4-pro[1m]": "DeepSeek V4 Pro 1M (UIF)",
    "UIF/deepseek-v4-flash": "DeepSeek V4 Flash (UIF)",
    "UIF/GLM-5.2": "GLM-5.2 (UIF)",
    "UIF/GLM-5.3": "GLM-5.3 (UIF)",
    "UIF/GLM-5-Turbo": "GLM-5 Turbo (UIF)",
    "UIF/GLM-4.7": "GLM-4.7 (UIF)",
    "UIF/GLM-5.3-Flash": "GLM-5.3 Flash (UIF)",
    "UIF/openrouter/free": "OpenRouter Free (UIF)",
    // Direct
    "deepseek-v4-flash": "DeepSeek V4 Flash",
    "deepseek-v4-pro": "DeepSeek V4 Pro",
    "glm-4": "GLM-4",
    "glm-5.2": "GLM-5.2",
    "glm-5.3": "GLM-5.3",
    // OpenRouter: fast/cheap
    "openrouter/deepseek-v4-flash": "⚡ DeepSeek V4 Flash (via OpenRouter)",
    "openrouter/gemini-2.5-flash": "⚡ Gemini Flash (via OpenRouter)",
    "openrouter/claude-haiku-4.5": "⚡ Claude Haiku (via OpenRouter)",
    "openrouter/gpt-4.1-mini": "⚡ GPT Mini (via OpenRouter)",
    // OpenRouter: smart/powerful
    "openrouter/deepseek-v4-pro": "DeepSeek V4 Pro (via OpenRouter)",
    "openrouter/gpt-4o": "GPT (via OpenRouter)",
    "openrouter/gpt-4.1": "GPT (via OpenRouter)",
    "openrouter/claude-sonnet-4": "Claude Sonnet (via OpenRouter)",
    "openrouter/claude-opus-4": "Claude Opus (via OpenRouter)",
    "openrouter/gemini-2.5-pro": "Gemini Pro (via OpenRouter)",
    // Vision models
    "glm-4.6v": "GLM-4.6V",
    "glm-4.6v-flashx": "GLM-4.6V FlashX",
    "UIF/deepseek-v4-flash-vision-exp": "DeepSeek V4 Flash Vision (UIF)",
    // Image gen models
    "cogview-3-flash": "CogView-3 Flash",
    "openrouter/gemini-2.5-flash-image": "Gemini Flash Image (via OpenRouter)",
    "openrouter/gpt-image-1": "GPT Image (via OpenRouter)",
    "openrouter/seedream-4.5": "Seedream 4.5 (via OpenRouter)",
    "yandex-art": "YandexART",
}

// Default selections for fast/smart model
const DEFAULT_FAST_MODEL = "UIF/deepseek-v4-flash"
const DEFAULT_SMART_MODEL = "UIF/deepseek-v4-pro[1m]"

export function getAvailableModels(): string[] {
    return ALL_MODELS
}

export function getDefaultFastModel(): string {
    return DEFAULT_FAST_MODEL
}

export function getDefaultSmartModel(): string {
    return DEFAULT_SMART_MODEL
}

export function getModelLabel(model: string): string {
    const label = MODEL_LABELS.get(model)
    if (label !== undefined) return label
    return model
}

// ---- Provider registry ----------------------------------------------------
// The provider decides the LLM endpoint (see getLlmEndpointForProvider), the
// model selection does NOT — keep both visible in settings to avoid confusion.

export const PROVIDERS: string[] = ["litellm", "deepseek", "glm", "openrouter", "custom"]

const PROVIDER_LABELS: Map<string, string> = {
    "litellm": "LiteLLM Proxy (UIF)",
    "deepseek": "DeepSeek",
    "glm": "GLM (Zhipu)",
    "openrouter": "OpenRouter",
    "custom": "Custom (OpenAI-compatible)",
}

export function getAvailableProviders(): string[] {
    return PROVIDERS
}

export function getProviderLabel(provider: string): string {
    const label = PROVIDER_LABELS.get(provider)
    return label !== undefined ? label : provider
}

// ---- Per-provider text model filtering ------------------------------------
// The provider decides the endpoint, so only models valid for the current
// provider are offered in the settings dropdown. Vision/image-gen models are
// NOT filtered — their routing is determined by the model prefix itself.
// NOTE: "UIF/" prefix = routed through the LiteLLM proxy. This convention is
// shared with smarty/src/smarty/plugins/vision/index.ts (isLiteLLMModel) —
// keep both in sync.

export function getModelsForProvider(provider: string): string[] {
    if (provider === 'litellm') {
        return ALL_MODELS.filter((m: string): boolean => m.startsWith('UIF/'))
    }
    if (provider === 'openrouter') {
        return ALL_MODELS.filter((m: string): boolean => m.startsWith('openrouter/'))
    }
    if (provider === 'glm') {
        return ALL_MODELS.filter((m: string): boolean => m.startsWith('glm-'))
    }
    if (provider === 'deepseek') {
        return ALL_MODELS.filter((m: string): boolean => m.startsWith('deepseek-'))
    }
    // Custom OpenAI-compatible servers (llama.cpp, vLLM, Ollama) serve arbitrary
    // model names — no preset list; the user enters them as free text.
    if (provider === 'custom') {
        return []
    }
    return ALL_MODELS
}

export function isModelValidForProvider(model: string, provider: string): boolean {
    // Prefix pre-check mirrors getModelsForProvider's filter without allocating
    // a filtered array per membership test (settings-screen only).
    if (provider === 'litellm') return model.startsWith('UIF/') && ALL_MODELS.includes(model)
    if (provider === 'openrouter') return model.startsWith('openrouter/') && ALL_MODELS.includes(model)
    if (provider === 'glm') return model.startsWith('glm-') && ALL_MODELS.includes(model)
    if (provider === 'deepseek') return model.startsWith('deepseek-') && ALL_MODELS.includes(model)
    if (provider === 'custom') return model.length > 0
    return ALL_MODELS.includes(model)
}

export function getDefaultFastModelForProvider(provider: string): string {
    if (provider === 'openrouter') return "openrouter/deepseek-v4-flash"
    if (provider === 'glm') return "glm-4"
    if (provider === 'deepseek') return "deepseek-v4-flash"
    if (provider === 'custom') return ""
    return DEFAULT_FAST_MODEL
}

export function getDefaultSmartModelForProvider(provider: string): string {
    if (provider === 'openrouter') return "openrouter/deepseek-v4-pro"
    if (provider === 'glm') return "glm-5.3"
    if (provider === 'deepseek') return "deepseek-v4-pro"
    if (provider === 'custom') return ""
    return DEFAULT_SMART_MODEL
}

/**
 * Get the model name for a given LLM provider.
 * If an explicit modelOverride is provided and non-empty, it takes precedence.
 * Otherwise returns the default model (fast variant) for that provider.
 *
 * @param provider The LLM provider name (e.g., "glm", "deepseek", "chatgpt")
 * @param modelOverride Optional explicit model name from user selection
 * @returns The model name to use
 */
/**
 * Map internal model IDs to OpenRouter model paths.
 * Uses ~latest aliases where available so models auto-follow new releases.
 */
const OPENROUTER_MODEL_MAP: Map<string, string> = {
    // Fast / cheap
    "deepseek-v4-flash": "deepseek/deepseek-v4-flash",
    "gemini-2.5-flash": "~google/gemini-flash-latest",
    "claude-haiku-4.5": "~anthropic/claude-haiku-latest",
    "gpt-4.1-mini": "~openai/gpt-mini-latest",
    // Smart / powerful
    "deepseek-v4-pro": "deepseek/deepseek-v4-pro",
    "gpt-4o": "~openai/gpt-latest",
    "gpt-4.1": "~openai/gpt-latest",
    "claude-sonnet-4": "~anthropic/claude-sonnet-latest",
    "claude-opus-4": "~anthropic/claude-opus-latest",
    "gemini-2.5-pro": "~google/gemini-pro-latest",
}

/**
 * Map bare model names to LiteLLM proxy models (UIF team).
 * The proxy denies models without the UIF/ prefix (403 team_model_access_denied),
 * so legacy stored selections from other providers are mapped here.
 */
const LITELLM_MODEL_MAP: Map<string, string> = {
    "deepseek-v4-flash": "UIF/deepseek-v4-flash",
    "deepseek-v4-pro": "UIF/deepseek-v4-pro[1m]",
    "glm-5.2": "UIF/GLM-5.2",
    "glm-5.3": "UIF/GLM-5.3",
}

export function getLlmModelForProvider(provider: string, modelOverride?: string): string {
    if (modelOverride !== undefined && modelOverride.length > 0) {
        // For openrouter, strip the "openrouter/" prefix and look up the actual model path
        if (provider === "openrouter") {
            const key = modelOverride.startsWith("openrouter/")
                ? modelOverride.substring("openrouter/".length)
                : modelOverride
            const mapped = OPENROUTER_MODEL_MAP.get(key)
            if (mapped !== undefined) return mapped
            // If no mapping, pass through (user may have entered a custom model)
            return modelOverride
        }
        if (provider === "litellm") {
            const mapped = LITELLM_MODEL_MAP.get(modelOverride)
            if (mapped !== undefined) return mapped
        }
        return modelOverride
    }
    // Default: fast variant per provider
    if (provider === "glm") {
        return "glm-5.2"
    } else if (provider === "litellm") {
        return "UIF/deepseek-v4-flash"
    } else if (provider === "chatgpt") {
        return "gpt-4o"
    } else if (provider === "openrouter") {
        return OPENROUTER_MODEL_MAP.get("deepseek-v4-flash")!
    } else if (provider === "groq") {
        return "llama-3.3-70b-versatile"
    } else if (provider === "yandex") {
        return "yandexgpt"
    }
    return "deepseek-v4-flash"
}

// Base origin of the internal LiteLLM proxy (UIF team); endpoint paths
// (/v1/chat/completions, /v1/messages) are derived from it. Keep in sync with
// arktsx/chat/scripts/push_storage.mjs and smarty/src/smarty/plugins/vision/index.ts.
const LITELLM_PROXY_BASE = "https://llm-proxy.nn.bz-openlab.ru:10443"

/**
 * Get the default API endpoint for a given LLM provider.
 * This is used across the codebase to ensure consistent endpoint selection.
 *
 * @param provider The LLM provider name (e.g., "glm", "deepseek", "chatgpt")
 * @returns The default API endpoint for that provider
 */
export function getLlmEndpointForProvider(provider: string): string {
    if (provider === "glm") {
        return "https://open.bigmodel.cn/api/paas/v4/chat/completions"
    } else if (provider === "litellm") {
        return LITELLM_PROXY_BASE + "/v1/chat/completions"
    } else if (provider === "chatgpt") {
        return "https://api.openai.com/v1/chat/completions"
    } else if (provider === "openrouter") {
        return "https://openrouter.ai/api/v1/chat/completions"
    } else if (provider === "groq") {
        return "https://api.groq.com/openai/v1/chat/completions"
    } else if (provider === "yandex") {
        return "https://llm.api.cloud.yandex.net/foundationModels/v1/completion"
    } else if (provider === "custom") {
        // No default endpoint — the caller must supply the user-configured URL.
        return ""
    }
    // Default for deepseek and unknown providers
    return "https://api.deepseek.com/v1/chat/completions"
}

// ---- Vision model registry ----
// Separate from text models — only models with vision/image-analysis capability.

const VISION_MODELS: string[] = [
    "UIF/deepseek-v4-flash-vision-exp",
    "glm-4.6v",
    "glm-4.6v-flashx",
    "openrouter/gpt-4o",
    "openrouter/claude-sonnet-4",
    "openrouter/gemini-2.5-flash",
    "openrouter/gemini-2.5-pro",
]

const DEFAULT_VISION_MODEL = "UIF/deepseek-v4-flash-vision-exp"

export function getAvailableVisionModels(): string[] {
    return VISION_MODELS
}

export function getDefaultVisionModel(): string {
    return DEFAULT_VISION_MODEL
}

// ---- Image generation model registry ----
// Separate from text and vision models — only models with image-generation capability.

const IMAGEGEN_MODELS: string[] = [
    "cogview-3-flash",
    "openrouter/gemini-2.5-flash-image",
    "openrouter/gpt-image-1",
    "openrouter/seedream-4.5",
    "yandex-art",
]

const DEFAULT_IMAGEGEN_MODEL = "cogview-3-flash"

export function getAvailableImageGenModels(): string[] {
    return IMAGEGEN_MODELS
}

export function getDefaultImageGenModel(): string {
    return DEFAULT_IMAGEGEN_MODEL
}

// ---- Text-to-speech model registry ----

const TTS_MODELS: string[] = [
    "glm-4-voice",
    "openai/gpt-4o-mini-tts",
    "openai/tts-1",
    "yandex-tts",
]

const DEFAULT_TTS_MODEL = "glm-4-voice"

export function getAvailableTtsModels(): string[] {
    return TTS_MODELS
}

export function getDefaultTtsModel(): string {
    return DEFAULT_TTS_MODEL
}

// ---- Video generation model registry ----
// Endpoints and models are TO VERIFY — no confirmed upstream URLs yet.

const VIDEO_MODELS: string[] = [
    "openai/sora-2",
    "glm/cogvideox",
]

const DEFAULT_VIDEO_MODEL = "openai/sora-2"

export function getAvailableVideoModels(): string[] {
    return VIDEO_MODELS
}

export function getDefaultVideoModel(): string {
    return DEFAULT_VIDEO_MODEL
}

// ---- Per-capability endpoint + model resolvers ----
// Return "" for providers without media support (e.g. DeepSeek).

export function getImageGenEndpointForProvider(provider: string, _modelOverride?: string): string {
    if (provider === "glm") {
        return "https://open.bigmodel.cn/api/paas/v4/images/generations"
    } else if (provider === "chatgpt") {
        return "https://api.openai.com/v1/images/generations"
    } else if (provider === "openrouter") {
        // TO VERIFY
        return "https://openrouter.ai/api/v1/images/generations"
    } else if (provider === "yandex") {
        return "https://llm.api.cloud.yandex.net/foundationModels/v1/imageGenerationAsync"
    }
    return ""
}

export function getImageGenModelForProvider(provider: string, modelOverride?: string): string {
    if (modelOverride !== undefined && modelOverride.length > 0) {
        return modelOverride
    }
    if (provider === "glm") {
        return "cogview-3-flash"
    } else if (provider === "chatgpt") {
        return "gpt-image-1"
    } else if (provider === "openrouter") {
        return "openrouter/gpt-image-1"
    } else if (provider === "yandex") {
        return "yandex-art"
    }
    return ""
}

export function getTtsEndpointForProvider(provider: string, _modelOverride?: string): string {
    if (provider === "glm") {
        return "https://open.bigmodel.cn/api/paas/v4/chat/completions"
    } else if (provider === "chatgpt") {
        return "https://api.openai.com/v1/audio/speech"
    } else if (provider === "openrouter") {
        return "https://openrouter.ai/api/v1/audio/speech"
    } else if (provider === "groq") {
        return "https://api.groq.com/openai/v1/audio/speech"
    } else if (provider === "yandex") {
        return "https://tts.api.cloud.yandex.net/speech/v1/tts:synthesize"
    }
    return ""
}

export function getTtsModelForProvider(provider: string, modelOverride?: string): string {
    if (modelOverride !== undefined && modelOverride.length > 0) {
        return modelOverride
    }
    if (provider === "glm") {
        return "glm-4-voice"
    } else if (provider === "chatgpt") {
        return "openai/tts-1"
    } else if (provider === "openrouter") {
        return "openai/tts-1"
    } else if (provider === "groq") {
        return "playai/tts"
    }
    return ""
}

export function getVideoEndpointForProvider(provider: string, _modelOverride?: string): string {
    if (provider === "chatgpt") {
        // TO VERIFY
        return "https://api.openai.com/v1/videos/generations"
    } else if (provider === "glm") {
        // TO VERIFY
        return "https://open.bigmodel.cn/api/paas/v4/videos/generations"
    }
    return ""
}

export function getVideoModelForProvider(provider: string, modelOverride?: string): string {
    if (modelOverride !== undefined && modelOverride.length > 0) {
        return modelOverride
    }
    if (provider === "chatgpt") {
        return "openai/sora-2"
    } else if (provider === "glm") {
        return "glm/cogvideox"
    }
    return ""
}

export function getAsrEndpointForProvider(provider: string, _modelOverride?: string): string {
    if (provider === "chatgpt") {
        return "https://api.openai.com/v1/audio/transcriptions"
    } else if (provider === "groq") {
        return "https://api.groq.com/openai/v1/audio/transcriptions"
    } else if (provider === "yandex") {
        return "https://stt.api.cloud.yandex.net/speech/v1/stt:recognize"
    }
    return ""
}

export function getAsrModelForProvider(provider: string, modelOverride?: string): string {
    if (modelOverride !== undefined && modelOverride.length > 0) {
        return modelOverride
    }
    if (provider === "chatgpt") {
        return "whisper-1"
    } else if (provider === "groq") {
        return "whisper-large-v3-turbo"
    }
    return ""
}
