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

import { memo, memo_skip } from 'arkui.incremental.runtime.annotations'
import {
    ArrayState,
    rememberArrayState,
    rememberMutableState,
    remember,
    scheduleCallback,
    MutableState,
} from 'arkui.incremental.runtime'
import { memoizeDisposable } from './util'
import { LLMClient, SmartyOptions, getLlmModelForProvider, getLlmEndpointForProvider } from 'arktsx.llm'
import { Reader, Writer, InteractiveStream, InteractiveStreamFactory, InteractiveStreamPipe, JsonAccumulatingReader, MonitoringJsonReader, readFileBinarySync, base64EncodeBuffer, writeBufferToFile, ensureDirSync, Dispatcher, Process, DirectBuffer } from 'arktsx.io'
import { recordWav, CaptureStream, WavEncoder } from 'arktsx.audio-client'
import { putImagePainter, cacheImagePainterFromFile } from './chat'
import { ChatStorage, ChatSummary } from './chat-storage'
import { AmbientTheme, Button, ButtonViewType, ButtonShapeType,
    ButtonSizeType, TextStyle, PersistentStorage, Container,
    indents, filters, SizePolicy, RoundedCorners,
    Color, Alignment, stroke, rememberTextFieldState, TextField,
    rememberReader, AmbientContext, AmbientWindow, Shadow, shadowBlur, shadow,
    parseGraspProxyString, GraspConfig,
    OnDispose,
    OnResize, ComponentBoundsChangedEvent, Layer, OrderType, WindowContext,
    ToastState,
} from 'arktsx.ui'
import { HttpClient } from 'arktsx.http-client'
import { Dir, Libc } from 'arktsx.libc'
import { StreamedApp, ServerAction, SmartyInteractiveStream, SurfaceReaderScope, SurfaceRoot, SurfaceManager, createSurfaceActionCallbackFromWriter, type LLMConfig, type RequestOptions, type DynamicValue } from 'arktsx.a2ui'
import { isA2UIState, useSmartyState, createRequestOptions, simplifiedStatusState, visionKeyState, glmImageGenKeyState, getDeixisContext, getEffectiveSmartyProxy, deixisLocationState, deixisAspectRatioState, isSettingsQr, applySettingsJson } from './config'
import { Chat, ChatMessage, ChatMessageType } from './chat'
import { CameraPreviewState, CameraView, detectPaymentCode, redactQrForLog, PaymentCodeType, classifyQrCode, isQrScan, QR_SCAN_PREFIX } from './camera-view'
import { Image as SkiaImage, Data, EncodedImageFormat } from 'arktsx.graphics'
import { getCameraDevices } from 'arktsx.camera'
import { buildPrompt } from './prompt-builder'
import { InteractiveStreamAdapter, MonitoringInteractiveStream, StatusSurfaceRouter } from './interactive-stream'
import { HttpBinaryFetcher, ImagePainter, makeSkoalaImagePainter, getStorageDirectory } from 'arktsx.ui'
import { VoiceRecorder, RecorderState, VoiceRecordingResult } from './voice-recorder'
import { PerformanceTracker } from './performance-tracker'
import { PerformanceOverlay } from './performance-overlay'
import { Surface, connectReaderToSurfaceManager, currentSurfaceManager } from 'arktsx.a2ui'
import { connectSurfaceCreationToMessages, handleServerAction } from "./main"

class NullJsonWriter implements Writer<jsonx.JsonElement> {
    async write(element: jsonx.JsonElement): Promise<int> {
        return 0
    }
    close(): void {}
}

/**
 * Reader wrapper that triggers a visual flash when data is read.
 * Used to provide visual feedback during A2UI streaming.
 */

class LLMFactory implements InteractiveStreamFactory {
    llmClient: LLMClient
    isA2UI: boolean
    private surfaceCounter: int = 0

    constructor(llmClient: LLMClient, isA2UI: boolean) {
        this.llmClient = llmClient
        this.isA2UI = isA2UI
    }

    async create(query: string): Promise<InteractiveStream> {
        let prompt = query
        if (this.isA2UI) {
            const surfaceId = `chat-surface-stream-${this.surfaceCounter++}`
            prompt = buildPrompt(surfaceId, query, this.isA2UI)
        }
        // LLMClient already extracts content strings from SSE; returns Reader<string> of content chunks
        const contentReader = await this.llmClient.sendMessageReader(prompt, true)
        // Accumulate content strings and parse JSON commands
        const jsonReader = new JsonAccumulatingReader(contentReader)
        const writer = new NullJsonWriter()
        return new InteractiveStreamPipe(jsonReader, writer)
    }

    async createText(query: string): Promise<Reader<string>> {
        // For text mode, buildPrompt will return the query unchanged (isA2UI is false)
        const prompt = buildPrompt('', query, this.isA2UI)
        // LLMClient already extracts content strings from SSE; returns Reader<string> of text chunks
        const contentReader = await this.llmClient.sendMessageReader(prompt, true)
        return contentReader
    }

    dispose(stream: InteractiveStream): void {
        stream.close()
    }
}

// TODO: Creates a fresh factory for each message in Direct mode
// Factory is stateless - conversation history is in messages array, not in factory
function createFactory(llmClient: LLMClient, storage: PersistentStorage): InteractiveStreamFactory {
    const isA2UI = isA2UIState(storage).value
    return new LLMFactory(llmClient, isA2UI)
}

class ChatStreamedApp extends StreamedApp {
    private stream: InteractiveStream
    private smartyStream: SmartyInteractiveStream
    private connectionPromise: Promise<void>
    private tracker: PerformanceTracker | undefined

    constructor(serviceUrl: string, llmClient: LLMClient, storage: PersistentStorage, httpClient: HttpClient, tracker?: PerformanceTracker) {
        super("chat", "smarty", "A2UI")
        this.tracker = tracker

        // Parse grasp proxy URL to get host and port (format: name@host:port)
        const graspConfig = parseGraspProxyString(serviceUrl)
        if (graspConfig === undefined) {
            throw new Error(`Invalid grasp proxy URL: ${serviceUrl}`)
        }

        // Build WebSocket URL
        const host = graspConfig.host === 'localhost' ? '127.0.0.1' : graspConfig.host
        const authParam = graspConfig.authKey !== undefined ? `?key=${graspConfig.authKey}` : ''
        const wsUrl = `ws://${host}:${graspConfig.port}/smarty/ws/orchestrator${authParam}`

        // Create stream, reusing the shared HttpClient if available
        const smartyStream = new SmartyInteractiveStream(wsUrl, httpClient)
        smartyStream.deixisContextProvider = () => getDeixisContext(storage)
        this.smartyStream = smartyStream

        // Wire service message callback for performance tracking
        if (tracker !== undefined) {
            const t = tracker
            smartyStream.onServiceMessage = (data: jsonx.JsonElement) => {
                t.updateFromServiceMessage(data)
            }
            smartyStream.onMessageSent = (charsCount: int) => {
                t.onMessageWritten(charsCount)
            }
        }

        let stream: InteractiveStream = smartyStream
        // Route tool messages to status surface
        stream = new StatusSurfaceRouter(stream)
        const monitoring = new MonitoringInteractiveStream(stream)
        // Wire performance tracker to monitoring stream for reactive updates
        if (tracker !== undefined) {
            monitoring.perfTracker = tracker
        }
        this.stream = monitoring

        // Extract LLM config from client
        const clientOptions = llmClient.getOptions()
        const apiUrl = clientOptions.apiUrl
        const llmConfig: LLMConfig = {
            // apiUrl may be empty for providers with a fixed endpoint (litellm)
            endpoint: apiUrl.length > 0 ? apiUrl : getLlmEndpointForProvider(clientOptions.provider),
            key: clientOptions.apiKey,
            model: getLlmModelForProvider(clientOptions.provider, clientOptions.model),
            parameters: { temperature: 0 }
        }
        // Pass smart model if available (sent to smarty for complex task routing)
        const smartyOpts = clientOptions as SmartyOptions
        if (smartyOpts.smartModel.length > 0) {
            llmConfig.smartModel = smartyOpts.smartModel
        }

        // Get request options from storage
        const options = createRequestOptions(storage)

        // Get GLM vision and image gen keys from storage
        const visionKey = visionKeyState(storage).value
        const imageGenKey = glmImageGenKeyState(storage).value

        // Connect without query (init only)
        this.connectionPromise = this.smartyStream.connect(llmConfig, options, visionKey, imageGenKey)
        this.connectionPromise.catch(err => {
            // Connection error - handled silently
        })

        // Send GPS location only if user hasn't set an explicit location in deixis
        this.connectionPromise.then(() => {
            const userLocation = deixisLocationState(storage).value
            if (userLocation.length > 0) {
                // User has explicit location in deixis — don't override with GPS
                console.log(`[ChatStreamedApp] Skipping GPS location — user deixis location takes precedence: ${userLocation}`)
            } else {
                // No deixis location set — use default GPS (Shanghai demo location)
                this.smartyStream.sendLocation(
                    31.2304, 121.4737,
                    "People's Square, Huangpu District, Shanghai"
                ).catch(() => {})
            }
        })
    }

    /**
     * Get the monitoring stream for traffic inspection.
     */
    getMonitoringStream(): MonitoringInteractiveStream {
        return this.stream as MonitoringInteractiveStream
    }

    /**
     * Get the underlying SmartyInteractiveStream for callback setup.
     */
    getSmartyStream(): SmartyInteractiveStream {
        return this.smartyStream
    }

    protected enqueueInitialCommands(): void {
        // No initial commands - UI will come from SMARTY server via WebSocket
    }

    /**
     * Send a query associated with a specific surface
     */
    async sendQuery(query: string, surfaceId?: string, statusSurfaceId?: string): Promise<void> {
        // Wait for initial connection, but don't fail permanently if it rejected.
        // smartyStream.sendQuery() will attempt reconnection if needed.
        try {
            await this.connectionPromise
        } catch (_) {
            // Initial connection failed - sendQuery will try to reconnect
        }

        // Send query using framework's sendQuery method
        await this.smartyStream.sendQuery(query, surfaceId, statusSurfaceId)
    }

    /**
     * Send viewport resize to server so /browser and /screen match chat window size
     */
    async sendResize(width: number, height: number): Promise<void> {
        try {
            await this.connectionPromise
        } catch (_) {
            // Not connected yet, ignore
        }
        try {
            await this.smartyStream.sendResize(width, height)
        } catch (_) {
            // Resize is best-effort, don't fail on errors
        }
    }

    /**
     * Read A2UI elements from the WebSocket stream
     * Override from StreamedApp to read from WebSocket instead of commandQueue
     */
    async read(): Promise<jsonx.JsonElement | undefined> {
        // Wait for initial connection, but don't fail permanently if it rejected.
        try {
            await this.connectionPromise
        } catch (_) {
            // Initial connection failed - read() from underlying stream will handle it
        }
        // Read from WebSocket stream directly (bypass commandQueue)
        return await this.stream.read()
    }

    /**
     * Handle actions from UI (button clicks, etc.)
     * Override from StreamedApp
     */
    processAction(action: ServerAction): void {
        // Forward action to SMARTY server via smartyStream
        const actionJson = action.toJson()

        // Use the internal sendAction method on smartyStream
        this.smartyStream.sendAction(action.name, action.context).then(() => {
            // Action sent successfully
        }).catch(err => {
            // Failed to send action
        })
    }

    /**
     * Dispose the stream and close connection
     */
    dispose(): void {
        this.stream.close()
        super.dispose()
    }

    /**
     * Send clearContext action to the SMARTY server to reset session state.
     */
    sendClearContext(): void {
        this.smartyStream.sendClearContext().then(() => {
            console.log('[ChatStreamedApp] clearContext sent')
        }).catch((err: Error) => {
            console.error('[ChatStreamedApp] Failed to send clearContext:', err.message)
        })
    }

    /**
     * Send a contentDropped action to the SMARTY server.
     * Called from Dispatcher thread, so data preparation won't block UI.
     */
    sendContentDropAction(
        contentType: string,
        content: string,
        fileName: string,
        mimeType: string
    ): void {
        console.log(`[ChatStreamedApp] sendContentDropAction: type=${contentType}, file=${fileName}, mime=${mimeType}, size=${content.length}`)
        const context = new Map<string, DynamicValue>()
        context.set('contentType', contentType)
        context.set('content', content)
        context.set('fileName', fileName)
        context.set('mimeType', mimeType)
        this.smartyStream.sendAction('contentDropped', context).then(() => {
            console.log(`[ChatStreamedApp] contentDropped sent OK: ${fileName}`)
        }).catch((err: Error) => {
            console.error('[ChatStreamedApp] contentDropped failed:', err.message)
        })
    }
}

/**
 * Send a message using ChatStreamedApp (StreamedApp pattern).
 * This is used when useStreamingUI=true with SMARTY mode.
 */
async function onSendMessageWithChatApp(
    text: string,
    messages: ArrayState<ChatMessage>,
    chatApp: ChatStreamedApp,
    isLoading: MutableState<boolean>
) {
    // User message
    messages.push(ChatMessage.create(ChatMessageType.Request, text))
    isLoading.value = true

    // Create status surface ID for this message (workload surfaces created on demand by server)
    const seq = Date.now()
    const statusSurfaceId = `chat-status-${seq}`
    console.log(`[onSendMessageWithChatApp] statusSurfaceId=${statusSurfaceId}`)

    try {
        // Send query through the shared stream app (async)
        await chatApp.sendQuery(text, undefined, statusSurfaceId)

        // Create response message that will read from stream
        const response = ChatMessage.create(ChatMessageType.UISurface, '')
        // Attach traffic arrays from monitoring stream
        const monitoringStream = chatApp.getMonitoringStream()
        response.inboundTraffic = monitoringStream.inboundTraffic
        response.outboundTraffic = monitoringStream.outboundTraffic
        messages.push(response)
        console.log(`[onSendMessageWithChatApp] pushed response message, total=${messages.length}`)
    } catch (error) {
        console.error('[onSendMessageWithChatApp] Failed:', error.message)
        const errorMsg = ChatMessage.create(ChatMessageType.Error, `Error: ${error.message}`)
        messages.push(errorMsg)
    } finally {
        isLoading.value = false
    }
}

function maybeStop(message: ChatMessage) {
    if (message.stream != undefined) {
        message.stream!.close()
    }
}

function onStopButton(messages: ArrayState<ChatMessage>) {
    if (messages.length > 0) {
        maybeStop(messages.value[messages.length - 1])
    }
}


// TODO: The sole reason of this class existence is to fight capturing in the TextField callbacks
class ChatAppHolder {
    chatApp: ChatStreamedApp | undefined = undefined
}

/**
 * Holder for chat save/load actions, populated by TabChatStream.
 * Used by the header UI in main.ets to trigger save/load operations.
 */
export class ChatActionsHolder {
    save: (() => string) | undefined = undefined
    load: ((filename: string) => void) | undefined = undefined
    listChats: (() => ChatSummary[]) | undefined = undefined
    deleteChat: ((filename: string) => void) | undefined = undefined
    clearChat: (() => void) | undefined = undefined
    surfaceManager: SurfaceManager | undefined = undefined
    toastState: ToastState | undefined = undefined
    lastError: MutableState<string>
    constructor(lastError: MutableState<string>) {
        this.lastError = lastError
    }
}

async function onSendMessage(
    text: string,
    isA2UI: boolean,
    messages: ArrayState<ChatMessage>,
    factory: InteractiveStreamFactory,
    isLoading: MutableState<boolean>
) {
    const request = ChatMessage.create(ChatMessageType.Request, text)
    messages.push(request)
    isLoading.value = true
    try {
        if (isA2UI) {
            // For A2UI mode, create InteractiveStream
            const interactiveStream = await factory.create(text)
            // Wrap with monitoring stream to record JSON traffic
            const monitoringStream = new MonitoringInteractiveStream(interactiveStream)
            // TODO Do we need to create ui message eagerly or lazily, after createSurface processed
            const response = ChatMessage.create(ChatMessageType.UISurface, '')
            response.stream = monitoringStream
            // Attach traffic arrays for copy functionality
            response.inboundTraffic = monitoringStream.inboundTraffic
            response.outboundTraffic = monitoringStream.outboundTraffic
            messages.push(response)
        } else {
            // For text mode, create Reader<string>
            const textReader = await factory.createText(text)
            const response = ChatMessage.create(ChatMessageType.Response, '')
            response.textStream = textReader
            messages.push(response)
        }
    } catch (error) {
        console.error('[onSendMessage] Failed:', error.message)
        const errorMsg = ChatMessage.create(ChatMessageType.Error, `Error: ${error.message}`)
        messages.push(errorMsg)
    } finally {
        isLoading.value = false
    }
}

async function sendMessageRoute(
    text: string,
    llmClient: LLMClient,
    storage: PersistentStorage,
    messages: ArrayState<ChatMessage>,
    isLoading: MutableState<boolean>,
    historyState: MutableState<string[]>,
    chatAppHolder: ChatAppHolder,
    perfTracker?: PerformanceTracker
) {
    const useSmarty = useSmartyState(storage).value
    const isA2UI = isA2UIState(storage).value

    // Add to history (append order: index 0 = oldest, end = newest)
    if (text.length > 0) {
        const currentHistory = historyState.value
        // Avoid duplicate consecutive entries
        if (currentHistory.length === 0 || currentHistory[currentHistory.length - 1] !== text) {
            let newHistory = [...currentHistory, text]
            // Limit history size to 100 entries, trim oldest from the front
            if (newHistory.length > 100) {
                newHistory = newHistory.slice(newHistory.length - 100)
            }
            historyState.value = newHistory
        }
    }

    const currentChatApp = chatAppHolder.chatApp
    if (useSmarty && isA2UI && currentChatApp !== undefined) {
        if (perfTracker !== undefined) perfTracker.recordUserInput()
        await onSendMessageWithChatApp(text, messages, currentChatApp, isLoading)
    } else {
        const factory = createFactory(llmClient, storage)
        await onSendMessage(text, isA2UI, messages, factory, isLoading)
    }
}

const MAX_DROPPED_FILE_SIZE: long = 5242880 // 5M

interface DroppedContentData {
    actualContentType: string
    actualContent: string
    fileName: string
    mimeType: string
    filePath: string
    imageCacheKey: string
}

/**
 * Prepare dropped content data (file I/O, base64 encoding).
 * Safe to run on any thread - no UI state mutations.
 */
function prepareDroppedContent(
    contentType: string,
    content: string,
    fileName: string | undefined,
    mimeType: string | undefined
): DroppedContentData {
    let actualContentType = contentType
    let actualContent = content
    let actualFileName = fileName !== undefined ? fileName : ''
    let actualMimeType = mimeType !== undefined ? mimeType : ''
    let actualFilePath = ''

    if (contentType === 'path') {
        const path = content
        actualFilePath = path
        // Extract basename early so isAudioFileName can check the extension
        if (fileName === undefined || fileName.length === 0) {
            const lastSlash = path.lastIndexOf('/')
            actualFileName = lastSlash >= 0 ? path.substring(lastSlash + 1) : path
        }
        try {
            const stat = Dir.stat(path)
            const fileSize = stat.size
            if (fileSize > MAX_DROPPED_FILE_SIZE) {
                actualContentType = 'file-too-large'
                actualContent = ''
            } else if (fileSize > 0) {
                const buf = readFileBinarySync(path)
                actualContent = base64EncodeBuffer(buf)
                buf.close()
                if (isAudioFileName(actualFileName)) {
                    actualContentType = 'audio'
                    if (actualMimeType.length === 0) {
                        actualMimeType = 'audio/wav'
                    }
                } else {
                    actualContentType = 'file'
                }
            } else {
                actualContentType = 'file-empty'
                actualContent = ''
            }
        } catch (e) {
            console.error(`[handleContentDrop] Failed to read file ${path}: ${e}`)
            actualContentType = 'file-error'
            actualContent = `Error reading file: ${e}`
        }
    }

    // For image files, decode and cache the image painter on this thread (dispatcher)
    let imageCacheKey = ""
    if (actualFilePath.length > 0 && actualContentType !== 'file-too-large' && actualContentType !== 'file-error' && actualContentType !== 'file-empty') {
        if (isImageFileName(actualFileName)) {
            const key = `drop-${Date.now()}-${actualFileName}`
            imageCacheKey = cacheImagePainterFromFile(actualFilePath, key)
        }
    }

    console.log(`[handleContentDrop] type=${actualContentType}, contentLen=${actualContent.length}, fileName=${actualFileName}`)
    const result: DroppedContentData = { actualContentType: actualContentType, actualContent: actualContent, fileName: actualFileName, mimeType: actualMimeType, filePath: actualFilePath, imageCacheKey: imageCacheKey }
    return result
}

/**
 * Update UI with prepared dropped content. Must run on UI thread.
 */
function isImageFileName(name: string): boolean {
    const lower = name.toLowerCase()
    return lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.png') ||
        lower.endsWith('.gif') || lower.endsWith('.webp') || lower.endsWith('.bmp')
}

/**
 * Persist a camera capture next to the chat data. A capture otherwise lives only
 * in the in-memory painter cache (keyed by `cam-<ts>`), so a saved chat could
 * never bring it back. Returns "" when the write fails — the live message still
 * shows the capture from the cache.
 */
function saveCaptureFile(jpegBuf: DirectBuffer, appName: string): string {
    try {
        const dir = getStorageDirectory(appName) + "/captures"
        ensureDirSync(dir)
        const path = `${dir}/cam-${Date.now()}.jpg`
        writeBufferToFile(path, jpegBuf)
        console.log(`[Camera] Saved capture: ${path}`)
        return path
    } catch (e) {
        console.error(`[Camera] Failed to save capture: ${e}`)
        return ""
    }
}

function isAudioFileName(name: string): boolean {
    const lower = name.toLowerCase()
    return lower.endsWith('.wav') || lower.endsWith('.mp3') || lower.endsWith('.ogg') ||
        lower.endsWith('.flac') || lower.endsWith('.m4a') || lower.endsWith('.aac')
}

function applyDroppedContent(
    data: DroppedContentData,
    messages: ArrayState<ChatMessage>,
    chatAppHolder: ChatAppHolder
): void {
    const name = data.fileName
    const fileName = name.length > 0 ? name : 'unknown'
    const displayText = data.actualContentType === 'file-too-large'
        ? `[Dropped file too large: ${fileName}]`
        : data.actualContentType === 'file-error'
            ? `[Dropped file error: ${fileName}]`
            : data.actualContentType === 'file-empty'
                ? `[Dropped empty file: ${fileName}]`
                : `[Dropped ${data.actualContentType}${name.length > 0 ? ': ' + name : ''}]`
    const msg = ChatMessage.create(ChatMessageType.Request, displayText)
    // Show image preview for dropped image files using cached painter
    if (data.filePath.length > 0 && isImageFileName(data.fileName) && data.imageCacheKey.length > 0) {
        msg.imageData = data.imageCacheKey
        msg.imagePath = data.filePath
    }
    // Store audio path for local playback
    if (data.actualContentType === 'audio' && data.filePath.length > 0) {
        msg.audioPath = data.filePath
    }
    messages.push(msg)

    const chatApp = chatAppHolder.chatApp
    if (chatApp) {
        chatApp.sendContentDropAction(data.actualContentType, data.actualContent, data.fileName, data.mimeType)
    }
}

/**
 * Handle content dropped onto the chat input.
 * File I/O runs on Dispatcher thread, UI update scheduled back on UI thread.
 */
function handleContentDrop(
    contentType: string,
    content: string,
    fileName: string | undefined,
    mimeType: string | undefined,
    messages: ArrayState<ChatMessage>,
    chatAppHolder: ChatAppHolder
): void {
    // Prepare data (file I/O, base64) on this thread (Dispatcher worker)
    const data = prepareDroppedContent(contentType, content, fileName, mimeType)

    // Schedule UI update on the UI thread
    scheduleCallback(() => {
        applyDroppedContent(data, messages, chatAppHolder)
    })
}

function startCamera(cameraState: CameraPreviewState, win: WindowContext): void {
    const devices = getCameraDevices()
    if (devices.length > 0) {
        const red = win.redrawer
        cameraState.start(red, devices[0].id, red.directContext(), red.peerPointer(), red.framePointer())
    }
}

function startCameraAsync(cameraState: CameraPreviewState, win: WindowContext): void {
    scheduleCallback(() => startCamera(cameraState, win))
}

/** @deprecated  Migrate input handling into TabChat, presentation logic MUST NOT depend on the way we parse response */
@memo
export function TabChatStream(llmClient: LLMClient, storage: PersistentStorage, debugMode: boolean, offset: number, chatActionsHolder?: ChatActionsHolder): void {
    const messages = rememberArrayState<ChatMessage>()
    const isLoading = rememberMutableState(false)
    const appContext = AmbientContext()
    // Resolved here rather than inside CameraPreviewState: AmbientWindow() is
    // @memo and only works in a memo scope, so the window is handed to the
    // state object (and on to the gaze controller) as a plain reference.
    const windowContext = AmbientWindow()
    const recorderState = rememberMutableState<RecorderState>(RecorderState.IDLE)
    const recorderLevelVersion = rememberMutableState<int>(0)
    const recorderElapsedMs = rememberMutableState<number>(0)
    const recorderResult = rememberMutableState<VoiceRecordingResult | undefined>(undefined)
    const voiceRecorder = remember(() => new VoiceRecorder(
        appContext.getDispatcher(),
        recorderState,
        recorderLevelVersion,
        recorderElapsedMs,
        recorderResult,
        appContext.appName,
    ))
    const cameraPainter = rememberMutableState<ImagePainter | undefined>(undefined)
    const cameraActive = rememberMutableState<boolean>(false)
    const cameraCapturing = rememberMutableState<boolean>(false)
    const cameraFrameVersion = rememberMutableState<int>(0)
    const cameraQrResult = rememberMutableState<string>("")
    const cameraError = rememberMutableState<string>("")
    const cameraMirrored = rememberMutableState<boolean>(false)
    const cameraPositionLabel = rememberMutableState<string>("")
    const cameraCanSwitch = rememberMutableState<boolean>(false)
    const cameraState: CameraPreviewState = remember(() => new CameraPreviewState(
        appContext.getDispatcher(),
        cameraPainter,
        cameraActive,
        cameraCapturing,
        cameraFrameVersion,
        cameraQrResult,
        cameraError,
        cameraMirrored,
        cameraPositionLabel,
        cameraCanSwitch,
        windowContext,
        true,  // useGpuRendering
    ))
    const historyState = storage.getState<string[]>('inputHistory', [])
    const inputText = rememberTextFieldState('')

    const serviceUrl = getEffectiveSmartyProxy(storage)

    // Performance tracker with reactive states for debug overlay
    const perfTracker = remember(() => {
        const tracker = new PerformanceTracker()
        if (debugMode) {
            HttpBinaryFetcher.onBytesDownloaded = (url: string, bytes: int) => {
                scheduleCallback(() => {
                    tracker.onHttpBytesDownloaded(url, bytes)
                })
            }
        }
        return tracker
    })

    // Tick perf overlay timer every second to keep "since input" and RSS updated
    if (debugMode) {
        remember(() => {
            const dispatcher = appContext.getDispatcher()
            const timerId = dispatcher.setInterval(() => {
                scheduleCallback(() => {
                    perfTracker.tickTimer()
                })
            }, 1000)
            return timerId
        })
    }

    // ONE ChatStreamedApp instance for entire chat session (Smarty A2UI mode only)
    const chatAppHolder = remember(() => new ChatAppHolder())

    // Close the SMARTY WebSocket on teardown so requestExit() doesn't hang on the open socket.
    OnDispose(() => {
        // Full camera/gaze teardown (workers, ncnn models); CameraPreviewState.stop()
        // alone only pauses it for the next camera session.
        cameraState.dispose()
        const app = chatAppHolder.chatApp
        if (app !== undefined) {
            try {
                app.dispose()
            } catch (e) {
                console.error('[TabChatStream] chatApp dispose failed on exit:', e.message)
            }
        }
    })

    // Register voice recorder callback once, clean up on dispose
    memoizeDisposable(
        () => {
            console.info(`[VoiceRecorder] registering onResult callback`)
            voiceRecorder.setOnResult((r: VoiceRecordingResult) => {
                const wavPath = r.wavPath
                const base64 = r.base64
                const fileName = r.fileName
                scheduleCallback(() => {
                    const msg = ChatMessage.create(ChatMessageType.Request, '')
                    msg.audioPath = wavPath
                    messages.push(msg)
                    const chatApp = chatAppHolder.chatApp
                    if (chatApp) {
                        chatApp.sendContentDropAction('audio', base64, fileName, 'audio/wav')
                    }
                })
            })
            return voiceRecorder
        },
        (_recorder?: VoiceRecorder) => {
            _recorder?.clearOnResult()
        }
    )

    // Chat storage for save/load functionality
    const chatStorage = remember(() => new ChatStorage(appContext.appName, appContext.getHttpClient()))
    const holder = chatActionsHolder
    if (holder !== undefined) {
        const h = holder
        h.save = (): string => {
            return chatStorage.saveChat(messages.value)
        }
        h.load = (filename: string): void => {
            const mgr = h.surfaceManager
            console.log(`[LoadChat] loading ${filename}, surfaceManager=${mgr !== undefined ? "defined" : "undefined"}`)
            if (mgr !== undefined) {
                console.log(`[LoadChat] calling cleanup()`)
                mgr.cleanup()
            }
            const loaded = chatStorage.loadChat(filename)
            console.log(`[LoadChat] loaded ${loaded.length} messages, current messages count: ${messages.length}`)
            messages.splice(0, messages.length)
            for (let i = 0; i < loaded.length; i++) {
                messages.push(loaded[i])
            }
            console.log(`[LoadChat] done, messages count now: ${messages.length}`)
        }
        h.listChats = (): ChatSummary[] => {
            return chatStorage.listChats()
        }
        h.deleteChat = (filename: string): void => {
            chatStorage.deleteChat(filename)
        }
        h.clearChat = (): void => {
            const mgr = h.surfaceManager
            console.log(`[clearChat] called, surfaceManager=${mgr !== undefined ? "defined" : "undefined"}, messages=${messages.length}`)
            if (mgr !== undefined) {
                mgr.cleanup()
            }
            // Notify smarty server to clear its session context
            const app = chatAppHolder.chatApp
            if (app !== undefined) {
                app.sendClearContext()
            }
            console.log(`[clearChat] splicing ${messages.length} messages`)
            messages.splice(0, messages.length)
            console.log(`[clearChat] done, messages=${messages.length}`)
        }
    }

    // Register global drop handler for OS-level file drops
    // Deferred via Dispatcher.setTimeout(0) to run file I/O on the dispatcher thread
    const win = windowContext
    const dispatcher = appContext.getDispatcher()
    remember(() => {
        win.setGlobalDropHandler((paths: string[]) => {
            console.log(`[Chat] Global drop handler: ${paths.length} files`)
            dispatcher.setTimeout(() => {
                for (let i = 0; i < paths.length; i++) {
                    handleContentDrop('path', paths[i], undefined, undefined, messages, chatAppHolder)
                }
            }, 0)
        })
        return true
    })

    const chatApp = memoizeDisposable<ChatStreamedApp | undefined>(
        () => {
            const useSmarty = useSmartyState(storage).value
            const isA2UI = isA2UIState(storage).value
            // In playground/STF mode, serviceUrl points to the STF bridge (not a SMARTY server).
            // Skip ChatStreamedApp to avoid a second WebSocket connection that would conflict.
            const stfProxy = Process.current().getEnv("STF_PROXY")
            const isPlayground = stfProxy.length > 0
            // @SuppressWarnings("implicit-truthiness")
            if (useSmarty && isA2UI && serviceUrl && !isPlayground) {
                const app = new ChatStreamedApp(serviceUrl, llmClient, storage, appContext.getHttpClient(), perfTracker)
                chatAppHolder.chatApp = app
                // Handle server-initiated queries (e.g. transcribed voice input)
                app.getSmartyStream().onSubmitQuery = (text: string) => {
                    sendMessageRoute(text, llmClient, storage, messages, isLoading, historyState, chatAppHolder, perfTracker)
                }
                // The server could not reach its LLM. It keeps the session open —
                // the fault is the endpoint's — so the failure is shown as its own
                // message rather than being left as a conversation that stopped.
                app.getSmartyStream().onLlmError = (code: string, message: string) => {
                    scheduleCallback(() => {
                        messages.push(ChatMessage.create(ChatMessageType.Error, message))
                        isLoading.value = false
                    })
                }
                // The model's prose for a turn that renders no UI. Every other kind
                // of answer arrives as an A2UI surface, so this is the only path a
                // plain answer has to the screen — and it used to end at the stream.
                app.getSmartyStream().onAssistantText = (text: string) => {
                    scheduleCallback(() => {
                        messages.push(ChatMessage.create(ChatMessageType.Response, text))
                        isLoading.value = false
                    })
                }
                return app
            }
            chatAppHolder.chatApp = undefined
            return undefined
        },
        (app: ChatStreamedApp | undefined) => {
            if (app !== undefined) {
                app.dispose()
                chatAppHolder.chatApp = undefined
            }
        }
    )

    if (chatApp) {
        const resizeState = rememberMutableState<string>('0x0')
        SurfaceReaderScope(chatApp, chatApp, false) {
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                color: Color.Transparent,
            }) {
                OnResize((event: ComponentBoundsChangedEvent) => {
                    const newSize = `${event.width}x${event.height}`
                    if (resizeState.value !== newSize && event.width > 0 && event.height > 0) {
                        resizeState.value = newSize
                        // Update deixis aspect ratio (text with orientation hint for LLM)
                        const ratio = (event.width / event.height).toFixed(2).toString()
                        deixisAspectRatioState(storage).value = ratio
                        const app = chatAppHolder.chatApp
                        if (app !== undefined) {
                            scheduleCallback(() => {
                                app.sendResize(event.width, event.height)
                            })
                        }
                    }
                })
            }
            connectSurfaceCreationToMessages(messages, chatActionsHolder)
            if (holder !== undefined) {
                holder.surfaceManager = currentSurfaceManager()
            }
            Chat(isLoading.value, messages.value,
                /* onSend */ (text: string) => {
                    sendMessageRoute(text, llmClient, storage, messages, isLoading, historyState, chatAppHolder, perfTracker)
                },
                /* onStop */ () => {
                    // Stop current request
                    onStopButton(messages)
                },
                debugMode,
                simplifiedStatusState(storage).value,
                offset,
                historyState,
                /* onDrop */ (contentType: string, content: string, fileName?: string, mimeType?: string) => {
                    dispatcher.setTimeout(() => handleContentDrop(contentType, content, fileName, mimeType, messages, chatAppHolder), 0)
                },
                /* onCamera */ () => {
                    startCameraAsync(cameraState, windowContext)
                },
                /* onRecord */ () => {
                    voiceRecorder.start()
                },
                /* onStopRecording */ () => {
                    voiceRecorder.stop()
                },
                voiceRecorder.state,
                voiceRecorder.levelVersion,
                voiceRecorder.levelRing,
                voiceRecorder.elapsedMs
            )
        }
    } else {
        SurfaceRoot((surface: string, event: ServerAction, mgr: SurfaceManager) => {
            // Delegate event to corresponding message stream
            // TODO Refactor to store surface-to-stream map out of message
            let msgs = messages.value
            for (let i = msgs.length - 1; i >= 0; i--) {
                let message = msgs[i];
                // @SuppressWarnings("implicit-truthiness")
                if (message.ui && message.stream && (message.surfaceId === surface)) {
                    let delegated = createSurfaceActionCallbackFromWriter(message.stream!);
                    delegated(surface, event, mgr)
                    break;
                }
            }
        }) {
            connectSurfaceCreationToMessages(messages, chatActionsHolder)
            if (holder !== undefined) {
                holder.surfaceManager = currentSurfaceManager()
            }
            Chat(isLoading.value, messages.value,
                /* onSend */ (text: string) => {
                    sendMessageRoute(text, llmClient, storage, messages, isLoading, historyState, chatAppHolder, perfTracker)
                },
                /* onStop */ () => {
                    // Stop current request
                    onStopButton(messages)
                },
                debugMode,
                simplifiedStatusState(storage).value,
                offset,
                historyState,
                /* onDrop */ (contentType: string, content: string, fileName?: string, mimeType?: string) => {
                    dispatcher.setTimeout(() => handleContentDrop(contentType, content, fileName, mimeType, messages, chatAppHolder), 0)
                },
                /* onCamera */ () => {
                    startCameraAsync(cameraState, windowContext)
                },
                /* onRecord */ () => {
                    voiceRecorder.start()
                },
                /* onStopRecording */ () => {
                    voiceRecorder.stop()
                },
                voiceRecorder.state,
                voiceRecorder.levelVersion,
                voiceRecorder.levelRing,
                voiceRecorder.elapsedMs
            )
        }
    }

    // Debug performance overlay - Layer with OnTop for true overlay positioning
    if (debugMode) {
        Layer({ orderType: OrderType.OnTop }) {
            Container({
                x: 55,
                y: 8,
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
            }) {
                PerformanceOverlay(perfTracker)
            }
        }
    }

    // Camera preview overlay
    const _cameraPainter = cameraPainter.value
    const _cameraFrameVersion = cameraFrameVersion.value
    if (cameraState.isActive.value) {
        CameraView(cameraState, _cameraPainter, _cameraFrameVersion,
            (jpegBuf: DirectBuffer) => {
                try {
                    const imageId = `cam-${Date.now()}`
                    const jpegSize = jpegBuf.length()
                    const deferred = SkiaImage.makeFromEncodedData(Data.makeWithoutCopy(jpegBuf.address(), jpegSize))
                    const cpuImage = deferred.makeRasterImage()
                    // @SuppressWarnings("constant-condition")
                    if (cpuImage !== undefined) {
                        putImagePainter(imageId, makeSkoalaImagePainter(cpuImage))
                    }
                    const base64 = base64EncodeBuffer(jpegBuf)
                    // Keep the JPEG on disk too: the painter cache entry above does
                    // not survive a save/reload, imagePath does.
                    const capturePath = saveCaptureFile(jpegBuf, appContext.appName)
                    jpegBuf.close()
                    scheduleCallback(() => {
                        const msg = ChatMessage.create(ChatMessageType.Request, '[Camera capture]')
                        msg.imageData = imageId
                        if (capturePath.length > 0) {
                            msg.imagePath = capturePath
                        }
                        messages.push(msg)
                        const chatApp = chatAppHolder.chatApp
                        if (chatApp !== undefined) {
                            chatApp.sendContentDropAction('file', base64, 'camera.jpg', 'image/jpeg')
                        }
                    })
                } catch (e) {
                    console.log(`[Camera] onCapture error: ${e}`)
                }
            },
            (qrText: string) => {
                console.log("[QR] onQr called, length=" + qrText.length.toString() + " isSettings=" + isSettingsQr(qrText).toString() + " isQrScan=" + isQrScan(qrText).toString())
                if (isSettingsQr(qrText)) {
                    const ok = applySettingsJson(storage, qrText)
                    storage.serialize()
                    console.log("[QR-SETTINGS] applySettingsJson returned " + ok.toString())
                    return
                }
                const isScan: boolean = isQrScan(qrText)
                scheduleCallback(() => {
                    let displayText: string
                    if (isScan) {
                        const jsonStr = qrText.substring(QR_SCAN_PREFIX.length)
                        try {
                            const obj = JSON.parseJsonElement(jsonStr)
                            const label = obj.tryGetElement("label")?.asString() ?? "QR Code"
                            const code = obj.tryGetElement("code")?.asString()
                            const url = obj.tryGetElement("url")?.asString()
                            const content = obj.tryGetElement("content")?.asString()
                            const amount = obj.tryGetElement("amount")?.asString()
                            const scanned = code ?? url ?? content ?? jsonStr
                            displayText = `QR code scanned\n${label}: ${scanned}`
                            if (amount !== undefined && amount.length > 0) displayText += `\nAmount: ¥${amount}`
                        } catch (_e) {
                            displayText = "QR code scanned"
                        }
                    } else {
                        displayText = qrText
                    }
                    const msg = ChatMessage.create(ChatMessageType.Request, displayText)
                    messages.push(msg)
                    const chatApp = chatAppHolder.chatApp
                    if (chatApp !== undefined) {
                        const payload: string = isScan ? qrText.substring(QR_SCAN_PREFIX.length) : qrText
                        const mimeType: string = isScan ? "application/json" : "text/plain"
                        const fileName: string = isScan ? "qr-scan.json" : "qr-code.txt"
                        chatApp.sendContentDropAction(isScan ? 'qr-scan' : 'text', payload, fileName, mimeType)
                    }
                })
            },
            holder?.toastState,
        )
    }
}
