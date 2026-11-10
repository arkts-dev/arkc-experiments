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

import { memo } from 'arkui.incremental.runtime.annotations'
import { readFileSync } from 'arktsx.io'
import { MutableState, remember, rememberMutableState, RepeatByArray } from 'arkui.incremental.runtime'
import {
    Alignment,
    AmbientTheme,
    AnimatedVisibility,
    CheckBox,
    Color,
    Column,
    Container,
    OnDispose,
    PersistentStorage,
    ProgressListener,
    QRCode,
    Row,
    ScrollableColumn,
    Settings,
    Size,
    SizePolicy,
    Stroke,
    RoundedCorners,
    shadowBlur,
    Style,
    Text,
    TextField,
    TextStyle,
    VerticalSpace,
    indents,
    rememberTextFieldState,
    roundedCorners,
    stroke,
} from 'arktsx.ui'
import {
    Point,
    Platform,
    OS,
    FontStyle,
} from 'arktsx.graphics'
import {
    getAvailableProviders,
    getProviderLabel,
    getModelsForProvider,
    getDefaultFastModelForProvider,
    getDefaultSmartModelForProvider,
    isModelValidForProvider,
    getAvailableVisionModels,
    getAvailableImageGenModels,
    getModelLabel,
    getLlmEndpointForProvider,
} from 'arktsx.llm'
import {
    apiUrlState,
    smartApiUrlState,
    apiKeyState,
    fastModelState,
    smartModelState,
    visionModelState,
    imageGenModelState,
    visionApiUrlState,
    imageGenApiUrlState,
    mcpProxyState,
    debugModeState,
    simplifiedStatusState,
    visionKeyState,
    glmImageGenKeyState,
    graspProxyState,
    isPlaygroundMode,
    providerState,
    paletteModelState,
    paletteModelLabel,
    PALETTE_MODEL_NAMES,
    SETTINGS_QR_PREFIX,
} from './config'
import { DeixisSettingsView } from './deixis-settings'


// Stored apiUrl may be a legacy provider default (deepseek); show it in the
// custom-endpoint fields only when it is a genuinely custom URL.
function customEndpointInitial(apiUrl: string): string {
    if (apiUrl.length === 0) return ""
    for (const p of getAvailableProviders()) {
        if (apiUrl === getLlmEndpointForProvider(p)) return ""
    }
    return apiUrl
}

function inPresets(model: string, presets: string[]): boolean {
    for (const preset of presets) {
        if (preset === model) return true
    }
    return false
}

function visionModelInPresets(model: string): boolean {
    return inPresets(model, getAvailableVisionModels())
}

function imageGenModelInPresets(model: string): boolean {
    return inPresets(model, getAvailableImageGenModels())
}

/**
 * What each settings field showed when the panel opened.
 *
 * The panel is edit-tracked, not mirrored: OnDispose writes back only the fields
 * the user actually changed, compared against these. A settings push that lands
 * while the panel is open (grasp, QR) therefore survives the close, and an
 * untouched field is never rewritten — not even to "normalise" it, which is how
 * an empty endpoint field once wiped a configured apiUrl.
 */
interface SettingsSeeds {
    apiKey: string
    mcpProxy: string
    graspProxy: string
    glmVisionKey: string
    glmImageGenKey: string
    apiUrl: string
    smartApiUrl: string
    fastModel: string
    smartModel: string
    customModel: string
    customSmartModel: string
    provider: string
    visionModel: string
    imageGenModel: string
    customVisionModel: string
    customImageGenModel: string
    visionApiUrl: string
    imageGenApiUrl: string
}

@memo
export function SettingsView(storage: PersistentStorage, visible: boolean, onProgress?: ProgressListener): void {
    const dark = storage.getState<boolean>('darkColorScheme', true)
    const showDeixis = rememberMutableState(false)
    const showQrCode = rememberMutableState(false)
    AnimatedVisibility(visible, {
        slide: Alignment.StartCenter,
        disposeOnHide: true,
        clippable: true,
        alignment: Alignment.StartCenter,
        onProgress: onProgress,
    }) {
        if (showQrCode.value) {
            const qrData = buildSettingsJson(storage)
            Column({
                contentGap: 8,
                padding: indents(22, 90, 22, 14),
                color: AmbientTheme().colors.background.primary,
                onClick: () => {
                    console.log('[QR-TEST] QR view Column onClick, hiding QR')
                    showQrCode.value = false
                },
            }) {
                Container({
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Transparent,
                    onClick: () => {
                        console.log('[QR-TEST] header Container onClick (no-op)')
                    },
                }) {
                    Row({
                        contentGap: 8,
                        heightPolicy: SizePolicy.Wrapped,
                        contentAlignment: Alignment.StartCenter,
                        padding: indents(4, 0),
                        color: Color.Transparent,
                    }) {
                        Container({
                            color: AmbientTheme().colors.background.surface,
                            width: 32,
                            height: 32,
                            alignment: Alignment.Center,
                            corners: RoundedCorners.Circle,
                            stroke: stroke(1, AmbientTheme().colors.foreground.level4),
                            onClick: () => { showQrCode.value = false },
                        }) {
                            Text('<', {
                                fontSize: 16,
                                color: AmbientTheme().colors.foreground.level1,
                            })
                        }
                        Text('Settings', {
                            fontSize: 14,
                            color: AmbientTheme().colors.foreground.level2,
                        })
                    }
                }
                Container({
                    color: AmbientTheme().colors.background.surface,
                    width: 260,
                    height: 260,
                    alignment: Alignment.Center,
                    corners: roundedCorners(12),
                    padding: indents(10),
                    onClick: () => {
                        console.log('[QR-TEST] QR code Container onClick (no-op)')
                    },
                }) {
                    QRCode(
                        qrData,
                        {
                            size: new Size(240, 240),
                            backgroundColor: Color.White,
                        } as Style,
                        Color.Black,
                    )
                }
                Container({
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Transparent,
                    onClick: () => {},
                }) {
                    Text('Scan to transfer settings', {
                        fontSize: 12,
                        alignment: Alignment.Center,
                        color: AmbientTheme().colors.foreground.level3,
                    })
                }
            }
        } else if (showDeixis.value) {
            Column({
                contentGap: 8,
                padding: indents(22, 90, 22, 14),
                color: AmbientTheme().colors.background.primary,
                consumeEvents: true,
                focusable: true, // temporary fix to enable consumeEvents
            }) {
                Row({
                    contentGap: 8,
                    heightPolicy: SizePolicy.Wrapped,
                    contentAlignment: Alignment.StartCenter,
                    padding: indents(4, 0),
                    color: Color.Transparent,
                }) {
                    Container({
                        color: AmbientTheme().colors.background.surface,
                        width: 32,
                        height: 32,
                        alignment: Alignment.Center,
                        corners: RoundedCorners.Circle,
                        stroke: stroke(1, AmbientTheme().colors.foreground.level4),
                        onClick: () => { showDeixis.value = false },
                    }) {
                        Text('<', {
                            fontSize: 16,
                            color: AmbientTheme().colors.foreground.level1,
                        })
                    }
                    Text('Settings', {
                        fontSize: 14,
                        color: AmbientTheme().colors.foreground.level2,
                    })
                }
                DeixisSettingsView(storage)
            }
        } else {
            const topPadding = Platform.os == OS.Android || Platform.os == OS.IOS ? 114 : 90
            ScrollableColumn({
                contentGap: 8,
                padding: indents(22, topPadding, 22, 14),
                color: AmbientTheme().colors.background.primary,
                consumeEvents: true,
                focusable: true, // temporary fix to enable consumeEvents
            }) {
                const storage = Settings()
                const debugMode = debugModeState(storage)
                const simplifiedStatus = simplifiedStatusState(storage)
                const apiUrlRef = apiUrlState(storage)
                const smartApiUrlRef = smartApiUrlState(storage)
                const apiKeyRef = apiKeyState(storage)
                const mcpProxyRef = mcpProxyState(storage)
                const graspProxyRef = graspProxyState(storage)
                const glmVisionKeyRef = visionKeyState(storage)
                const glmImageGenKeyRef = glmImageGenKeyState(storage)
                const fastModelRef = fastModelState(storage)
                const smartModelRef = smartModelState(storage)
                const visionModelRef = visionModelState(storage)
                const imageGenModelRef = imageGenModelState(storage)
                const visionApiUrlRef = visionApiUrlState(storage)
                const imageGenApiUrlRef = imageGenApiUrlState(storage)
                const providerRef = providerState(storage)
                const provider = rememberMutableState(providerRef.value)
                const fastModel = rememberMutableState(fastModelRef.value)
                const smartModel = rememberMutableState(smartModelRef.value)
                const playground = isPlaygroundMode()
                // In playground mode: show empty field (server key is hidden, user can provide own)
                const apiKey = rememberTextFieldState(playground ? '' : (apiKeyRef.value === "sk-no-key" ? '' : apiKeyRef.value))
                const mcpProxy = rememberTextFieldState(mcpProxyRef.value)
                const graspProxy = rememberTextFieldState(graspProxyRef.value)
                const glmVisionKey = rememberTextFieldState(glmVisionKeyRef.value)
                const glmImageGenKey = rememberTextFieldState(glmImageGenKeyRef.value)
                // Per-variant endpoint overrides (empty = the provider/model default
                // the smarty resolvers pick) and free-text model names, which win
                // over the popdown selection when filled in.
                const visionApiUrlText = rememberTextFieldState(customEndpointInitial(visionApiUrlRef.value))
                const imageGenApiUrlText = rememberTextFieldState(customEndpointInitial(imageGenApiUrlRef.value))
                const customVisionModelText = rememberTextFieldState(visionModelInPresets(visionModelRef.value) ? "" : visionModelRef.value)
                const customImageGenModelText = rememberTextFieldState(imageGenModelInPresets(imageGenModelRef.value) ? "" : imageGenModelRef.value)
                // Custom provider fields (only rendered when provider === 'custom')
                const apiUrlText = rememberTextFieldState(customEndpointInitial(apiUrlRef.value))
                const smartApiUrlText = rememberTextFieldState(customEndpointInitial(smartApiUrlRef.value))
                const customModelText = rememberTextFieldState(fastModelRef.value)
                const customSmartModelText = rememberTextFieldState(smartModelRef.value)
                // Models offered for the currently selected provider (hoisted —
                // evaluated once per re-render instead of twice).
                const providerModels = getModelsForProvider(provider.value)
                // Declared here (not next to their sections) because the seeds below
                // read them and the save handler compares against them.
                const visionModel = rememberMutableState(visionModelRef.value)
                const imageGenModel = rememberMutableState(imageGenModelRef.value)

                // Captured once, on the first render, and never re-read: `remember`
                // computes its value a single time.
                //
                // This has to be a `remember`, not the bare `const seed = field.text`
                // it replaced. `TextFieldState.text` reads a `MutableState`, so
                // reading it here subscribes this whole panel to that field — and the
                // user's own keystroke then recomposes the panel, re-reading the seed
                // from the text *they just typed*. Every comparison in OnDispose then
                // found "no change" and wrote nothing, so a settings edit was
                // silently discarded. Capturing once also stops each keystroke from
                // re-running this body.
                const seeds: SettingsSeeds = remember((): SettingsSeeds => ({
                    apiKey: apiKey.text,
                    mcpProxy: mcpProxy.text,
                    graspProxy: graspProxy.text,
                    glmVisionKey: glmVisionKey.text,
                    glmImageGenKey: glmImageGenKey.text,
                    apiUrl: apiUrlText.text,
                    smartApiUrl: smartApiUrlText.text,
                    fastModel: fastModel.value,
                    smartModel: smartModel.value,
                    customModel: customModelText.text,
                    customSmartModel: customSmartModelText.text,
                    provider: provider.value,
                    visionModel: visionModel.value,
                    imageGenModel: imageGenModel.value,
                    customVisionModel: customVisionModelText.text,
                    customImageGenModel: customImageGenModelText.text,
                    visionApiUrl: visionApiUrlText.text,
                    imageGenApiUrl: imageGenApiUrlText.text,
                }))

                // The palette model the app theme is derived from.
                const paletteModel = paletteModelState(storage)

            // --- LLM Provider ---
            Text('LLM Provider', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                fontStyle: FontStyle.BOLD,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            Text(playground ? 'API Key (optional - server key pre-configured):' : 'API Key:', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            TextField(apiKey, {
                placeholderText: playground ? 'Enter your own key to override server default' : 'Enter your API key',
                placeholderTextStyle: {
                    foreground: AmbientTheme().colors.foreground.level3,
                } as TextStyle,
                corners: roundedCorners(18),
                height: 44,
                color: AmbientTheme().colors.background.surface,
                stroke: stroke(0, Color.Transparent),
            })
            VerticalSpace(8)
            Text('Provider:', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            ModelPopdown(provider, getAvailableProviders(), getProviderLabel, (m: string) => {
                // Keep models in sync: reset the text models when they are
                // not valid for the newly selected provider.
                if (!isModelValidForProvider(fastModel.value, m)) {
                    fastModel.value = getDefaultFastModelForProvider(m)
                }
                if (!isModelValidForProvider(smartModel.value, m)) {
                    smartModel.value = getDefaultSmartModelForProvider(m)
                }
            })
            VerticalSpace(16)

            if (provider.value === 'custom') {
                // Custom OpenAI-compatible endpoint: free-text endpoint/model
                // pairs instead of preset popdowns. Fast pair is used by direct
                // mode, smart pair by smarty mode (empty = reuse fast pair).
                Text('Fast endpoint', {
                    alignment: Alignment.StartCenter,
                    fontSize: 12,
                    padding: indents(14, 0),
                    color: AmbientTheme().colors.foreground.level1
                })
                TextField(apiUrlText, {
                    placeholderText: 'http://host:port/v1/chat/completions',
                    placeholderTextStyle: {
                        foreground: AmbientTheme().colors.foreground.level3,
                    } as TextStyle,
                    corners: roundedCorners(18),
                    height: 44,
                    color: AmbientTheme().colors.background.surface,
                    stroke: stroke(0, Color.Transparent),
                })
                VerticalSpace(16)
                Text('Fast model', {
                    alignment: Alignment.StartCenter,
                    fontSize: 12,
                    padding: indents(14, 0),
                    color: AmbientTheme().colors.foreground.level1
                })
                TextField(customModelText, {
                    placeholderText: 'e.g. gemma-4-E4B-it.Q4_K_M.gguf',
                    placeholderTextStyle: {
                        foreground: AmbientTheme().colors.foreground.level3,
                    } as TextStyle,
                    corners: roundedCorners(18),
                    height: 44,
                    color: AmbientTheme().colors.background.surface,
                    stroke: stroke(0, Color.Transparent),
                })
                VerticalSpace(16)
                Text('Smart endpoint (optional)', {
                    alignment: Alignment.StartCenter,
                    fontSize: 12,
                    padding: indents(14, 0),
                    color: AmbientTheme().colors.foreground.level1
                })
                TextField(smartApiUrlText, {
                    placeholderText: 'leave empty to reuse fast endpoint',
                    placeholderTextStyle: {
                        foreground: AmbientTheme().colors.foreground.level3,
                    } as TextStyle,
                    corners: roundedCorners(18),
                    height: 44,
                    color: AmbientTheme().colors.background.surface,
                    stroke: stroke(0, Color.Transparent),
                })
                VerticalSpace(16)
                Text('Smart model (optional)', {
                    alignment: Alignment.StartCenter,
                    fontSize: 12,
                    padding: indents(14, 0),
                    color: AmbientTheme().colors.foreground.level1
                })
                TextField(customSmartModelText, {
                    placeholderText: 'leave empty to reuse fast model',
                    placeholderTextStyle: {
                        foreground: AmbientTheme().colors.foreground.level3,
                    } as TextStyle,
                    corners: roundedCorners(18),
                    height: 44,
                    color: AmbientTheme().colors.background.surface,
                    stroke: stroke(0, Color.Transparent),
                })
                VerticalSpace(16)
            } else {
                // --- Fast model ---
                Text('Fast model', {
                    alignment: Alignment.StartCenter,
                    fontSize: 12,
                    padding: indents(14, 0),
                    color: AmbientTheme().colors.foreground.level1
                })
                ModelPopdown(fastModel, providerModels, getModelLabel, (_m: string) => {})
                VerticalSpace(16)

                // --- Smart model ---
                Text('Smart model', {
                    alignment: Alignment.StartCenter,
                    fontSize: 12,
                    padding: indents(14, 0),
                    color: AmbientTheme().colors.foreground.level1
                })
                ModelPopdown(smartModel, providerModels, getModelLabel, (_m: string) => {})
                VerticalSpace(16)
            }

            // --- Vision ---
            Text('Vision', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                fontStyle: FontStyle.BOLD,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            Text('API Key:', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            TextField(glmVisionKey, {
                placeholderText: 'Key for vision model (provider-specific)',
                placeholderTextStyle: {
                    foreground: AmbientTheme().colors.foreground.level3,
                } as TextStyle,
                corners: roundedCorners(18),
                height: 44,
                color: AmbientTheme().colors.background.surface,
                stroke: stroke(0, Color.Transparent),
            })
            VerticalSpace(8)
            Text('Vision model', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })

            ModelPopdown(visionModel, getAvailableVisionModels(), getModelLabel, (_m: string) => {})
            VerticalSpace(8)
            Text('Custom vision model (optional)', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            TextField(customVisionModelText, {
                placeholderText: 'overrides the model above',
                placeholderTextStyle: {
                    foreground: AmbientTheme().colors.foreground.level3,
                } as TextStyle,
                corners: roundedCorners(18),
                height: 44,
                color: AmbientTheme().colors.background.surface,
                stroke: stroke(0, Color.Transparent),
            })
            VerticalSpace(8)
            Text('Vision endpoint (optional)', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            TextField(visionApiUrlText, {
                // https and a public host, because that is what the server's
                // outbound-endpoint guard accepts (SMARTY_ALLOW_INSECURE_ENDPOINTS=1
                // is the operator-only escape hatch for a local proxy).
                placeholderText: 'full request URL, e.g. https://host/v1/chat/completions',
                placeholderTextStyle: {
                    foreground: AmbientTheme().colors.foreground.level3,
                } as TextStyle,
                corners: roundedCorners(18),
                height: 44,
                color: AmbientTheme().colors.background.surface,
                stroke: stroke(0, Color.Transparent),
            })
            VerticalSpace(16)

            // --- Image generation ---
            Text('Image generation', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                fontStyle: FontStyle.BOLD,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            Text('API Key:', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            TextField(glmImageGenKey, {
                placeholderText: 'Key for image generation (GLM CogView)',
                placeholderTextStyle: {
                    foreground: AmbientTheme().colors.foreground.level3,
                } as TextStyle,
                corners: roundedCorners(18),
                height: 44,
                color: AmbientTheme().colors.background.surface,
                stroke: stroke(0, Color.Transparent),
            })
            VerticalSpace(8)
            Text('Image generation model', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })

            ModelPopdown(imageGenModel, getAvailableImageGenModels(), getModelLabel, (_m: string) => {})
            VerticalSpace(8)
            Text('Custom image generation model (optional)', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            TextField(customImageGenModelText, {
                placeholderText: 'overrides the model above',
                placeholderTextStyle: {
                    foreground: AmbientTheme().colors.foreground.level3,
                } as TextStyle,
                corners: roundedCorners(18),
                height: 44,
                color: AmbientTheme().colors.background.surface,
                stroke: stroke(0, Color.Transparent),
            })
            VerticalSpace(8)
            Text('Image generation endpoint (optional)', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            TextField(imageGenApiUrlText, {
                placeholderText: 'base or full URL, empty = the model\'s default',
                placeholderTextStyle: {
                    foreground: AmbientTheme().colors.foreground.level3,
                } as TextStyle,
                corners: roundedCorners(18),
                height: 44,
                color: AmbientTheme().colors.background.surface,
                stroke: stroke(0, Color.Transparent),
            })
            VerticalSpace(16)

            // --- Servers ---
            Text('Servers', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                fontStyle: FontStyle.BOLD,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            Text('SMARTY server', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            TextField(mcpProxy, {
                placeholderText: 'name[:key]@host:port (e.g., myapp:secret@localhost:3000)',
                placeholderTextStyle: {
                    foreground: AmbientTheme().colors.foreground.level3,
                } as TextStyle,
                corners: roundedCorners(18),
                height: 44,
                color: AmbientTheme().colors.background.surface,
                stroke: stroke(0, Color.Transparent),
            })
            VerticalSpace(8)
            Text('Grasp server', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            TextField(graspProxy, {
                placeholderText: 'name[:key]@host:port (e.g., myapp:secret@localhost:4000)',
                placeholderTextStyle: {
                    foreground: AmbientTheme().colors.foreground.level3,
                } as TextStyle,
                corners: roundedCorners(18),
                height: 44,
                color: AmbientTheme().colors.background.surface,
                stroke: stroke(0, Color.Transparent),
            })
            VerticalSpace(16)

            // --- Mode ---
            Text('Mode', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                fontStyle: FontStyle.BOLD,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            Column({
                contentGap: 12,
                heightPolicy: SizePolicy.Wrapped,
                color: AmbientTheme().colors.background.surface,
                corners: roundedCorners(18),
                padding: indents(12, 14),
            }) {
                Row({
                    contentGap: 20,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Transparent,
                    onClick: () => { dark.value = false },
                }) {
                    CheckBox(!dark.value)
                    Text('Light', {
                        color: AmbientTheme().colors.foreground.level1
                    })
                }
                Row({
                    height: 1,
                    color: AmbientTheme().colors.base.disable,
                }) {}
                Row({
                    contentGap: 20,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Transparent,
                    onClick: () => { dark.value = true },
                }) {
                    CheckBox(dark.value)
                    Text('Dark', {
                        color: AmbientTheme().colors.foreground.level1
                    })
                }
            }
            VerticalSpace(16)

            // --- Palette ---
            Text('Palette', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                fontStyle: FontStyle.BOLD,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            ModelPopdown(paletteModel, PALETTE_MODEL_NAMES, paletteModelLabel, (_m: string) => {})
            VerticalSpace(16)

            // --- Options ---
            Text('Options', {
                alignment: Alignment.StartCenter,
                fontSize: 12,
                fontStyle: FontStyle.BOLD,
                padding: indents(14, 0),
                color: AmbientTheme().colors.foreground.level1
            })
            Column({
                contentGap: 12,
                heightPolicy: SizePolicy.Wrapped,
                color: AmbientTheme().colors.background.surface,
                corners: roundedCorners(18),
                padding: indents(12, 14),
            }) {
                Row({
                    contentGap: 20,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Transparent,
                    onClick: () => {
                        console.log('[SETTINGS] Toggling debug mode, current:', debugMode.value, 'new:', !debugMode.value)
                        debugMode.value = !debugMode.value
                    },
                }) {
                    CheckBox(debugMode.value)
                    Text('Debug mode (show traffic copy buttons)', {
                        color: AmbientTheme().colors.foreground.level1
                    })
                }
                Row({
                    contentGap: 20,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Transparent,
                    onClick: () => {
                        simplifiedStatus.value = !simplifiedStatus.value
                    },
                }) {
                    CheckBox(simplifiedStatus.value)
                    Text('Simplified status (running/done/error)', {
                        color: AmbientTheme().colors.foreground.level1
                    })
                }
                Row({
                    height: 1,
                    color: AmbientTheme().colors.base.disable,
                }) {}
                Row({
                    contentGap: 20,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Transparent,
                    onClick: () => { showDeixis.value = true },
                }) {
                    Text('Edit personalization...', {
                        color: AmbientTheme().colors.base.primary
                    })
                }
                Row({
                    height: 1,
                    color: AmbientTheme().colors.base.disable,
                }) {}
                Row({
                    contentGap: 20,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Transparent,
                    onClick: () => {
                        console.log('[QR-TEST] Export clicked, showQrCode=' + showQrCode.value)
                        showQrCode.value = true
                        console.log('[QR-TEST] After set showQrCode=' + showQrCode.value)
                    },
                }) {
                    Text('Export settings as QR code', {
                        color: AmbientTheme().colors.base.primary
                    })
                }
            }
            VerticalSpace(16)

            OnDispose(() => {
                // Commit only what the user actually edited — every field is
                // compared against the value it opened with. An untouched field is
                // never written back, so a settings push that landed while the panel
                // was open survives the close, and a value the panel merely
                // displayed differently (a normalised endpoint, an env-derived key)
                // is not "corrected" back into storage.
                if (apiKey.text !== seeds.apiKey) {
                    const key = apiKey.text.trim()
                    apiKeyRef.value = key.length === 0 ? "sk-no-key" : key
                }
                if (provider.value !== seeds.provider) providerRef.value = provider.value
                if (fastModel.value !== seeds.fastModel) fastModelRef.value = fastModel.value
                if (smartModel.value !== seeds.smartModel) smartModelRef.value = smartModel.value
                if (customModelText.text !== seeds.customModel) {
                    // A typed name wins over the popdown selection.
                    const typed = customModelText.text.trim()
                    if (typed.length > 0) fastModelRef.value = typed
                }
                if (customSmartModelText.text !== seeds.customSmartModel) {
                    const typed = customSmartModelText.text.trim()
                    if (typed.length > 0) smartModelRef.value = typed
                }
                if (apiUrlText.text !== seeds.apiUrl) apiUrlRef.value = apiUrlText.text.trim()
                if (smartApiUrlText.text !== seeds.smartApiUrl) smartApiUrlRef.value = smartApiUrlText.text.trim()
                if (mcpProxy.text !== seeds.mcpProxy) mcpProxyRef.value = mcpProxy.text.trim()
                if (graspProxy.text !== seeds.graspProxy) graspProxyRef.value = graspProxy.text.trim()
                if (glmVisionKey.text !== seeds.glmVisionKey) glmVisionKeyRef.value = glmVisionKey.text.trim()
                if (glmImageGenKey.text !== seeds.glmImageGenKey) glmImageGenKeyRef.value = glmImageGenKey.text.trim()
                if (visionModel.value !== seeds.visionModel) visionModelRef.value = visionModel.value
                if (customVisionModelText.text !== seeds.customVisionModel) {
                    const typed = customVisionModelText.text.trim()
                    if (typed.length > 0) visionModelRef.value = typed
                }
                if (imageGenModel.value !== seeds.imageGenModel) imageGenModelRef.value = imageGenModel.value
                if (customImageGenModelText.text !== seeds.customImageGenModel) {
                    const typed = customImageGenModelText.text.trim()
                    if (typed.length > 0) imageGenModelRef.value = typed
                }
                if (visionApiUrlText.text !== seeds.visionApiUrl) visionApiUrlRef.value = visionApiUrlText.text.trim()
                if (imageGenApiUrlText.text !== seeds.imageGenApiUrl) imageGenApiUrlRef.value = imageGenApiUrlText.text.trim()
            })
            VerticalSpace(16)
        }
        }
    }
}

@memo
function ModelPopdown(
    selected: MutableState<string>,
    models: string[],
    labelFn: (m: string) => string,
    onSelect: (m: string) => void,
): void {
    const expanded = rememberMutableState(false)
    Column({
        heightPolicy: SizePolicy.Wrapped,
        color: AmbientTheme().colors.background.surface,
        corners: roundedCorners(18),
        padding: indents(12, 14),
    }) {
        Row({
            contentGap: 8,
            heightPolicy: SizePolicy.Wrapped,
            color: Color.Transparent,
            onClick: () => { expanded.value = !expanded.value },
        }) {
            Text(`${labelFn(selected.value)} ▼`, {
                color: AmbientTheme().colors.foreground.level1
            })
        }
        AnimatedVisibility(expanded.value, {
            clippable: true,
            animateHeight: true,
            disposeOnHide: true,
        }) {
            Column({
                contentGap: 0,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
            }) {
                RepeatByArray<string>(
                    models,
                    (_m: string, index: int): int => index,
                    (m: string) => {
                        Row({
                            contentGap: 20,
                            heightPolicy: SizePolicy.Wrapped,
                            color: Color.Transparent,
                            padding: indents(4, 10),
                            onClick: () => {
                                selected.value = m
                                onSelect(m)
                                expanded.value = false
                            },
                        }) {
                            CheckBox(selected.value === m)
                            Text(labelFn(m), {
                                color: AmbientTheme().colors.foreground.level1
                            })
                        }
                    }
                )
            }
        }
    }
}

function buildSettingsJson(storage: PersistentStorage): string {
    const obj: Record<string, string> = {}
    const apiKey = storage.get<string>("apiKey", "")
    if (apiKey.length > 0 && apiKey !== "sk-no-key") obj["apiKey"] = apiKey
    const provider = storage.get<string>("provider", "")
    if (provider.length > 0) obj["provider"] = provider
    const fastModel = storage.get<string>("fastModel", "")
    if (fastModel.length > 0) obj["fastModel"] = fastModel
    const smartModel = storage.get<string>("smartModel", "")
    if (smartModel.length > 0) obj["smartModel"] = smartModel
    const visionModel = storage.get<string>("visionModel", "")
    if (visionModel.length > 0) obj["visionModel"] = visionModel
    const visionApiUrl = storage.get<string>("visionApiUrl", "")
    if (visionApiUrl.length > 0) obj["visionApiUrl"] = visionApiUrl
    const imageGenApiUrl = storage.get<string>("imageGenApiUrl", "")
    if (imageGenApiUrl.length > 0) obj["imageGenApiUrl"] = imageGenApiUrl
    const imageGenModel = storage.get<string>("imageGenModel", "")
    if (imageGenModel.length > 0) obj["imageGenModel"] = imageGenModel
    const apiUrl = storage.get<string>("apiUrl", "")
    if (apiUrl.length > 0) obj["apiUrl"] = apiUrl
    const smartApiUrl = storage.get<string>("smartApiUrl", "")
    if (smartApiUrl.length > 0) obj["smartApiUrl"] = smartApiUrl
    const glmVisionKey = storage.get<string>("glmVisionKey", "")
    if (glmVisionKey.length > 0) obj["glmVisionKey"] = glmVisionKey
    const glmImageGenKey = storage.get<string>("glmImageGenKey", "")
    if (glmImageGenKey.length > 0) obj["glmImageGenKey"] = glmImageGenKey
    const mcpProxy = storage.get<string>("mcpProxy", "")
    if (mcpProxy.length > 0) obj["mcpProxy"] = mcpProxy
    const debugMode = storage.get<boolean>("debugMode", false)
    if (debugMode) obj["debugMode"] = "true"
    const simplifiedStatus = storage.get<boolean>("simplifiedStatus", false)
    if (simplifiedStatus) obj["simplifiedStatus"] = "true"
    const darkColorScheme = storage.get<boolean>("darkColorScheme", true)
    obj["darkColorScheme"] = darkColorScheme ? "true" : "false"
    const paletteModel = storage.get<string>("paletteModel", "")
    if (paletteModel.length > 0) obj["paletteModel"] = paletteModel
    const deixisName = storage.get<string>("deixisName", "")
    if (deixisName.length > 0) obj["deixisName"] = deixisName
    const deixisEmail = storage.get<string>("deixisEmail", "")
    if (deixisEmail.length > 0) obj["deixisEmail"] = deixisEmail
    const deixisWechat = storage.get<string>("deixisWechat", "")
    if (deixisWechat.length > 0) obj["deixisWechat"] = deixisWechat
    const deixisPhone = storage.get<string>("deixisPhone", "")
    if (deixisPhone.length > 0) obj["deixisPhone"] = deixisPhone
    const deixisVision = storage.get<string>("deixisVision", "10")
    obj["deixisVision"] = deixisVision
    return SETTINGS_QR_PREFIX + JSON.stringify(obj)
}
