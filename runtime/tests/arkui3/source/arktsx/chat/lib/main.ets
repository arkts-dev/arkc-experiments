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
import { assert } from 'debug'
import {
    Alignment,
    AmbientTheme,
    AmbientWindow,
    AnimatedVisibility,
    AppEntryLauncher,
    ApplicationContext,
    ApplicationEntry,
    applicationEntry,
    ApplicationOptions,
    AmbientContext,
    Color,
    Column,
    Component,
    Container,
    ImageByPathSVG,
    Layer,
    OnDispose,
    OnKeyDown,
    OnPointerDown,
    PersistentStorage,
    RoundedCorners,
    Row,
    OnGrasp,
    RunApplication,
    ScrollableColumn,
    Settings,
    SizePolicy,
    Text,
    UserView,
    getStfProxyEnv,
    parseGraspProxyString,
    filters,
    indents,
    shadowBlur,
    stroke,
    withTheme,
    HorizontalAlignment,
    ToastHost,
    rememberToastState,
    SvgIcons,
    ThemeBrightness,
    ThemeTriplet,
    randomSeed,
} from 'arktsx.ui'
import { FontStyle, Key, KeyboardEventType, KeyboardEvent, KeyboardModifiers, MouseEventButton, OS, Point, PointerEvent, Platform, Graphics } from "arktsx.graphics"
import {
    ArrayState,
    MutableState,
    RunEffect,
    rememberMutableState,
    RepeatByArray,
    remember,
    memoize,
} from 'arkui.incremental.runtime'
import { DeepSeekClient, DeepseekOptions, GLMClient, GLMOptions, LLMClient, getLlmEndpointForProvider, getLlmModelForProvider } from 'arktsx.llm'
import { HttpClient } from 'arktsx.http-client'
import { SmartyClient, SmartyOptions } from 'arktsx.llm'
import { apiUrlState, smartApiUrlState, providerState, fastModelState, smartModelState, useSmartyState, isA2UIState, getEffectiveSmartyProxy, debugModeState, formFactorState, getEffectiveApiKey, getDeixisContext, paletteModelState, paletteModelFromName, applySettingsElement } from './config'
import { readFileSync, ensureDirSync, DirectBuffer } from 'arktsx.io'
import { BackgroundViewArk } from './background'
import { ChatMessage, ChatMessageType } from './chat'
import { TabChatStream, ChatActionsHolder } from './ui-stream'
import { ChatSummary } from './chat-storage'
import { buildPrompt } from './prompt-builder'
import { SettingsView } from './settings'
import { Libc } from 'arktsx.libc'
import { updateSystemPrompt as a2uiUpdatePrompt, SurfaceManager, SurfaceRoot, ServerAction, A2UIParser, currentSurfaceManager, DynamicValue, DataBinding, StreamProcessor,
    A2UIThemeLight,
    A2UIThemeDark,
    recolorTheme,
} from 'arktsx.a2ui'
import { Process } from "arktsx.io"
import { registerBillboardSignage } from 'arktsx.a2ui.billboard'
import { registerAudioPlayer } from './components/audio-player'
import { registerAvatarWidget } from './components/avatar-widget'
import { registerQrWidget } from './components/qr-widget'

// The stored apiUrl applies ONLY to provider "custom" — endpoint overrides
// for known providers were deliberately rejected. For known providers a
// stored apiUrl is either a legacy default or leftover from a custom-provider
// session; returning it would hijack the provider's hardcoded endpoint
// (e.g. a llama.cpp URL stuck in storage made deepseek/litellm sessions call
// llama.cpp). Return '' and let the caller fall back to the provider default.
function apiUrlForProvider(apiUrl: string, provider: string): string {
    if (provider === 'custom') return apiUrl
    return ""
}

// Helper to create appropriate LLM client from configuration
@memo
function createClientFromConfig(
    httpClient: HttpClient,
    storage: PersistentStorage
): LLMClient {
    const apiKey = getEffectiveApiKey(storage)
    const apiUrl = apiUrlState(storage).value
    const settings = Settings()
    const provider = providerState(settings).value
    const useSmarty = useSmartyState(storage).value
    const isA2UI = isA2UIState(storage).value
    const fastModel = fastModelState(storage).value
    const smartModel = smartModelState(storage).value

    const graspProxy = getEffectiveSmartyProxy(storage)
    // If SMARTY proxy is enabled, create SmartyClient
    // @SuppressWarnings("implicit-truthiness")
    if (useSmarty && graspProxy && graspProxy.length > 0) {
        // Parse grasp proxy string (format: name@host:port)
        const graspConfig = parseGraspProxyString(graspProxy)
        // @SuppressWarnings("implicit-truthiness")
        if (!graspConfig) {
            console.error(`[SMARTY] Failed to parse grasp proxy: ${graspProxy}`)
            // Fall back to direct client
        } else {
            // Construct HTTP URL for SMARTY endpoint
            const host = graspConfig.host === 'localhost' ? '127.0.0.1' : graspConfig.host
            const authParam = graspConfig.authKey !== undefined ? `?key=${graspConfig.authKey}` : ''
            const endpoint = `http://${host}:${graspConfig.port}/smarty${authParam}`
            let smartyApiUrl = apiUrlForProvider(apiUrl, provider)
            let smartyModel = fastModel
            if (provider === 'custom') {
                // The smart pair (cloud API) drives the smarty agent; empty
                // smart fields fall back to the fast pair (local server).
                const smartUrl = smartApiUrlState(storage).value
                if (smartUrl.length > 0) {
                    smartyApiUrl = smartUrl
                }
                if (smartModel.length > 0) {
                    smartyModel = smartModel
                }
            }
            const smartyOptions = new SmartyOptions(apiKey, smartyApiUrl)
            smartyOptions.provider = provider
            smartyOptions.model = smartyModel
            smartyOptions.smartModel = smartModel
            smartyOptions.timeout = 90000
            smartyOptions.connectTimeout = 10000
            smartyOptions.smartyEndpoint = endpoint
            smartyOptions.respondMode = "a2ui"
            smartyOptions.deixisContextProvider = () => getDeixisContext(storage)

            console.error(`[SMARTY] Using SMARTY proxy at: ${endpoint}`)
            return new SmartyClient(httpClient, smartyOptions)
        }
    }

    // Otherwise, create appropriate client based on provider
    switch (provider) {
        case 'glm':
            const glmApiUrlOverride = apiUrlForProvider(apiUrl, "glm")
            const glmApiUrl = glmApiUrlOverride.length != 0 ? glmApiUrlOverride : getLlmEndpointForProvider("glm")
            const glmOptions = new GLMOptions(apiKey, glmApiUrl)
            glmOptions.model = fastModel
            glmOptions.timeout = 900000
            glmOptions.connectTimeout = 10000
            return new GLMClient(httpClient, glmOptions)

        case 'deepseek':
            const deepseekApiUrlOverride = apiUrlForProvider(apiUrl, "deepseek")
            const deepseekApiUrl = deepseekApiUrlOverride.length != 0 ? deepseekApiUrlOverride : getLlmEndpointForProvider("deepseek")
            const deepseekOptions = new DeepseekOptions(apiKey, deepseekApiUrl)
            deepseekOptions.model = fastModel
            deepseekOptions.timeout = 900000
            deepseekOptions.connectTimeout = 10000
            return new DeepSeekClient(httpClient, deepseekOptions)

        case 'openrouter':
            // OpenRouter uses OpenAI-compatible API, reuse DeepSeekClient
            const openRouterApiUrlOverride = apiUrlForProvider(apiUrl, "openrouter")
            const openRouterApiUrl = openRouterApiUrlOverride.length != 0 ? openRouterApiUrlOverride : getLlmEndpointForProvider("openrouter")
            const orOptions = new DeepseekOptions(apiKey, openRouterApiUrl)
            orOptions.model = getLlmModelForProvider("openrouter", fastModel)
            orOptions.timeout = 900000
            orOptions.connectTimeout = 10000
            return new DeepSeekClient(httpClient, orOptions)

        case 'litellm':
            // LiteLLM proxy is OpenAI-compatible; reuse DeepSeekClient
            const litellmApiUrlOverride = apiUrlForProvider(apiUrl, "litellm")
            const litellmApiUrl = litellmApiUrlOverride.length != 0 ? litellmApiUrlOverride : getLlmEndpointForProvider("litellm")
            const litellmOptions = new DeepseekOptions(apiKey, litellmApiUrl)
            litellmOptions.model = getLlmModelForProvider("litellm", fastModel)
            litellmOptions.timeout = 900000
            litellmOptions.connectTimeout = 10000
            return new DeepSeekClient(httpClient, litellmOptions)

        case 'custom':
            // Custom OpenAI-compatible endpoint (local llama.cpp, vLLM, Ollama):
            // direct mode uses the fast pair, so reuse DeepSeekClient with the
            // user-configured URL and free-form model name.
            const customApiUrlOverride = apiUrlForProvider(apiUrl, "custom")
            const customApiUrl = customApiUrlOverride.length != 0 ? customApiUrlOverride : getLlmEndpointForProvider("deepseek")
            const customOptions = new DeepseekOptions(apiKey, customApiUrl)
            customOptions.model = fastModel
            customOptions.timeout = 900000
            customOptions.connectTimeout = 10000
            return new DeepSeekClient(httpClient, customOptions)

        default:
            // fallback to deepseek for unknown providers
            const fallbackApiUrlOverride = apiUrlForProvider(apiUrl, "deepseek")
            const fallbackApiUrl = fallbackApiUrlOverride.length != 0 ? fallbackApiUrlOverride : getLlmEndpointForProvider("deepseek")
            const fallbackOptions = new DeepseekOptions(apiKey, fallbackApiUrl)
            fallbackOptions.model = fastModel
            fallbackOptions.timeout = 900000
            fallbackOptions.connectTimeout = 10000
            return new DeepSeekClient(httpClient, fallbackOptions)
    }
}


// Helper function to handle sending a message
async function handleSendMessage(
    isA2UI: boolean,
    llmClient: LLMClient,
    messages: ArrayState<ChatMessage>,
    message: string,
    surfaceManager: SurfaceManager,
    historyState: MutableState<string[]>
) {
    llmClient.resetCancellation()
    // Add to history
    if (message.length > 0) {
        const currentHistory = historyState.value
        // Avoid duplicate consecutive entries
        if (currentHistory.length === 0 || currentHistory[currentHistory.length - 1] !== message) {
            let newHistory = [...currentHistory, message]
            // Limit history size to 100 entries
            if (newHistory.length > 100) {
                newHistory = newHistory.slice(newHistory.length - 100)
            }
            historyState.value = newHistory
        }
    }
    messages.push(ChatMessage.create(ChatMessageType.Request, message))

    const last = messages.length
    messages.push(ChatMessage.create(ChatMessageType.Loading, ''))

    const surfaceId = `chat-status-${last}`
    let prompt: string
    let streamProcessor: StreamProcessor | undefined = undefined
    prompt = buildPrompt(surfaceId, message, isA2UI)
    if (isA2UI) {
        const parser = new A2UIParser()
        parser.customComponents = surfaceManager.customComponents
        streamProcessor = new StreamProcessor(surfaceManager, parser)
    }

    try {
        if (streamProcessor) {
            streamProcessor.setVisibilityCallback(() => {
                messages.set(last, messages.get(last).replaceWithUI(surfaceId, ''))
            })
        }

        const onProgress = (content: string): void => {
            if (isA2UI) {
                streamProcessor!.processChunk(content)
            } else {
                // Regular text streaming: just update the message
                messages.set(last, messages.get(last).replace(content))
            }
        }
        const response = await llmClient.sendMessage(prompt, true, onProgress)
        if (isA2UI) {
            // @SuppressWarnings("redundant-non-null-assertion")
            streamProcessor!.finalize()
            messages.set(last, messages.get(last).replaceWithUI(surfaceId, ''))
        } else {
            messages.set(last, messages.get(last).replace(ChatMessageType.Response, response))
        }
        // streamingResponse will be cleared when loading becomes false
    } catch (error) {
        // Check if error is cancellation
        if (error.message.includes('Request cancelled')) {
            // Cancellation handled by onStop callback, do nothing
            return
        }
        // @SuppressWarnings("implicit-truthiness")
        messages.push(ChatMessage.create(ChatMessageType.Error, `Error: ${error.message || 'Unknown error occurred'}`))
        console.error(`API Error: ${error.message}`)
    } finally {
    }
}

export async function handleServerAction(llmClient: LLMClient, surface: string, event: ServerAction, manager: SurfaceManager): Promise<void> {
    // Convert context map to string, handling DataBinding specially
    const contextToString = (context: Map<string, DynamicValue>): string => {
        const entries: string[] = [];
        const contextEntries = context.entries();
        for (const entry of contextEntries) {
            const key = entry[0];
            const value = entry[1];
            // Check if value is a DataBinding
            if (value instanceof DataBinding) {
                entries.push(`${key}: {'path': '${value.path}'}`);
            } else {
                entries.push(`${key}: ${value}`);
            }
        }
        return entries.length > 0 ? entries.join(', ') : 'none';
    };

    try {
        const surfaceState = manager.getSurface(surface);
        if (!surfaceState) {
            console.error(`Surface '${surface}' not found`);
            return;
        }
        const componentSummary = surfaceState.getComponentSummary();
        const dataModelSummary = surfaceState.getDataModelSummary();
        const contextStr = contextToString(event.context);
        const prompt = a2uiUpdatePrompt
            .replace(new RegExp('{surfaceId}', 'g'), surface)
            .replace(new RegExp('{currentComponents}', 'g'), componentSummary)
            .replace(new RegExp('{currentDataModel}', 'g'), dataModelSummary)
            .replace(new RegExp('{serverActionName}', 'g'), event.name)
            .replace(new RegExp('{serverActionContext}', 'g'), contextStr);
        const response = await llmClient.sendMessage(prompt, false);
        const commands = new A2UIParser().processStream(response);
        if (commands) {
            manager.updateWithCommands(commands);
        } else {
            console.error('[handleServerAction] Failed to parse LLM response, response was:', response);
        }
    } catch (error) {
        // @SuppressWarnings("implicit-truthiness")
        console.error(`Error handling server action: ${error.message || 'Unknown error'}`);
    }
}

@memo
export function connectSurfaceCreationToMessages(messages: ArrayState<ChatMessage>, holder?: ChatActionsHolder): void {
    const surfaceMngr = currentSurfaceManager()
    const toastState = rememberToastState()
    if (holder !== undefined) {
        // @SuppressWarnings("redundant-non-null-assertion")
        holder!.toastState = toastState
    }
    // Keyed on the manager: callers sit in memo bodies that re-run on every
    // settings-panel animation frame (they read `offset`), and registering
    // rebuilds every descriptor. RunEffect runs the callback when the manager
    // identity changes, not on each re-evaluation.
    RunEffect(surfaceMngr, (mgr: SurfaceManager) => {
        // Register custom A2UI components
        registerAudioPlayer(mgr.customComponents)
        registerAvatarWidget(mgr.customComponents)
        registerQrWidget(mgr.customComponents)
        // Billboard/Signage components (Tersel decks rendered in chat): signage
        // only, standard registry only — chat keeps its own Column/Row, whose
        // justify/weight the billboard ones would drop.
        registerBillboardSignage(mgr)

        mgr.onSurfaceCreated = (surfaceId: string) => {
            console.log(`[onSurfaceCreated] surfaceId=${surfaceId}`)

            // Assign to first message waiting for any surface
            for (let i = messages.length - 1; i >= 0; i--) {
                let message = messages.get(i);
                if (message.ui && (message.surfaceId == "")) {
                    console.log(`[onSurfaceCreated] Block1: assigning surfaceId=${surfaceId} to message[${i}] (no surfaceId)`)
                    messages.set(i, message.replaceWithUI(surfaceId, message.text))
                    return
                }
            }

            // Plugin surfaces (e.g., tool-*, weather-*, avatar-*) — add to most recent message with a surface
            if (!surfaceId.startsWith('chat-status-')) {
                for (let i = messages.length - 1; i >= 0; i--) {
                    let message = messages.get(i);
                    // @SuppressWarnings("implicit-truthiness")
                    if (message.ui && message.surfaceId) {
                        if (!message.orderedSurfaceIds.includes(surfaceId)) {
                            const updated = message.replace(message.type, message.text)
                            updated.orderedSurfaceIds = [...message.orderedSurfaceIds, surfaceId]
                            messages.set(i, updated)
                            console.log(`[onSurfaceCreated] Block2: added plugin surfaceId=${surfaceId} to message[${i}], orderedSurfaceIds=[${updated.orderedSurfaceIds.join(',')}]`)
                        }
                        return
                    }
                }
                console.log(`[onSurfaceCreated] Block2: no message found with surfaceId for plugin surfaceId=${surfaceId}`)
            }
        }

        // Toast for did-you-know facts (geometry tool)
        // @SuppressWarnings("constant-condition")
        if (toastState !== undefined) {
            mgr.onSurfaceUpdated = (surfaceId: string) => {
                if (surfaceId === 'did-you-know') {
                    const surface = mgr.getSurface(surfaceId)
                    if (surface !== undefined) {
                        const bodyDef = surface.getById('dk-body')
                        if (bodyDef !== undefined && bodyDef.props.rawJson !== undefined) {
                            const textElem = bodyDef.props.rawJson!.tryGetElement('text')
                            if (textElem !== undefined && textElem.jsonType === jsonx.JsonType.JsonString) {
                                const factText = textElem.asString()
                                if (factText.length > 0) {
                                    toastState.show(factText, 5000)
                                }
                            }
                        }
                    }
                }
            }
        }
    })
}

class FrameSize {
    readonly width: int
    readonly height: int

    constructor(width: int, height: int) {
        this.width = width
        this.height = height
    }
}

class FormFactor {
    static readonly PHONE: string = 'phone'
    static readonly FOLDABLE: string = 'foldable'
    static readonly TABLET: string = 'tablet'

    static size(ff: string): FrameSize {
        if (ff === FormFactor.TABLET) return new FrameSize(1500, 1000)
        if (ff === FormFactor.FOLDABLE) return new FrameSize(870, 950)
        return Platform.os == OS.MacOS ? new FrameSize(400, 800) : new FrameSize(440, 950)
    }

    static dividerX(ff: string): number {
        if (ff === FormFactor.FOLDABLE) return FormFactor.size(ff).width / 2
        return 0
    }
}


@memo
function FormFactorIcon(formFactor: string) {
    if (formFactor === FormFactor.PHONE) {
        ImageByPathSVG('M100 21C113.255 21 124 31.7452 124 45V129L123.992 129.619C123.664 142.588 113.048 153 100 153H74L73.3809 152.992C60.6179 152.669 50.331 142.382 50.0078 129.619L50 129V45C50 31.9522 60.4122 21.3362 73.3809 21.0078L74 21H100ZM74 37C69.5817 37 66 40.5817 66 45V129C66 133.418 69.5817 137 74 137H100C104.418 137 108 133.418 108 129V45C108 40.5817 104.418 37 100 37H74ZM92 43C96.4183 43 100 46.5817 100 51C100 55.4183 96.4183 59 92 59H82C77.5817 59 74 55.4183 74 51C74 46.5817 77.5817 43 82 43H92Z', {
            foreground: AmbientTheme().colors.foreground.level2,
            width: 12,
            height: 12,
        })
    } else if (formFactor === FormFactor.TABLET) {
        ImageByPathSVG('M150.619 21.0078C163.588 21.3362 174 31.9522 174 45V129L173.992 129.619C173.664 142.588 163.048 153 150 153H24C10.9522 153 0.336212 142.588 0.0078125 129.619L0 129V45C3.80542e-07 31.9522 10.4122 21.3362 23.3809 21.0078L24 21H150L150.619 21.0078ZM24 37C19.5817 37 16 40.5817 16 45V129C16 133.418 19.5817 137 24 137H150C154.418 137 158 133.418 158 129V45C158 40.5817 154.418 37 150 37H24ZM87 43C91.4183 43 95 46.5817 95 51C95 55.4183 91.4183 59 87 59C82.5817 59 79 55.4183 79 51C79 46.5817 82.5817 43 87 43Z', {
            foreground: AmbientTheme().colors.foreground.level2,
            width: 16,
            height: 16,
        })
    } else {
        // Foldable: two tall phone halves with center gap
        ImageByPathSVG('M133 21C146.255 21 157 31.7452 157 45V129L156.992 129.619C156.669 142.382 146.382 152.669 133.619 152.992L133 153H41L40.3809 152.992C27.6179 152.669 17.331 142.382 17.0078 129.619L17 129V45C17 31.7452 27.7452 21 41 21H133ZM41 37C36.5817 37 33 40.5817 33 45V129C33 133.418 36.5817 137 41 137H79C79 132.582 82.5817 129 87 129C91.4183 129 95 132.582 95 137H133C137.418 137 141 133.418 141 129V45C141 40.5817 137.418 37 133 37H95C95 41.4183 91.4183 45 87 45C82.5817 45 79 41.4183 79 37H41ZM127 43C131.418 43 135 46.5817 135 51C135 55.4183 131.418 59 127 59C122.582 59 119 55.4183 119 51C119 46.5817 122.582 43 127 43Z', {
            foreground: AmbientTheme().colors.foreground.level2,
            width: 12,
            height: 12,
        })
    }
}

@memo
function FormFactorButton(formFactor: string, activeFormFactor: string, onSelect: (event: PointerEvent) => void) {
    Container({
        color: activeFormFactor === formFactor
            ? AmbientTheme().colors.base.primary.withAlpha(60)
            : Color.Transparent,
        width: 30,
        height: 30,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        onClick: onSelect,
    }) {
        FormFactorIcon(formFactor)
    }
}

function pad2(n: number): string {
    return n < 10 ? `0${n}` : `${n}`
}

function formatDate(timestamp: number): string {
    const s = new Date(timestamp.toLong()).toString()
    const gmtIdx = s.indexOf(" GMT")
    return gmtIdx >= 0 ? s.substring(0, gmtIdx) : s
}

@memo
function ClearChatDialog(chatActionsHolder: ChatActionsHolder, showState: MutableState<boolean>) {
    AnimatedVisibility(showState.value, {
        clippable: true,
        animateHeight: true,
        disposeOnHide: true,
        slide: Alignment.CenterTop,
    }) {
        Container({
            color: Color.Black.withAlpha(80),
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
            corners: RoundedCorners.dp(34),
            onClick: () => { showState.value = false },
        }) {
            ClearChatDialogBody(chatActionsHolder, showState)
        }
    }
}

@memo
function ClearChatDialogBody(chatActionsHolder: ChatActionsHolder, showState: MutableState<boolean>) {
    Container({
        color: AmbientTheme().colors.background.surface,
        width: 280,
        heightPolicy: SizePolicy.Wrapped,
        corners: RoundedCorners.dp(18),
        padding: indents(12),
    }) {
        ClearChatDialogContent(chatActionsHolder, showState)
    }
}

@memo
function ClearChatDialogContent(chatActionsHolder: ChatActionsHolder, showState: MutableState<boolean>) {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 6,
        color: Color.Transparent,
    }) {
        Text('Clear Chat', {
            fontSize: 13,
            fontStyle: FontStyle.BOLD,
            color: AmbientTheme().colors.foreground.level1,
        })
        Text('Clear current conversation?', {
            fontSize: 11,
            color: AmbientTheme().colors.foreground.level2,
            padding: indents(0, 0, 0, 10),
        })
        if (chatActionsHolder.lastError.value.length > 0) {
            Text(chatActionsHolder.lastError.value, {
                fontSize: 11,
                color: AmbientTheme().colors.base.error,
                padding: indents(5, 0, 0, 10),
            })
        }
        ClearChatDialogButtons(chatActionsHolder, showState)
    }
}

@memo
function ClearChatDialogButtons(chatActionsHolder: ChatActionsHolder, showState: MutableState<boolean>) {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 8,
        color: Color.Transparent,
    }) {
        // Save button
        DialogButton('Save', AmbientTheme().colors.base.primary, AmbientTheme().colors.foreground.button, (event: PointerEvent) => {
            const filename = chatActionsHolder.save?.()
            // @SuppressWarnings("implicit-truthiness")
            if (filename && filename.length > 0) {
                chatActionsHolder.lastError.value = ""
                console.log(`[Chat] Saved: ${filename}`)
                showState.value = false
            } else {
                chatActionsHolder.lastError.value = "Failed to save chat. Check storage permissions."
            }
            event.consume()
        })
        // Save & Clear button
        DialogButton('Save & Clear', AmbientTheme().colors.state.press, AmbientTheme().colors.foreground.button, (event: PointerEvent) => {
            const filename = chatActionsHolder.save?.()
            // @SuppressWarnings("implicit-truthiness")
            if (filename && filename.length > 0) {
                chatActionsHolder.lastError.value = ""
                console.log(`[Chat] Saved before clear: ${filename}`)
                if (chatActionsHolder.clearChat !== undefined) {
                    chatActionsHolder.clearChat!()
                }
                showState.value = false
            } else {
                chatActionsHolder.lastError.value = "Failed to save chat. Clear aborted."
            }
            event.consume()
        })
        // Clear button
        DialogButton('Clear', AmbientTheme().colors.base.error, AmbientTheme().colors.foreground.button, (event: PointerEvent) => {
            if (chatActionsHolder.clearChat !== undefined) {
                chatActionsHolder.clearChat!()
            }
            showState.value = false
            event.consume()
        })
        // Cancel button
        DialogButton('Cancel', AmbientTheme().colors.foreground.level4, AmbientTheme().colors.foreground.button, (event: PointerEvent) => {
            showState.value = false
            event.consume()
        })
    }
}

@memo
function DialogButton(label: string, bgColor: Color, fgColor: Color, onClick: (event: PointerEvent) => void): void {
    Container({
        color: bgColor,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Fixed,
        height: 36,
        corners: RoundedCorners.dp(12),
        alignment: Alignment.Center,
        onClick: onClick,
    }) {
        Text(label, {
            fontSize: 13,
            color: fgColor,
            horizontalAlignment: HorizontalAlignment.Center,
        })
    }
}
@memo
function ChatHistoryItem(chat: ChatSummary, chatActionsHolder: ChatActionsHolder, showState: MutableState<boolean>, refreshKey: MutableState<int>) {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 12,
        contentAlignment: Alignment.StartCenter,
        padding: indents(10),
        corners: RoundedCorners.dp(8),
        color: AmbientTheme().colors.base.disable,
        onClick: (event: PointerEvent) => {
            chatActionsHolder.load !== undefined ? chatActionsHolder.load!(chat.filename) : undefined
            showState.value = false
            event.consume()
        },
    }) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 2,
            color: Color.Transparent,
        }) {
            Text(`${formatDate(chat.timestamp)}:  ${chat.messageCount} messages`, {
                fontSize: 12,
                foreground: AmbientTheme().colors.foreground.level2,
            })
            if (chat.firstQuery.length > 0) {
                Text(chat.firstQuery, {
                    fontSize: 13,
                    foreground: AmbientTheme().colors.foreground.level1,
                    oneline: true,
                })
            }
        }
        Container({
            width: 28,
            height: 28,
            color: AmbientTheme().colors.background.surface,
            corners: RoundedCorners.Circle,
            onClick: (event: PointerEvent) => {
                if (chatActionsHolder.deleteChat !== undefined) {
                    chatActionsHolder.deleteChat!(chat.filename)
                    refreshKey.value = refreshKey.value + 1
                }
                event.consume()
            },
        }) {
            ImageByPathSVG(SvgIcons.Delete, {
                foreground: AmbientTheme().colors.foreground.level2,
                width: 10,
                height: 10,
            })
        }
    }
}

@memo
function ChatHistoryList(chatActionsHolder: ChatActionsHolder, showState: MutableState<boolean>) {
    const refreshKey = rememberMutableState(0)
    const _ = refreshKey.value
    const chats = chatActionsHolder.listChats !== undefined ? chatActionsHolder.listChats!() : new Array<ChatSummary>()
    if (chats.length === 0) {
        Text('No saved chats', {
            fontSize: 13,
            color: AmbientTheme().colors.foreground.level3,
            padding: indents(4, 12),
        })
    }
    RepeatByArray<ChatSummary>(
        chats,
        (chat: ChatSummary): int => chat.filename.length,
        (chat: ChatSummary) => {
            ChatHistoryItem(chat, chatActionsHolder, showState, refreshKey)
        }
    )
}

@memo
function ChatHistoryPanel(chatActionsHolder: ChatActionsHolder, showState: MutableState<boolean>) {
    AnimatedVisibility(showState.value, {
        clippable: true,
        animateHeight: true,
        disposeOnHide: true,
        slide: Alignment.CenterTop,
    }) {
        Container({
            color: Color.Black.withAlpha(80),
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            corners: RoundedCorners.dp(34),
            alignment: Alignment.Center,
            onClick: () => { showState.value = false },
        }) {
            Container({
                color: AmbientTheme().colors.background.surface,
                width: 380,
                heightPolicy: SizePolicy.Wrapped,
                minHeight: 48,
                corners: RoundedCorners.dp(18),
                padding: indents(12, 16, 12, 12),
            }) {
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Fixed,
                    height: 400,
                    contentGap: 6,
                    color: Color.Transparent,
                }) {
                    Text('Chat History', {
                        fontSize: 13,
                        fontStyle: FontStyle.BOLD,
                        color: AmbientTheme().colors.foreground.level1,
                        padding: indents(6, 0),
                    })
                    ScrollableColumn({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        contentGap: 4,
                        color: Color.Transparent,
                    }) {
                        ChatHistoryList(chatActionsHolder, showState)
                    }
                }
            }
        }
    }
}

@memo
function PowerButton() {
    const application = AmbientContext()
    Container({
        color: AmbientTheme().colors.background.surface,
        width: 42,
        height: 42,
        alignment: Alignment.StartCenter,
        corners: RoundedCorners.Circle,
        stroke: stroke(1, AmbientTheme().colors.foreground.level4),
        shadow: shadowBlur(Point.create(0f, 0f), 4, Color.Black.withAlpha(20)),
        onClick: () => { application.requestExit() },
    }) {
        ImageByPathSVG(SvgIcons.Power, {
            foreground: AmbientTheme().colors.base.error,
            width: 16,
            height: 16,
        })
    }
}

// Foldable divider drawn in the middle of the screen as an overlay layer
@memo
function FoldableDivider() {
    Layer({}) {
        // The vertical fold line is commented out (not erased) — it imitated the
        // dual-mobile fold seam; requested to drop it.
        // Component({
        //     color: AmbientTheme().colors.foreground.level1.withAlpha(40),
        //     width: 4,
        //     heightPolicy: SizePolicy.Stretched,
        //     x: FormFactor.dividerX(FormFactor.FOLDABLE),
        // })
    }
}


/**
 * The seed the app's theme is derived from — a hue drawn at random on each start.
 *
 * Only a hue is needed. The derivation reads the seed's hue and takes chroma and
 * tone from the selected model, so the seed's own saturation and lightness are
 * discarded; a "seed colour" is really just a hue. What it must have is a hue at
 * all — a grey has none, and the two colour spaces involved invent different ones
 * for it, which would make every role in the palette arbitrary. Building the
 * carrier at full saturation is what guarantees that for any hue drawn — which
 * is exactly what `randomSeed()` hands back, so there is nothing left to check.
 *
 * Evaluated once at module load, so the app's colour is stable for a session and
 * new on the next launch.
 */
// The seed is drawn once for the session, so the app's colour is stable across
// a light/dark flip and new on the next launch. Drawing it inside the memo below
// would re-roll the brand colour every time the preference changed.
const CHAT_THEME_SEED: Color = randomSeed()

// GUI Chat Application Component
@memo
function ChatApplication(context: ApplicationContext) {
    const storage = context.getPersistentStorage()
    const dark = storage.getState<boolean>('darkColorScheme', false)
    const paletteModel = paletteModelState(storage)
    const showSettings = rememberMutableState(false)
    const showChatHistory = rememberMutableState(false)
    const showClearDialog = rememberMutableState(false)
    const chatActionsLastError = rememberMutableState<string>("")
    const chatActionsHolder = remember(() => new ChatActionsHolder(chatActionsLastError))
    // Create dependency on debug mode to trigger re-render when it changes
    const debugMode = debugModeState(storage)

    const httpClient = context.getHttpClient()
    const window = AmbientWindow()
    const activeFormFactor = formFactorState(storage)

    const llmClient = createClientFromConfig(httpClient, storage)

    OnDispose(() => { llmClient.shutdown() })

    // Grasp programmability: `grasp json <device> '{...}'` (and
    // scripts/push-llm-config.sh) applies settings to a RUNNING app — the same
    // key vocabulary the settings QR carries, so the two cannot drift.
    // `storage` is captured here, at build time: the handler runs from the
    // socket's message loop, outside any build scope, where Settings() /
    // AmbientContext() would throw (see OnGrasp in the framework).
    OnGrasp((data: jsonx.JsonElement): jsonx.JsonElement | undefined => {
        const applied = applySettingsElement(storage, data)
        console.log(`[Grasp] applied ${applied.toString()} setting(s)`)
        const response = new jsonx.JsonElement()
        response.setElement("applied", jsonx.JsonElement.createInteger(applied))
        response.setElement("ok", jsonx.JsonElement.createBoolean(applied > 0))
        return response
    })

    // The app's theme is the a2ui theme it already used, with the palette
    // derived from CHAT_THEME_SEED. Nothing else is new: the type scale, shapes
    // and spacing come from the base theme, because none of them is a function of
    // a primary colour -- deriving them too would swap the app's typography along
    // with its colours.
    //
    // One theme for the whole app: the chrome reads it through AmbientTheme() and
    // the a2ui surfaces inherit it as their ambient scope, so the two cannot drift
    // apart. `memoize` rather than `remember` -- the palette is a few thousand
    // colour solves, and it should be rebuilt when the light/dark preference
    // changes and not otherwise.
    const appTheme = memoize(() => recolorTheme(
        dark.value ? A2UIThemeDark : A2UIThemeLight,
        new ThemeTriplet(
            CHAT_THEME_SEED,
            dark.value ? ThemeBrightness.Dark : ThemeBrightness.Light,
            paletteModelFromName(paletteModel.value)).palette()))

    withTheme(appTheme) {
        // todo: currently provides better soft kbd experience on ohos
        Graphics.setClearColor(AmbientTheme().colors.background.primary.value)
        BackgroundViewArk()
        // Device frame with rounded corners and border
        Container({
            color: AmbientTheme().colors.background.primary,
            corners: Platform.isMobile() ? undefined : RoundedCorners.dp(36),
            stroke: Platform.isMobile() ? undefined : stroke(6, Color.Black),
            // shadow: shadowBlur(Point.create(0f, 4f), 20, Color.Black.withAlpha(60)), // Off-window shadow not working :(
            alignment: Alignment.CenterTop,
            clippable: true,
        }) {
            // Ctrl+Q to exit
            OnKeyDown((event: KeyboardEvent) => {
                if (event.type === KeyboardEventType.Down &&
                    event.key === Key.Q &&
                    event.modifiers.has(KeyboardModifiers.Control)) {
                    Libc.exit(0)
                }
            })

            const offset = rememberMutableState<number>(0)
            TabChatStream(llmClient, storage, debugMode.value, offset.value, chatActionsHolder)
            if (chatActionsHolder.toastState !== undefined) {
                ToastHost(chatActionsHolder.toastState!)
            }
            Layer({}) {
                ChatHistoryPanel(chatActionsHolder, showChatHistory)
                ClearChatDialog(chatActionsHolder, showClearDialog)
            }
            SettingsView(storage, showSettings.value, (progress: number) => {
                offset.value = 50 * progress
            })

            // Foldable divider
            if (activeFormFactor.value === FormFactor.FOLDABLE) {
                FoldableDivider()
            }

            Container({
                color: AmbientTheme().colors.background.primary,
                height: Platform.os == OS.Android || Platform.os == OS.IOS ? 106 : 76,
                alignment: Alignment.CenterTop,
                filters: filters().blur(5).glass()
            }) {
                // Add a box receiving move events to prevent cursor shape
                // change when clicked to header buttons
                Container({
                    backgroundColor: Color.Transparent,
                    sizePolicy: SizePolicy.Stretched,
                }) {
                    // Enable native window move on the entire header (only left mouse button)
                    OnPointerDown((event: PointerEvent) => {
                        // @SuppressWarnings("implicit-truthiness")
                        if (window && event.button === MouseEventButton.ButtonLeft) {
                            window.startInteractiveMove()
                        }
                    })
                }

                Container({
                    backgroundColor: Color.Transparent,
                    sizePolicy: SizePolicy.Stretched,
                    padding: indents(22, 12, 22, 12),
                }) {
                    Row({
                        contentGap: 8,
                        contentAlignment: Alignment.StartBottom,
                        heightPolicy: SizePolicy.Wrapped,
                    }) {
                        // Set and back icons
                        Container({
                            color: AmbientTheme().colors.background.surface,
                            width: 42,
                            height: 42,
                            alignment: Alignment.StartCenter,
                            corners: RoundedCorners.Circle,
                            stroke: stroke(1, AmbientTheme().colors.foreground.level4),
                            shadow: shadowBlur(Point.create(0f, 0f), 4, Color.Black.withAlpha(20)),
                            onClick: () => { showSettings.value = !showSettings.value },
                        }) {
                            if (showSettings.value) {
                                ImageByPathSVG('M9.29289 0.292893C9.68342 -0.0976311 10.3164 -0.0976311 10.707 0.292893C11.0975 0.683417 11.0975 1.31643 10.707 1.70696L2.41399 9.99992L10.707 18.2929C11.0975 18.6834 11.0975 19.3164 10.707 19.707C10.3164 20.0975 9.68342 20.0975 9.29289 19.707L0.292893 10.707C-0.0976311 10.3164 -0.0976311 9.68342 0.292893 9.29289L9.29289 0.292893Z', {
                                    foreground: AmbientTheme().colors.foreground.level1,
                                    width: 14,
                                    height: 14,
                                })
                            } else {
                                ImageByPathSVG('M8 50C12.4183 50 16 53.5817 16 58C16 62.4183 12.4183 66 8 66C3.58172 66 0 62.4183 0 58C0 53.5817 3.58172 50 8 50ZM58 50C62.4183 50 66 53.5817 66 58C66 62.4183 62.4183 66 58 66C53.5817 66 50 62.4183 50 58C50 53.5817 53.5817 50 58 50ZM8 0C12.4183 0 16 3.58172 16 8C16 12.4183 12.4183 16 8 16C3.58172 16 0 12.4183 0 8C0 3.58172 3.58172 0 8 0ZM58 0C62.4183 0 66 3.58172 66 8C66 12.4183 62.4183 16 58 16C53.5817 16 50 12.4183 50 8C50 3.58172 53.5817 0 58 0Z', {
                                    foreground: AmbientTheme().colors.foreground.level1,
                                    width: 14,
                                    height: 14,
                                })
                            }
                        }
                        Text('Harmony', {
                            oneline: true,
                            fontSize: 18,
                            alignment: Alignment.StartCenter,
                            fontStyle: FontStyle.BOLD,
                            color: AmbientTheme().colors.foreground.level1
                        })
                        Row({
                            contentGap: 8,
                            contentAlignment: Alignment.EndCenter,
                            heightPolicy: SizePolicy.Wrapped,
                        }) {
                            // Phone/Tablet/Fold button
                            if (Platform.isDesktop()) {
                                Row({
                                    contentAlignment: Alignment.EndCenter,
                                    widthPolicy: SizePolicy.Wrapped,
                                    height: 30,
                                    contentGap: 4,
                                    alignment: Alignment.Center,
                                    corners: RoundedCorners.Circle,
                                    color: AmbientTheme().colors.foreground.level4.withAlpha(16)
                                }) {
                                    FormFactorButton(FormFactor.PHONE, activeFormFactor.value, () => {
                                        activeFormFactor.value = FormFactor.PHONE
                                        const size = FormFactor.size(FormFactor.PHONE)
                                        window.resizeFrame(size.width, size.height)
                                    })
                                    FormFactorButton(FormFactor.FOLDABLE, activeFormFactor.value, () => {
                                        activeFormFactor.value = FormFactor.FOLDABLE
                                        const size = FormFactor.size(FormFactor.FOLDABLE)
                                        window.resizeFrame(size.width, size.height)
                                    })
                                    FormFactorButton(FormFactor.TABLET, activeFormFactor.value, () => {
                                        activeFormFactor.value = FormFactor.TABLET
                                        const size = FormFactor.size(FormFactor.TABLET)
                                        window.resizeFrame(size.width, size.height)
                                    })
                                }
                            }
                            // Save/clear and History button
                            Row({
                                contentAlignment: Alignment.EndCenter,
                                widthPolicy: SizePolicy.Wrapped,
                                height: 30,
                                alignment: Alignment.Center,
                                contentGap: 4,
                                corners: RoundedCorners.Circle,
                                color: AmbientTheme().colors.foreground.level4.withAlpha(16)
                            }) {
                                Container({
                                    color: showClearDialog.value
                                        ? AmbientTheme().colors.base.primary.withAlpha(60)
                                        : Color.Transparent,
                                    width: 30,
                                    height: 30,
                                    alignment: Alignment.Center,
                                    corners: RoundedCorners.Circle,
                                    onClick: () => { showClearDialog.value = !showClearDialog.value },
                                }) {
                                    ImageByPathSVG(SvgIcons.Save, {
                                        foreground: AmbientTheme().colors.foreground.level2,
                                        width: 12,
                                        height: 12,
                                    })
                                }
                                Container({
                                    color: showChatHistory.value
                                        ? AmbientTheme().colors.base.primary.withAlpha(60)
                                        : Color.Transparent,
                                    width: 30,
                                    height: 30,
                                    alignment: Alignment.Center,
                                    corners: RoundedCorners.Circle,
                                    onClick: () => { showChatHistory.value = !showChatHistory.value },
                                }) {
                                    ImageByPathSVG(SvgIcons.Load, {
                                        foreground: AmbientTheme().colors.foreground.level2,
                                        width: 14,
                                        height: 14,
                                    })
                                }
                            }
                            if (!Platform.isMobile()) PowerButton()
                        }
                    }
                }
            }
        }
    }
}

function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS") == "1" ? true : false
}

// Get stored form factor dimensions for launch
function getFormFactorSizeForLaunch(appName: string): FrameSize {
    const storage = PersistentStorage.createStorage(appName)
    try {
        return FormFactor.size(storage.get<string>('formFactor', FormFactor.PHONE))
    } catch (e) {
        console.log(`[getFormFactorSizeForLaunch] Could not read storage: ${e}`)
        return FormFactor.size(FormFactor.PHONE)
    } finally {
        storage.close()
    }
}

function generateChatBubbleIcon(): DirectBuffer {
    const W: int = 64
    const H: int = 64
    const buf = new DirectBuffer(W * H * 4)

    const R: int = 74
    const G: int = 144
    const B: int = 217

    for (let py: int = 0; py < H; py++) {
        for (let px: int = 0; px < W; px++) {
            // Rounded rectangle SDF: rect (8,6)-(56,46), radius 10
            const rx: int = 8, ry: int = 6, rw: int = 48, rh: int = 40, cr: int = 10
            const cx: int = Math.max(rx + cr, Math.min(px, rx + rw - cr)).toInt()
            const cy: int = Math.max(ry + cr, Math.min(py, ry + rh - cr)).toInt()
            const sdfx: double = Math.abs(px - cx) - (rw / 2 - cr)
            const sdfy: double = Math.abs(py - cy) - (rh / 2 - cr)
            const sdf: double = Math.sqrt(Math.max(sdfx, 0) * Math.max(sdfx, 0) + Math.max(sdfy, 0) * Math.max(sdfy, 0)) + Math.min(Math.max(sdfx, sdfy), 0)
            const rectAlpha: double = Math.max(0, Math.min(1, -(sdf - cr)))

            // Tail triangle: (14,46) -> (6,56) -> (22,46)
            const x0: int = 14, y0: int = 46, x1: int = 6, y1: int = 56, x2: int = 22, y2: int = 46
            const d00: double = (px - x1) * (y0 - y1) - (x0 - x1) * (py - y1)
            const d01: double = (px - x2) * (y1 - y2) - (x1 - x2) * (py - y2)
            const d02: double = (px - x0) * (y2 - y0) - (x2 - x0) * (py - y0)
            const inTriangle: boolean = (d00 >= 0 && d01 >= 0 && d02 >= 0) || (d00 <= 0 && d01 <= 0 && d02 <= 0)
            const tailAlpha: double = inTriangle ? 1.0 : 0.0

            const alpha: double = Math.max(rectAlpha, tailAlpha)

            // Three white dots (typing indicator)
            let dotAlpha: double = 0.0
            for (let d: int = 0; d < 3; d++) {
                const dotX: int = 25 + d * 7
                const ddx: double = px - dotX
                const ddy: double = py - 26
                const dotDist: double = Math.sqrt(ddx * ddx + ddy * ddy) - 3
                const da: double = Math.max(0, Math.min(1, -dotDist))
                if (da > dotAlpha) dotAlpha = da
            }

            const idx: int = ((py * W + px) * 4).toInt()
            if (dotAlpha > 0 && alpha > 0) {
                const a: int = (alpha * dotAlpha * 255).toInt()
                buf.writeInt8(idx, 255)
                buf.writeInt8(idx + 1, 255)
                buf.writeInt8(idx + 2, 255)
                buf.writeInt8(idx + 3, a)
            } else {
                buf.writeInt8(idx, R)
                buf.writeInt8(idx + 1, G)
                buf.writeInt8(idx + 2, B)
                buf.writeInt8(idx + 3, (alpha * 255).toInt())
            }
        }
    }
    return buf
}

// ArkTS entry point
export function main(): void {
    Libc.initCrashHandlers();
    const stfProxyString = getStfProxyEnv()
    console.log(`[Chat] Startup: stfProxy=${stfProxyString ?? 'none'}`)
    const initialSize = getFormFactorSizeForLaunch('Harmony Assist')
    const playgroundMode = stfProxyString !== undefined && stfProxyString.length > 0
    RunApplication(ChatApplication, {
        appTitle: 'Harmony Assist',
        frameWidth: initialSize.width,
        frameHeight: initialSize.height,
        enableDebug: true,
        headless: playgroundMode,
        undecorated: playgroundMode ? false : true,
        transparent: playgroundMode ? false : true,
        resizable: false,
        iconData: generateChatBubbleIcon(),
        iconWidth: 64,
        iconHeight: 64,
        appId: 'com.huawei.harmony-assist',
        stfUrl: playgroundMode ? stfProxyString : undefined,
        graspUrl: (app: ApplicationContext): string | undefined => {
            const storage = app.getPersistentStorage()
            const stored = storage.get<string>("graspProxy", "")
            if (stored.length > 0) {
                console.log(`[Grasp] Using stored setting: ${stored}`)
                return stored
            }
            const envProxy = Process.current().getEnv("GRASP_PROXY")
            if (envProxy.length > 0) {
                console.log(`[Grasp] Using env GRASP_PROXY: ${envProxy}`)
                return envProxy
            }
            console.log(`[Grasp] No grasp proxy configured`)
            return undefined
        },
        onInitApp: () => {
            console.log('Chat application started')
            // The screen is held by EntryAbility, on the window itself: it calls
            // setWindowKeepScreenOn(true) on window-stage create (which runs
            // before loadContent starts this app) and again on every return to
            // the foreground, releasing it on background. A second call from
            // here could only be redundant, and the DeviceInfo bridge needs the
            // real window id — it was passing a guessed 0.
        },
        onDeinitApp: () => {
            // TODO: this is workaround for some non-terminated coroutines - investigate
            Libc.exit(0)
        }
    })
}

export class ChatLauncher extends AppEntryLauncher {
    static start(width: long, height: long, userData: string): void {
        console.log(`[ChatLauncher] start: width=${width} height=${height}`)
        AppEntryLauncher.start(new ChatUserView(width, height), userData)
    }
}

export class ChatUserView extends UserView {
    private width: long
    private height: long

    constructor(width: long, height: long) {
        super()
        this.width = width
        this.height = height
    }

    getApp(): ApplicationEntry {
        return applicationEntry(ChatApplication)
    }

    getOptions(): ApplicationOptions {
        const stfProxyString = getStfProxyEnv()
        console.log(`[Chat] Startup: stfProxy=${stfProxyString ?? 'none'}`)
        const initialSize = getFormFactorSizeForLaunch('Harmony Assist')
        const playgroundMode = stfProxyString !== undefined && stfProxyString.length > 0
        const bundleName = "com.arkui3.chat"
        return {
            appTitle: "ArkUI3 Chat",
            bundleName: bundleName,
            undecorated: playgroundMode ? false : true,
            transparent: playgroundMode ? false : true,
            resizable: false,
            frameWidth: initialSize.width > 0 ? initialSize.width.toInt() : undefined,
            frameHeight: initialSize.height > 0 ? initialSize.height.toInt() : undefined,
            enableDebug: true,
            graspUrl: (app: ApplicationContext): string | undefined => {
                const storage = app.getPersistentStorage()
                const stored = storage.get<string>("graspProxy", "")
                if (stored.length > 0) {
                    console.log(`[Chat:Android] Using stored graspProxy: ${stored}`)
                    return stored
                }
                const envProxy = Process.current().getEnv("GRASP_PROXY")
                if (envProxy.length > 0) {
                    console.log(`[Chat:Android] Using env GRASP_PROXY: ${envProxy}`)
                    return envProxy
                }
                console.log(`[Chat:Android] No grasp proxy configured`)
                return undefined
            },
            headless: isHeadless(),
            onDeinitApp: () => {
                console.log('[Chat] onDeinitApp')
            }
        }
    }
}
