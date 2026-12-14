/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { Process } from 'arktsx.io'
import { MutableState } from 'arkui.incremental.runtime'
import { PaletteModel, PersistentStorage } from 'arktsx.ui'
import type { RequestOptions } from 'arktsx.a2ui'
import { ResponseMode } from "arktsx.a2ui"
import { getLlmModelForProvider, getDefaultFastModel, getDefaultSmartModel, getDefaultVisionModel, getDefaultImageGenModel } from 'arktsx.llm'

const DEFAULT_API_URL = "https://api.deepseek.com/v1/chat/completions"

// Check if running in playground/STF mode (API key must be hidden from users)
export function isPlaygroundMode(): boolean {
    const process = Process.current()
    const stfProxy = process.getEnv("STF_PROXY")
    return stfProxy.length > 0
}

// Resolve the env API key for a specific provider. Keys are provider-scoped
// (e.g. the shared LiteLLM team key must never be sent to api.deepseek.com),
// so resolution always goes through the selected provider.
function getEnvKeyForProvider(provider: string): string | undefined {
    let name = "API_KEY"
    if (provider === "litellm") {
        name = "LITELLM_API_KEY"
    } else if (provider === "deepseek") {
        name = "DEEPSEEK_API_KEY"
    } else if (provider === "glm") {
        name = "GLM_API_KEY"
    } else if (provider === "openrouter") {
        name = "OPENROUTER_API_KEY"
    }
    const key = Process.current().getEnv(name)
    return key.length > 0 ? key : undefined
}

// Generic fallback key (second chance after the provider-specific one)
function getGenericEnvKey(): string | undefined {
    const key = Process.current().getEnv("API_KEY")
    return key.length > 0 ? key : undefined
}

// Derive the default provider from which API key env var is present.
// Mirrors the precedence in arktsx/chat/scripts/push_storage.mjs so local
// defaults and OHOS-pushed storage agree.
function getDefaultProviderFromEnvironment(): string {
    if (getEnvKeyForProvider("litellm") !== undefined) return "litellm"
    if (getEnvKeyForProvider("glm") !== undefined) return "glm"
    if (getEnvKeyForProvider("openrouter") !== undefined) return "openrouter"
    if (getEnvKeyForProvider("deepseek") !== undefined) return "deepseek"
    return "litellm"
}

// Reactive state for API URL
export function apiUrlState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("apiUrl", DEFAULT_API_URL)
}

// Reactive state for the smart-pair API URL (custom provider only).
// Empty means "reuse the fast endpoint" — see createClientFromConfig in main.ets.
export function smartApiUrlState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("smartApiUrl", "")
}

// Reactive state for API key (can be undefined)
export function apiKeyState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("apiKey", () => {
        if (isPlaygroundMode()) {
            // in playground mode: show empty in UI, user can optionally enter their own key
            return 'sk-no-key'
        }
        // Provider-aware default: never default to a key that belongs to a
        // different provider (e.g. the LiteLLM team key when provider=deepseek).
        const provider = providerState(storage).value
        return getEnvKeyForProvider(provider) ?? getGenericEnvKey() ?? 'sk-no-key'
    })
}

// Get the effective API key for LLM calls.
// In playground mode: uses provider-specific env var key unless user has provided their own.
// In local mode: uses the stored state value directly.
export function getEffectiveApiKey(storage: PersistentStorage): string {
    const stateKey = apiKeyState(storage).value
    // If user provided their own key (not the placeholder), use it
    if (stateKey.length > 0 && stateKey !== "sk-no-key") {
        return stateKey
    }
    // Otherwise, try provider-specific env var (server-provided key in playground mode)
    if (isPlaygroundMode()) {
        const envKey = getEnvKeyForProvider(providerState(storage).value)
        if (envKey !== undefined) return envKey
        const genericKey = getGenericEnvKey()
        if (genericKey !== undefined) return genericKey
    }
    return stateKey
}

// Reactive state for provider
export function providerState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("provider", () => getDefaultProviderFromEnvironment())
}

// Reactive state for fast model selection (used for direct LLM calls).
export function fastModelState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("fastModel", getDefaultFastModel())
}

// Reactive state for smart model selection (used by smarty for complex tasks).
export function smartModelState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("smartModel", getDefaultSmartModel())
}

// Reactive state for vision model selection (for image analysis via GLM or OpenRouter).
export function visionModelState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("visionModel", getDefaultVisionModel())
}

// Reactive state for image generation model selection (for image gen via GLM or OpenRouter).
export function imageGenModelState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("imageGenModel", getDefaultImageGenModel())
}

// Endpoint overrides for the non-text variants. Empty means "no override": the
// server picks the endpoint the selected model implies (see the smarty vision /
// imggen resolvers), which is what every install did before these keys existed.
// A non-empty value is sent to smarty with the session config and, for the
// text variants, used directly as the request URL.
export function visionApiUrlState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("visionApiUrl", "")
}

export function imageGenApiUrlState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("imageGenApiUrl", "")
}

// Reactive state for A2UI mode
export function isA2UIState(storage: PersistentStorage): MutableState<boolean> {
    return storage.getState<boolean>("isA2UI", true)
}

// Reactive state for SMARTY proxy mode
export function useSmartyState(storage: PersistentStorage): MutableState<boolean> {
    return storage.getState<boolean>("useSmarty", true)
}

// Reactive state for streaming UI mode (TabChatStream vs TabChat)
export function useStreamingUIState(storage: PersistentStorage): MutableState<boolean> {
    return storage.getState<boolean>("useStreamingUI", true)
}

// Reactive state for SMARTY server proxy (backward compat storage key "mcpProxy")
export function mcpProxyState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("mcpProxy", Process.current().getEnv("SMARTY_PROXY"))
}

// Reactive state for Grasp/UI-control server (separate from SMARTY)
export function graspProxyState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("graspProxy", Process.current().getEnv("GRASP_PROXY"))
}

// Reactive state for debug mode (show traffic copy buttons)
export function debugModeState(storage: PersistentStorage): MutableState<boolean> {
    return storage.getState<boolean>("debugMode", false)
}

// Reactive state for simplified status display (running/done/error instead of verbose tool logs)
export function simplifiedStatusState(storage: PersistentStorage): MutableState<boolean> {
    return storage.getState<boolean>("simplifiedStatus", false)
}

export function formFactorState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("formFactor", "phone")
}

// Reactive state for Vision API key (separate from main LLM key)
export function visionKeyState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("glmVisionKey", "")
}

// Reactive state for Image Generation API key (separate from vision)
export function glmImageGenKeyState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("glmImageGenKey", "")
}

// --- Palette model (theme) selection ---
// The chat theme is derived from a primary colour plus a palette model; the
// model is chosen here and stored by its enum member name so the QR round-trip
// and the stored JSON stay readable. The three arrays are aligned by index.

/** The palette models offered in Settings, in the enum's declaration order. */
export const PALETTE_MODELS: PaletteModel[] = [
    PaletteModel.M3TonalSpot, PaletteModel.M3Vibrant, PaletteModel.M3Expressive,
    PaletteModel.Neutral, PaletteModel.Monochrome,
    PaletteModel.Oklch, PaletteModel.Leonardo, PaletteModel.Fluent,
    PaletteModel.Apple, PaletteModel.Spectrum, PaletteModel.MaterialKolor,
]

/** Display labels for [PALETTE_MODELS]. */
export const PALETTE_MODEL_LABELS: string[] = [
    'M3 Tonal Spot', 'M3 Vibrant', 'M3 Expressive', 'Neutral', 'Monochrome',
    'OKLCH', 'Leonardo', 'Fluent', 'Apple', 'Spectrum', 'MaterialKolor',
]

/** Stable storage keys for [PALETTE_MODELS] (their enum member names). */
export const PALETTE_MODEL_NAMES: string[] = [
    'M3TonalSpot', 'M3Vibrant', 'M3Expressive', 'Neutral', 'Monochrome',
    'Oklch', 'Leonardo', 'Fluent', 'Apple', 'Spectrum', 'MaterialKolor',
]

/** The display label for a stored model name (falls back to the name itself). */
export function paletteModelLabel(name: string): string {
    const index = PALETTE_MODEL_NAMES.indexOf(name)
    return index < 0 ? name : PALETTE_MODEL_LABELS[index]
}

/** Resolves a stored model name back to a [PaletteModel], defaulting to M3TonalSpot. */
export function paletteModelFromName(name: string): PaletteModel {
    const index = PALETTE_MODEL_NAMES.indexOf(name)
    return index < 0 ? PaletteModel.M3TonalSpot : PALETTE_MODELS[index]
}

// Reactive state for the selected palette model, stored by name.
export function paletteModelState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("paletteModel", "M3TonalSpot")
}

// --- Deixis (user personality) state ---
export function deixisNameState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisName", "")
}
export function deixisLocationState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisLocation", "")
}
export function deixisCountryState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisCountry", "")
}
export function deixisGenderState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisGender", "")
}
export function deixisAgeRangeState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisAgeRange", "")
}
export function deixisOccupationState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisOccupation", "")
}
export function deixisLanguageState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisLanguage", "")
}
export function deixisInterestsState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisInterests", "")
}
export function deixisEmailState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisEmail", "")
}
export function deixisWechatState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisWechat", "")
}
export function deixisPhoneState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisPhone", "")
}
export function deixisAspectRatioState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisAspectRatio", "")
}
// User vision quality, 1..10 (10 = normal vision, 1 = near-blind). Default normal.
export function deixisVisionState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>("deixisVision", "10")
}

/**
 * Kill-switch for per-surface theme generation in chat responses.
 * Default OFF — while the feature is being debugged, behavior is unchanged
 * (no generated surface theme). Flipped on, each response surface gets a theme
 * generated by themegen from the user's message + profile.
 * Propagated to the server via getDeixisContext() → pluginState['deixis'].surfaceThemeGen.
 */
export function surfaceThemeGenEnabledState(storage: PersistentStorage): MutableState<boolean> {
    return storage.getState<boolean>("surfaceThemeGenEnabled", false)
}

// Settings QR code marker prefix
export const SETTINGS_QR_PREFIX: string = "arkui3-settings:"

export function isSettingsQr(text: string): boolean {
    return text.startsWith(SETTINGS_QR_PREFIX)
}

export function applySettingsJson(storage: PersistentStorage, text: string): boolean {
    if (!text.startsWith(SETTINGS_QR_PREFIX)) return false
    const jsonStr = text.substring(SETTINGS_QR_PREFIX.length)
    let element: jsonx.JsonElement
    try {
        element = JSON.parseJsonElement(jsonStr)
    } catch (_e) {
        console.log(`[Settings] Failed to parse settings QR (length ${jsonStr.length})`)
        return false
    }
    return applySettingsElement(storage, element) > 0
}

/**
 * Apply a settings object (the same keys the settings QR carries) to storage.
 * Shared by the QR scanner and the grasp handler, so a live push and a scanned
 * code cannot drift apart. Returns how many settings were applied.
 */
export function applySettingsElement(storage: PersistentStorage, element: jsonx.JsonElement): int {
    if (element.jsonType !== jsonx.JsonType.JsonObject) return 0
    let applied: int = 0

    let e: jsonx.JsonElement | undefined = undefined

    e = element.tryGetElement("apiKey")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        apiKeyState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("provider")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        providerState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("fastModel")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        fastModelState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("smartModel")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        smartModelState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("visionModel")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        visionModelState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("imageGenModel")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        imageGenModelState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("apiUrl")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        apiUrlState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("smartApiUrl")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        smartApiUrlState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("visionApiUrl")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        visionApiUrlState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("imageGenApiUrl")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        imageGenApiUrlState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("glmVisionKey")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        visionKeyState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("glmImageGenKey")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        glmImageGenKeyState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("mcpProxy")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        mcpProxyState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("debugMode")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString) {
        debugModeState(storage).value = e.asString() === "true"; applied++
    }
    e = element.tryGetElement("simplifiedStatus")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString) {
        simplifiedStatusState(storage).value = e.asString() === "true"; applied++
    }
    e = element.tryGetElement("darkColorScheme")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString) {
        storage.getState<boolean>("darkColorScheme", true).value = e.asString() === "true"; applied++
    }
    e = element.tryGetElement("paletteModel")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        paletteModelState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("useSmarty")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString) {
        useSmartyState(storage).value = e.asString() === "true"; applied++
    }
    e = element.tryGetElement("deixisName")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        deixisNameState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("deixisLanguage")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        deixisLanguageState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("deixisEmail")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        deixisEmailState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("deixisWechat")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        deixisWechatState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("deixisPhone")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        deixisPhoneState(storage).value = e.asString(); applied++
    }
    e = element.tryGetElement("deixisVision")
    if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString && e.asString().length > 0) {
        deixisVisionState(storage).value = e.asString(); applied++
    }

    console.log(`[Settings] Applied ${applied.toString()} setting(s)`)
    return applied
}

// Cache the last-sent deixis context to avoid sending unchanged values on every message.
let lastSentDeixisContext: string | undefined = undefined

export function getDeixisContext(storage: PersistentStorage): string {
    const obj: Record<string, string> = {}
    const name = deixisNameState(storage).value
    if (name.length > 0) obj["name"] = name
    const location = deixisLocationState(storage).value
    if (location.length > 0) obj["location"] = location
    const country = deixisCountryState(storage).value
    if (country.length > 0) obj["country"] = country
    const gender = deixisGenderState(storage).value
    if (gender.length > 0) obj["gender"] = gender
    const ageRange = deixisAgeRangeState(storage).value
    if (ageRange.length > 0) obj["ageRange"] = ageRange
    const occupation = deixisOccupationState(storage).value
    if (occupation.length > 0) obj["occupation"] = occupation
    const language = deixisLanguageState(storage).value
    if (language.length > 0) obj["language"] = language
    const interests = deixisInterestsState(storage).value
    if (interests.length > 0) obj["interests"] = interests
    const email = deixisEmailState(storage).value
    if (email.length > 0) obj["email"] = email
    const wechat = deixisWechatState(storage).value
    if (wechat.length > 0) obj["wechat"] = wechat
    const phone = deixisPhoneState(storage).value
    if (phone.length > 0) obj["phone"] = phone
    const theme = storage.get<boolean>("darkColorScheme", true) ? "dark" : "light"
    obj["theme"] = theme
    const aspectRatio = deixisAspectRatioState(storage).value
    if (aspectRatio.length > 0) obj["aspectRatio"] = aspectRatio
    // Per-surface theme generation kill-switch (propagated to the server).
    obj["surfaceThemeGen"] = surfaceThemeGenEnabledState(storage).value ? "true" : "false"
    const vision = deixisVisionState(storage).value
    if (vision.length > 0) obj["vision"] = vision
    // Per-variant endpoint overrides ride the deixis context (not the init
    // message) because this closure is evaluated per request: a change reaches
    // the live session without a reconnect, and the server refreshes the
    // daemon's env when a deixis update arrives. Empty = no override, and is
    // omitted entirely: every emitted field becomes a "User changes: …" line in
    // the model's chat history.
    const visionApiUrl = visionApiUrlState(storage).value
    if (visionApiUrl.length > 0) obj["visionEndpoint"] = visionApiUrl
    const imageGenApiUrl = imageGenApiUrlState(storage).value
    if (imageGenApiUrl.length > 0) obj["imageGenEndpoint"] = imageGenApiUrl
    const visionModel = visionModelState(storage).value
    if (visionModel.length > 0) obj["visionModel"] = visionModel
    const imageGenModel = imageGenModelState(storage).value
    if (imageGenModel.length > 0) obj["imageGenModel"] = imageGenModel
    if (obj.size === 0) {
        lastSentDeixisContext = undefined
        return ""
    }
    const result = JSON.stringify(obj)
    lastSentDeixisContext = result
    return result
}

// Get effective SMARTY proxy: storage setting first, then environment variable
export function getEffectiveSmartyProxy(storage: PersistentStorage): string | undefined {
    const storedProxy = mcpProxyState(storage).value
    if (storedProxy.length > 0) {
        return storedProxy
    }
    const process = Process.current()
    const envProxy = process.getEnv("SMARTY_PROXY")
    if (envProxy.length > 0) {
        return envProxy
    }
    return undefined
}

function redactProxyKey(proxy: string): string {
    const atIdx = proxy.indexOf("@")
    if (atIdx < 0) return proxy
    const colonIdx = proxy.indexOf(":")
    if (colonIdx < 0 || colonIdx > atIdx) return proxy
    return proxy.substring(0, colonIdx + 1) + "****" + proxy.substring(atIdx)
}

// Initialize migration on first import
// TODO: Re-enable migration when we have a memo context
// migrateFromLegacyFile()

/**
 * Build request options from storage.
 */
export function createRequestOptions(storage: PersistentStorage): RequestOptions {
    return {
        stream: true,
        respond: isA2UIState(storage).value ? ResponseMode.A2UI : ResponseMode.Text
    }
}
