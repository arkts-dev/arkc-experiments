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

import { memo, memo_skip } from 'arkui.incremental.runtime.annotations'
import {
    MutableState,
    RepeatByArray,
    remember,
    rememberAnimatedState,
    rememberMutableState,
    rememberNumberTransition,
    scheduleCallback,
    countAnimation,
    numberAnimation,
    rememberMutableAnimatedState,
    MutableAnimatedState,
    rememberAnimator,
    StateAnimator,
    rememberDisposable,
    RunEffect,
    timeAnimation,
    TimeAnimation,
    smoothAnimation,
    OnEdge,
    OnPause,
    Easing,
} from 'arkui.incremental.runtime'
import {
    Alignment,
    AmbientContext,
    AmbientTheme,
    AnimatedVisibility,
    Button,
    ButtonShapeType,
    ButtonSizeType,
    ButtonViewType,
    Color,
    Column,
    Container,
    CanvasCore,
    CustomData,
    DropData,
    DataType,
    HorizontalAlignment,
    IconByPathSVG,
    SvgIcons,
    ImageCore,
    ImageFit,
    ImagePainter,
    ImageStyle,
    Layer,
    OrderType,
    OnDoubleClick,
    OnDragEnter,
    OnDragLeave,
    OnDrop,
    OnDispose,
    OnKeyDown,
    Orientation,
    RoundedCorners,
    Row,
    Scrollable,
    rememberScrollAdapter,
    Selectable,
    Shadow,
    SizePolicy,
    Spacer,
    stroke,
    systemClipboard,
    Text,
    TextCommitReason,
    TextField,
    TextOverflow,
    TextStyle,
    UseStyle,
    WebData,
    indents,
    rememberReader,
    rememberTextFieldState,
    rotateAt,
    roundedCorners,
    shadowBlur,
    translateAt,
} from 'arktsx.ui'
import {
    Point, // unexpected compilation issue
    Data,
    KeyboardEvent,
    KeyboardModifiers,
    Key,
    Platform,
    OS,
    PointerEvent,
    Canvas,
    Paint,
    PaintMode,
    RoundedRectangle,
} from 'arktsx.graphics'
import { Surface, connectReaderToSurfaceManager, currentSurfaceManager } from 'arktsx.a2ui'
import { InteractiveStream, Reader, DirectBuffer } from 'arktsx.io'
import { ArkAudioPlayer } from 'arktsx.media'
import { RecorderState, LevelRing } from './voice-recorder'
import { Image as SkiaImage } from 'arktsx.graphics'
import { makeSkoalaImagePainter } from 'arktsx.ui'
import { existsSync, Process } from 'arktsx.io'

// Simple synchronous Reader that yields pre-parsed JSON elements
class JsonElementArrayReader implements Reader<jsonx.JsonElement> {
    private elements: jsonx.JsonElement[]
    private index: int = 0

    constructor(elements: jsonx.JsonElement[]) {
        this.elements = elements
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        if (this.index >= this.elements.length) return undefined
        return this.elements[this.index++]
    }

    close(): void {
        this.elements = []
    }
}

/**
 * In-memory cache of ImagePainter objects keyed by unique ID.
 * Used for camera captures and dropped images to avoid URL-based cache collisions.
 */
const imagePainterCache = new Map<string, ImagePainter>()
const imageBufferCache = new Map<string, DirectBuffer>()

export function putImagePainter(key: string, painter: ImagePainter, buf?: DirectBuffer): void {
    imagePainterCache.set(key, painter)
    if (buf !== undefined) {
        imageBufferCache.set(key, buf)
    }
}

export function getImagePainter(key: string): ImagePainter | undefined {
    return imagePainterCache.get(key)
}

export function removeImagePainter(key: string): void {
    const painter = imagePainterCache.get(key)
    if (painter !== undefined) {
        painter.close()
        imagePainterCache.delete(key)
    }
}

/**
 * Create an ImagePainter from a binary image file and cache it.
 * Returns the cache key, or empty string on failure.
 */
export function cacheImagePainterFromFile(filePath: string, cacheKey: string): string {
    try {
        const data = Data.makeFromFileName(filePath)
        if (data === undefined) {
            console.error(`[cacheImagePainterFromFile] Failed to read file: ${filePath}`)
            return ""
        }
        const image = SkiaImage.makeFromEncodedData(data)
        const painter = makeSkoalaImagePainter(image)
        putImagePainter(cacheKey, painter)
        data.close()
        return cacheKey
    } catch (e) {
        console.error(`[cacheImagePainterFromFile] Failed for ${filePath}: ${e}`)
        return ""
    }
}

/**
 * Check if a given text string appears to be an image file path.
 * Returns true if:
 * 1. The text looks like a file path (contains path separators)
 * 2. The file exists
 * 3. The file has an image extension
 */
function isImageFilePath(text: string): boolean {
    // Trim whitespace
    const trimmed = text.trim()
    if (trimmed.length === 0) return false

    // Check if it looks like a file path (has path separators)
    // Support both Unix (/) and Windows (\) path separators
    const hasPathSeparator = trimmed.indexOf('/') >= 0 || trimmed.indexOf('\\') >= 0
    if (!hasPathSeparator) return false

    // Check if file exists
    if (!existsSync(trimmed)) return false

    // Check if it has an image extension
    const lower = trimmed.toLowerCase()
    return lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.png') ||
        lower.endsWith('.gif') || lower.endsWith('.webp') || lower.endsWith('.bmp')
}

export enum ChatMessageType {
    Request,
    Response,
    Error,
    Loading,
    UISurface,
}

export function chatMessageTypeName(type: ChatMessageType): string {
    switch (type) {
        case ChatMessageType.Request: return "Request"
        case ChatMessageType.Response: return "Response"
        case ChatMessageType.Error: return "Error"
        case ChatMessageType.Loading: return "Loading"
        case ChatMessageType.UISurface: return "UISurface"
        default: return "Response"
    }
}

export function chatMessageTypeFromName(name: string): ChatMessageType {
    if (name === "Request") return ChatMessageType.Request
    if (name === "Response") return ChatMessageType.Response
    if (name === "Error") return ChatMessageType.Error
    if (name === "Loading") return ChatMessageType.Loading
    if (name === "UISurface") return ChatMessageType.UISurface
    return ChatMessageType.Response
}

// KEEP THIS STRUCT AS SIMPLE AS POSSIBLE, IDEALLY IT IS A DATA CLASS
// DO NOT ADD PRESENTATION LOGIC HERE
export class ChatMessage {
    readonly id: int
    readonly type: ChatMessageType
    readonly text: string // Also raw commands for the ui surfaces
    surfaceId: string = ""
    orderedSurfaceIds: string[] = []
    imagePath: string = ""
    imageData: string = "" // base64 encoded image data
    audioPath: string = "" // local file path for audio playback
    accumulatedText: string = ""
    restoreTraffic: string = "" // serialized inbound traffic for replay on load
    // TODO remove streams from message
    stream?: InteractiveStream // TODO generify or detach
    textStream?: Reader<string>
    inboundTraffic?: jsonx.JsonElement[]
    outboundTraffic?: jsonx.JsonElement[]

    constructor(id: int, type: ChatMessageType, text: string) {
        this.id = id
        this.type = type
        this.text = text
    }

    get user(): boolean { return this.type === ChatMessageType.Request }
    get error(): boolean { return this.type === ChatMessageType.Error }
    get loading(): boolean { return this.type === ChatMessageType.Loading }
    get ui(): boolean { return this.type === ChatMessageType.UISurface }
    get hasDroppedFile(): boolean { return this.imageData.length > 0 || this.audioPath.length > 0 }

    getDisplayText(): string {
        return this.ui ? "" : this.text
    }

    getSerializableText(): string {
        if (this.accumulatedText.length > 0) return this.accumulatedText
        if (this.text.length > 0) return this.text
        const traffic = this.inboundTraffic
        if (traffic !== undefined && traffic.length > 0) {
            return traffic.map((elem) => JSON.stringifyJsonElement(elem)).join('\n')
        }
        return ""
    }

    getCopyText(): string {
        return this.text
    }

    getInboundTrafficText(): string {
        const traffic = this.inboundTraffic
        if (!traffic || traffic.length === 0) return ''
        // Join each JSON element with two newlines
        return traffic.map((elem) => JSON.stringifyJsonElement(elem)).join('\n\n')
    }

    getOutboundTrafficText(): string {
        const traffic = this.outboundTraffic
        if (!traffic || traffic.length === 0) return ''
        // Join each JSON element with two newlines
        return traffic.map((elem) => JSON.stringifyJsonElement(elem)).join('\n\n')
    }

    get hasInboundTraffic(): boolean {
        const traffic = this.inboundTraffic
        return traffic !== undefined && traffic.length > 0
    }

    get hasOutboundTraffic(): boolean {
        const traffic = this.outboundTraffic
        return traffic !== undefined && traffic.length > 0
    }

    get isContentCopyable(): boolean {
        return this.getCopyText().length > 0
    }

    /** @deprecated Message should not contain presentation-specific data */
    getWidthSpec(): string {
        return this.type == ChatMessageType.Request ? '85%' : (this.text.length > 0 ? '100%' : '100%')
    }

    /** @deprecated Message should not contain presentation-specific data, use isContentCopyable instead */
    shouldShowCopyButton(): boolean {
        return this.isContentCopyable
    }

    static create(type: ChatMessageType, text: string): ChatMessage {
        return ChatMessage.createWithId(ChatMessage.ID++, type, text)
    }

    static deserialize(id: int, type: ChatMessageType, text: string): ChatMessage {
        return new ChatMessage(id, type, text)
    }

    static advanceIdPast(id: int): void {
        if (id >= ChatMessage.ID) {
            ChatMessage.ID = id + 1
        }
    }

    private static ID: int = 0
    private static createWithId(id: int, type: ChatMessageType, text: string): ChatMessage {
        return new ChatMessage(id, type, text)
    }

    replace(text: string): ChatMessage {
        return this.replace(this.type, text)
    }

    replace(type: ChatMessageType, text: string): ChatMessage {
        const result = ChatMessage.createWithId(this.id, type, text)
        // Copy all mutable fields
        result.surfaceId = this.surfaceId
        result.orderedSurfaceIds = this.orderedSurfaceIds
        result.imagePath = this.imagePath
        result.imageData = this.imageData
        result.audioPath = this.audioPath
        result.stream = this.stream
        result.textStream = this.textStream
        result.inboundTraffic = this.inboundTraffic
        result.outboundTraffic = this.outboundTraffic
        return result
    }

    replaceWithUI(surfaceId: string, rawCommands: string): ChatMessage {
        let result = this.replace(ChatMessageType.UISurface, rawCommands)
        result.surfaceId = surfaceId
        // Track workload surface in ordered list. Status surfaces are rendered
        // separately by MessageView — skip them to avoid double-rendering.
        if (!surfaceId.startsWith('chat-status-') && !result.orderedSurfaceIds.includes(surfaceId)) {
            result.orderedSurfaceIds = [...result.orderedSurfaceIds, surfaceId]
        }
        result.stream = this.stream
        return result
    }
}

@memo
export function Chat(loading: boolean, messages: ReadonlyArray<ChatMessage>,
    @memo_skip
    onSend: (text: string) => void,
    @memo_skip
    onStop: () => void,
    debugMode: boolean = false,
    simplifiedStatus: boolean = false,
    offset: number = 0,
    historyState?: MutableState<string[]>,
    @memo_skip
    onDrop?: (contentType: string, content: string, fileName?: string, mimeType?: string) => void,
    @memo_skip
    onCamera?: () => void,
    @memo_skip
    onRecord?: () => void,
    @memo_skip
    onStopRecording?: () => void,
    recordingState?: MutableState<RecorderState>,
    recordingLevelVersion?: MutableState<int>,
    recordingLevelRing?: LevelRing,
    recordingElapsedMs?: MutableState<number>,
): void {
    Column({
        transforms: translateAt(offset.toFloat()),
        color: Color.Transparent,
        focusable: true,
    }) {
        const imageOverlayKey = rememberMutableState<string>("")
        const messagesAdapter = rememberScrollAdapter(undefined, true)
        const topPadding = Platform.os == OS.Android || Platform.os == OS.IOS ? 114 : 90

        Scrollable(messagesAdapter, {
            clippable: true,
            contentGap: 6,
            color: Color.Transparent,
            widthPolicy: SizePolicy.Stretched,
            padding: indents(16, topPadding, 16, 14),
            orientation: Orientation.Vertical,
        }) {
            Selectable() {
                RepeatByArray<ChatMessage>(
                    messages,
                    (message: ChatMessage): int => message.id * 2 + (debugMode ? 1 : 0),
                    (message: ChatMessage) => { MessageView(message, debugMode, simplifiedStatus, imageOverlayKey) }
                )
            }
        }

        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(18, 0, 18, 20),
            color: Color.Transparent,
            foreground: Color.Transparent,
        }) {
            const input = rememberTextFieldState('')
            // Readline-style history navigation:
            // offset = 0: current editing line (not browsing history)
            // offset = 1: newest history entry (history[N-1])
            // offset = 2: second newest (history[N-2])
            // offset = N: oldest entry (history[0])
            const historyOffset = rememberMutableState<int>(0)
            const savedDraft = rememberMutableState<string>('')
            const hasText = rememberMutableState(false)
            const typingTimerId = rememberMutableState(0)
            const typingDispatcher = AmbientContext().getDispatcher()

            const handleSend = (textToSend?: string) => {
                if (loading) return
                const text = textToSend ?? input.text.trim()
                if (text.length === 0) return
                input.text = ''
                typingTimerId.value++
                hasText.value = false
                input.resetSelection()
                input.moveToBeginning(false)

                // Check if text is an image file path
                if (isImageFilePath(text) && onDrop !== undefined) {
                    // Route as dropped image file
                    const path: string = text
                    // Extract filename from path
                    const lastSlash = Math.max(path.lastIndexOf('/'), path.lastIndexOf('\\')).toInt()
                    const fileName = lastSlash >= 0 ? path.substring(lastSlash + 1) : path
                    onDrop('path', path, fileName, '')
                } else {
                    // Route as regular text message
                    onSend(text)
                }

                scheduleCallback(() => {
                    if (!Platform.isMobile()) {
                        input.focusable.focus()
                    }
                })
                // Reset navigation state after sending
                historyOffset.value = 0
                savedDraft.value = ''
            }

            // Read from live state when available to avoid stale closures
            const currentHistory = (): ReadonlyArray<string> | undefined => historyState?.value
            const canGoUp = (): boolean => {
                const h = currentHistory()
                if (h === undefined || h.length === 0) return false
                return historyOffset.value < h.length
            }
            const canGoDown = (): boolean => {
                return historyOffset.value > 0
            }

            // Get history entry for a given offset (1=newest, 2=second newest, etc.)
            const entryAtOffset = (offset: int, h: ReadonlyArray<string>): string => {
                return h[h.length - offset]
            }

            const isDragOver = rememberMutableState(false)

            Row({
                heightPolicy: SizePolicy.Wrapped,
                corners: RoundedCorners.Circle,
                padding: indents(2, 6, 8, 6),
                contentGap: 8,
                color: isDragOver.value
                    ? AmbientTheme().colors.base.primary.withAlpha(30)
                    : AmbientTheme().colors.background.surface,
                stroke: recordingState!.value === RecorderState.RECORDING
                    ? stroke((2 + Math.sin(recordingElapsedMs!.value / 400.0)).toInt(), Color.rgb(220, 60, 60))
                    : stroke(0, Color.Transparent),
                shadow: shadowBlur(Point.create(0f, 0f), 4, Color.Black.withAlpha(20)),
            }) {
                // Drag and drop handlers
                OnDragEnter((_event: PointerEvent) => {
                    isDragOver.value = true
                })
                OnDragLeave((_event: PointerEvent) => {
                    isDragOver.value = false
                })
                OnDrop((_event: PointerEvent, data: DropData<object> | undefined) => {
                    isDragOver.value = false
                    if (!onDrop || !data) return
                    if (data.type === DataType.Text) {
                        if (data.values.length > 0) {
                            onDrop('text', data.values[0] as string)
                        }
                    } else if (data.type === DataType.Path) {
                        if (data.values.length > 0) {
                            onDrop('path', data.values[0] as string)
                        }
                    } else if (data.type === DataType.WebData) {
                        if (data.values.length > 0) {
                            const wd = data.values[0] as WebData
                            onDrop('web', wd.name, wd.name, wd.type)
                        }
                    } else if (data.type === DataType.CustomData) {
                        if (data.values.length > 0) {
                            const cd = data.values[0] as CustomData
                            onDrop('custom', JSON.stringify(cd.data), cd.tag)
                        }
                    }
                })
                // @SuppressWarnings("redundant-non-null-assertion")
                if (recordingState!.value === RecorderState.RECORDING) {
                    CanvasCore({
                        widthPolicy: SizePolicy.Stretched,
                        height: 36,
                        color: Color.Transparent,
                        onClick: () => {
                            if (onStopRecording) onStopRecording()
                        },
                    }, (canvas: Canvas, rect: RoundedRectangle): void => {
                        const _v = recordingLevelVersion!.value
                        const levels = recordingLevelRing!.data
                        // @SuppressWarnings("redundant-non-null-assertion")
                        const sampleCount = recordingLevelRing!.length
                        const elapsed = recordingElapsedMs!.value
                        const progress = Math.min(elapsed / 30000.0, 1.0)
                        const w = rect.width
                        const h = rect.height
                        const centerY = h / 2f
                        const barWidth = 3f
                        const barGap = 2f
                        const barCount: int = Math.max(2, (w / (barWidth + barGap)).toInt()).toInt()

                        const paint = Paint.make()
                        paint.mode = PaintMode.FILL

                        if (sampleCount > 0) {
                        for (let i = 0; i < barCount; i++) {
                            const t: float = sampleCount > 1
                                ? i.toFloat() / (barCount - 1).toFloat()
                                : 0.0f
                            const pos: float = t * (sampleCount - 1).toFloat()
                            const idx: int = pos.toInt()
                            const frac: float = pos - idx.toFloat()
                            const idx2: int = idx + 1 < sampleCount ? idx + 1 : idx
                            const l1: float = idx >= 0 ? levels[idx].toFloat() : 0.0f
                            const l2: float = idx2 >= 0 ? levels[idx2].toFloat() : 0.0f
                            const smooth: float = frac * frac * (3f - 2f * frac)
                            const level: float = l1 + (l2 - l1) * smooth
                            const barHeight: float = Math.max(2f, Math.min(level * h * 3f, h - 4f)).toFloat()
                            const x: float = 4f + i.toFloat() * (barWidth + barGap)
                            const y: float = centerY - barHeight / 2f

                            const intensity = Math.min(level * 3f, 1.0f)
                            paint.color = Color.rgb(
                                (120 + intensity * 135).toInt(),
                                (100 * (1.0f - intensity)).toInt(),
                                (220 * (1.0f - intensity * progress)).toInt()
                            ).value
                            canvas.drawRect(x, y, x + barWidth, y + barHeight, paint)
                        }
                        }
                        paint.close()
                    })
                    Text(`${Math.max(30 - Math.floor(recordingElapsedMs!.value / 1000), 0)}s`, {
                        fontSize: 12,
                        color: AmbientTheme().colors.base.error,
                    })
                } else {
                    // Text input — full width
                    TextField(input, {
                        placeholderText: 'Ask me anything',
                        placeholderTextStyle: {
                            foreground: AmbientTheme().colors.foreground.level4
                        } as TextStyle,
                        oneline: true,
                        widthPolicy: SizePolicy.Stretched,
                        color: Color.Transparent,
                        foreground: AmbientTheme().colors.foreground.level1,
                        stroke: stroke(0, Color.Transparent),
                        onValueChanged: (value: string) => {
                            const hasContent = value.trim().length > 0
                            if (hasContent) {
                                hasText.value = true
                                const currentId = typingTimerId.value + 1
                                typingTimerId.value = currentId
                                typingDispatcher.setTimeout(() => {
                                    scheduleCallback(() => {
                                        if (typingTimerId.value === currentId) {
                                            hasText.value = false
                                        }
                                    })
                                }, 5000)
                            } else {
                                typingTimerId.value++
                                hasText.value = false
                            }
                        },
                        onAppear: () => {
                            if (!Platform.isMobile()) {
                                input.focusable.focus()
                            }
                        },
                        onValueCommitted: (text: string, reason: TextCommitReason) => {
                            if (reason == TextCommitReason.OnEnter) {
                                handleSend(text)
                            }
                        },
                    }) {
                        OnKeyDown((event: KeyboardEvent) => {
                            if (event.key == Key.Escape && loading) {
                                onStop()
                            }
                            if (event.key == Key.Up || event.key == Key.Down) {
                                const h = currentHistory()
                                // @SuppressWarnings("implicit-truthiness")
                                if (h && h.length > 0) {
                                    const isUp = event.key == Key.Up
                                    const offset = historyOffset.value

                                    if (isUp && offset < h.length) {
                                        if (offset === 0) {
                                            savedDraft.value = input.text
                                        }
                                        historyOffset.value = offset + 1
                                        input.text = entryAtOffset(offset + 1, h)
                                        input.moveToPosition(input.text.length)
                                    } else if (!isUp && offset > 0) {
                                        historyOffset.value = offset - 1
                                        if (offset - 1 === 0) {
                                            input.text = savedDraft.value
                                        } else {
                                            input.text = entryAtOffset(offset - 1, h)
                                        }
                                        input.moveToPosition(input.text.length)
                                    }
                                }
                            }
                        })
                    }
                }
                // Overlay icons — hidden while typing or recording
                // @SuppressWarnings("redundant-non-null-assertion")
                if (!hasText.value && !(recordingState!.value === RecorderState.RECORDING) && onRecord !== undefined) {
                    Container({
                        width: 24,
                        height: 24,
                        color: Color.Transparent,
                        corners: RoundedCorners.Circle,
                        focusable: false,
                        consumeEvents: true,
                        // @SuppressWarnings("redundant-non-null-assertion")
                        onClick: () => { onRecord!() },
                    }) {
                        IconByPathSVG(14, 'M52 33C54.2091 33 56 34.7909 56 37C56 51.1058 45.569 62.7728 32 64.7139V70C32 72.2091 30.2091 74 28 74C25.7909 74 24 72.2091 24 70V64.7139C10.431 62.7728 0 51.1058 0 37C0 34.7909 1.79086 33 4 33C6.20914 33 8 34.7909 8 37C8 48.0457 16.9543 57 28 57C39.0457 57 48 48.0457 48 37C48 34.7909 49.7909 33 52 33ZM28 0C36.2843 0 43 6.71573 43 15V37L42.9951 37.3867C42.79 45.4923 36.155 52 28 52C19.7157 52 13 45.2843 13 37V15C13 6.71573 19.7157 0 28 0ZM28 8C24.134 8 21 11.134 21 15V37C21 40.866 24.134 44 28 44C31.866 44 35 40.866 35 37V15C35 11.134 31.866 8 28 8Z', {
                            foreground: AmbientTheme().colors.foreground.level2,
                        })
                    }
                }
                // @SuppressWarnings("redundant-non-null-assertion")
                if (!hasText.value && !(recordingState!.value === RecorderState.RECORDING) && onCamera !== undefined) {
                    Container({
                        width: 24,
                        padding: indents(0, 0, 8, 0),
                        height: 24,
                        color: Color.Transparent,
                        corners: RoundedCorners.Circle,
                        focusable: false,
                        consumeEvents: true,
                        // @SuppressWarnings("redundant-non-null-assertion")
                        onClick: () => { onCamera!() },
                    }) {
                        IconByPathSVG(16, 'M48.6709 0.00878906C62.7202 0.364645 74 11.8649 74 26V48L73.9912 48.6709C73.6354 62.7202 62.1351 74 48 74H26C11.6406 74 0 62.3594 0 48V26C1.14162e-06 11.8649 11.2798 0.364644 25.3291 0.00878906L26 0H48L48.6709 0.00878906ZM26 7C15.5066 7 7 15.5066 7 26V48C7 58.4934 15.5066 67 26 67H48C58.4934 67 67 58.4934 67 48V26C67 15.5066 58.4934 7 48 7H26ZM37 21C45.8366 21 53 28.1634 53 37C53 45.8366 45.8366 53 37 53C28.1634 53 21 45.8366 21 37C21 28.1634 28.1634 21 37 21Z', {
                            foreground: AmbientTheme().colors.foreground.level2,
                        })
                    }
                }
                // History arrows — mobile only
                if (Platform.isMobile()) {
                    Container({
                        width: 24,
                        height: 24,
                        color: Color.Transparent,
                        corners: RoundedCorners.Circle,
                        focusable: false,
                        consumeEvents: true,
                        onClick: () => {
                            if (!canGoUp()) return
                            const h = currentHistory()!
                            const offset = historyOffset.value
                            if (offset === 0) {
                                savedDraft.value = input.text
                            }
                            historyOffset.value = offset + 1
                            input.text = entryAtOffset(offset + 1, h)
                            input.moveToPosition(input.text.length)
                        },
                    }) {
                        IconByPathSVG(12, SvgIcons.ArrowUp, {
                            foreground: canGoUp() ? AmbientTheme().colors.foreground.level2 : Color.Gray,
                        })
                    }
                    Container({
                        width: 24,
                        height: 24,
                        color: Color.Transparent,
                        corners: RoundedCorners.Circle,
                        focusable: false,
                        consumeEvents: true,
                        onClick: () => {
                            if (!canGoDown()) return
                            const h = currentHistory()!
                            const offset = historyOffset.value
                            historyOffset.value = offset - 1
                            if (offset - 1 === 0) {
                                input.text = savedDraft.value
                            } else {
                                input.text = entryAtOffset(offset - 1, h)
                            }
                            input.moveToPosition(input.text.length)
                        },
                    }) {
                        IconByPathSVG(12, SvgIcons.ArrowDown, {
                            foreground: canGoDown() ? AmbientTheme().colors.foreground.level2 : Color.Gray,
                        })
                    }
                }
                // Send / Stop button
                Button({
                    buttonView: ButtonViewType.Filled,
                    buttonShape: ButtonShapeType.Equal,
                    buttonSize: ButtonSizeType.Small,
                    color: AmbientTheme().colors.base.primary,
                    onPointerDown: () => {
                        if (loading) {
                            onStop()
                            scheduleCallback(() => {
                                if (!Platform.isMobile()) {
                                    input.focusable.focus()
                                }
                            })
                        // @SuppressWarnings("redundant-non-null-assertion")
                        } else if (recordingState!.value === RecorderState.RECORDING) {
                            onStopRecording!()
                        } else {
                            handleSend()
                        }
                    },
                }, () => {
                    if (loading) {
                        UseStyle({ color: AmbientTheme().colors.foreground.level4 })
                        Container({
                            width: 10,
                            height: 10,
                            corners: roundedCorners(2),
                            color: AmbientTheme().colors.background.surface
                        })
                    // @SuppressWarnings("redundant-non-null-assertion")
                    } else if (recordingState!.value === RecorderState.RECORDING) {
                        Container({
                            width: 10,
                            height: 10,
                            corners: roundedCorners(2),
                            color: AmbientTheme().colors.base.error,
                        })
                    } else {
                        IconByPathSVG(12, 'M20.414,11.9a2.009,2.009,0,0,1-2.834,0L12.5,6.82V20A2,2,0,0,1,8.5,20V6.82L3.42,11.9A2,2,0,0,1,.586,9.07L9.088.59a3.471,3.471,0,0,1,.29-.25c.01,0,.02,0,.02-.01a3.245,3.245,0,0,1,.32-.17c.01,0,.02-.01.03-.01A2.041,2.041,0,0,1,10.1.04h.02a1.83,1.83,0,0,1,.761,0h.02a2.041,2.041,0,0,1,.351.11c.01,0,.02.01.03.01a3.245,3.245,0,0,1,.32.17c0,.01.01.01.02.01a3.471,3.471,0,0,1,.29.25l8.5,8.48a2,2,0,0,1,0,2.83', {
                            foreground: AmbientTheme().colors.foreground.button,
                        })
                    }
                })
            }
            // Recording progress bar below input row
            // @SuppressWarnings("redundant-non-null-assertion")
            if (recordingState!.value === RecorderState.RECORDING) {
                const currentElapsed = recordingElapsedMs!.value
                const progress = Math.min(currentElapsed / 30000.0, 1.0)
                const pct = (progress * 100).toInt()
                Row({
                    widthPolicy: SizePolicy.Stretched,
                    height: 3,
                    padding: indents(20, 0, 20, 0),
                }) {
                    Container({
                        widthSpec: `${pct}%`,
                        height: 3,
                        color: AmbientTheme().colors.base.error,
                        corners: roundedCorners(1.5),
                    })
                }
            }
        }
        // Full-size image overlay on ctrl-click
        if (imageOverlayKey.value.length > 0) {
            Layer({ modal: true }) {
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    color: Color.rgba(0, 0, 0, 220),
                    alignment: Alignment.Center,
                    onClick: (_event: PointerEvent) => {
                        imageOverlayKey.value = ""
                    },
                }) {
                    const painter = getImagePainter(imageOverlayKey.value)
                    if (painter !== undefined) {
                        ImageCore(painter, {
                            imageFit: ImageFit.Contain,
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Stretched,
                        } as ImageStyle)
                    }
                }
            }
        }
    }
}

@memo
function MessageView(message: ChatMessage, debug: boolean, simplifiedStatus: boolean, @memo_skip imageOverlayKey: MutableState<string>) {
    // TODO Remove this, stream should not be a part of message
    let text = rememberMutableState(message.getDisplayText())
    // @SuppressWarnings("implicit-truthiness")
    if (message.ui && message.stream) {
        connectReaderToSurfaceManager(message.stream!)
    } else if (message.ui && message.restoreTraffic.length > 0) {
        // Replay saved surface traffic via stream reader
        const elements: jsonx.JsonElement[] = []
        const lines = message.restoreTraffic.split('\n')
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim()
            if (line.length === 0) continue
            try {
                elements.push(JSON.parseJsonElement(line))
            } catch (e) {
                console.error(`[MessageView] Failed to parse replay line: ${e}`)
            }
        }
        if (elements.length > 0) {
            const replayReader = new JsonElementArrayReader(elements)
            connectReaderToSurfaceManager(replayReader)
        }
    // @SuppressWarnings("implicit-truthiness")
    } else if (message.textStream) {
        text = rememberMutableState("" as string)
        rememberReader(() => message.textStream!, (next: string | undefined) => {
            if (next !== undefined) {
                text.value += next
                message.accumulatedText = text.value
            }
        })
    }
    MessageBubbleCollapsible(message, debug) {
        if (message.ui) {
            if (message.surfaceId != "") {
                if (message.surfaceId.startsWith('chat-status-')) {
                    // Status surface + workload surfaces added on demand by tools
                    Column({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                        contentGap: 0,
                        color: Color.Transparent,
                    }) {
                        RepeatByArray<string>(
                            message.orderedSurfaceIds,
                            (_sid: string, index: int): int => index,
                            (sid: string) => { SurfaceBox(sid) }
                        )
                        if (simplifiedStatus) {
                            SimplifiedStatusBadge(message.surfaceId, !!message.error, message.orderedSurfaceIds)
                        } else {
                            SurfaceBox(message.surfaceId)
                        }
                    }
                } else {
                    // Command surface with plugin surfaces
                    Column({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                        contentGap: 0,
                        color: Color.Transparent,
                    }) {
                        if (message.orderedSurfaceIds.length > 1) {
                            console.log(`[MessageView] Rendering message orderedSurfaceIds=[${message.orderedSurfaceIds.join(',')}]`)
                        }
                        RepeatByArray<string>(
                            message.orderedSurfaceIds,
                            (_sid: string, index: int): int => index,
                            (sid: string) => { SurfaceBox(sid) }
                        )
                    }
                }
            } else {
                // Waiting for surface creation
            }
        } else {
            if (text.value != "") {
                Row({
                    width: message.imageData.length > 0 ? 320.0 : undefined,
                    heightPolicy: SizePolicy.Wrapped,
                    contentAlignment: Alignment.StartCenter,
                    color: Color.Transparent
                }) {
                    Text(text.value, {
                        fontSize: 14,
                        horizontalAlignment: HorizontalAlignment.Center,
                        textOverflow: TextOverflow.Overflow,
                        color: Color.Transparent,
                        foreground: AmbientTheme().colors.foreground.level1,
                    })
                }
            }
        }
        if (message.imageData.length > 0) {
            const isExpanded = rememberMutableState(false)
            if (isExpanded.value) {
                Layer({ orderType: OrderType.OnTop, modal: true }) {
                    Container({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        color: Color.rgba(0, 0, 0, 230),
                        alignment: Alignment.Center,
                        onClick: (_event: PointerEvent): void => {
                            isExpanded.value = false
                        },
                    }) {
                        const painter = getImagePainter(message.imageData)
                        ImageCore(painter, {
                            imageFit: ImageFit.ScaleDown,
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Stretched,
                        } as ImageStyle)
                    }
                }
            }
            Container({
                width: 320,
                height: 240,
                corners: RoundedCorners.dp(12),
                clippable: true,
                color: Color.Transparent,
                onClick: (_event: PointerEvent): void => {
                    isExpanded.value = true
                },
            }) {
                const painter = getImagePainter(message.imageData)
                ImageCore(painter, {
                    imageFit: ImageFit.ScaleDown,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                } as ImageStyle)
                if (message.imagePath.length > 0) {
                    OnDoubleClick((_event: PointerEvent): void => {
                        try {
                            const data = Data.makeFromFileName(message.imagePath)
                            if (data !== undefined) {
                                // @SuppressWarnings("redundant-non-null-assertion")
                                systemClipboard().setImageData(data!)
                                console.log("[Chat] Image copied to clipboard via double-click")
                            }
                        } catch (e) {
                            console.error(`[Chat] Failed to copy image to clipboard: ${e}`)
                        }
                    })
                }
            }
        }
        if (message.audioPath.length > 0) {
            ArkAudioPlayer(message.audioPath)
        }
    }
}

@memo
function MessageBubbleCollapsible(message: ChatMessage, debug: boolean, @memo content: () => void) {
    if (message.user) {
        MessageBubble(message, debug, content)
    } else {
        Container({
            color: Color.Transparent,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            const shown = rememberMutableState(true)
            AnimatedVisibility(shown.value, {
                clippable: true,
                animateHeight: true,
                disposeOnHide: true,
                slide: Alignment.CenterTop,
            }) {
                UseStyle({ consumeEvents: false })
                MessageBubble(message, debug, content)
            }
            const rotation = rememberNumberTransition(shown.value, 300)
            IconByPathSVG(12, SvgIcons.ArrowDown, {
                alignment: Alignment.EndTop,
                foreground: AmbientTheme().colors.foreground.level2,
                transforms: rotateAt(Double.toFloat(90 - 90 * rotation.value)),
                onClick: (event: PointerEvent) => {
                    shown.value = !shown.value
                    event.consume()
                },
            })
        }
    }
}

@memo
function MessageBubble(message: ChatMessage, debug: boolean, @memo content: () => void) {
    Row({
        color: Color.Transparent,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentAlignment: message.type == ChatMessageType.Request
            ? Alignment.EndBottom
            : Alignment.StartBottom,
    }) {
        Column({
            widthSpec: message.hasDroppedFile ? undefined : message.getWidthSpec(),
            widthPolicy: message.hasDroppedFile ? SizePolicy.Wrapped : undefined,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 4,
            color: Color.Transparent,
        }) {
            // Bubble column
            Column({
                contentGap: 20,
                contentAlignment: message.type == ChatMessageType.Request
                    ? Alignment.EndCenter
                    : Alignment.StartCenter,
                widthSpec: message.hasDroppedFile ? undefined : '100%',
                widthPolicy: message.hasDroppedFile ? SizePolicy.Wrapped : undefined,
                heightPolicy: SizePolicy.Wrapped,
                // Request bubbles are rounded; so is an error — a flat tonal
                // rectangle with the text jammed against its top edge is what an
                // unstyled failure looks like, and a failure is exactly the message
                // that should not look like a rendering accident.
                corners: message.hasDroppedFile
                    ? undefined
                    : message.type == ChatMessageType.Request
                        ? RoundedCorners.dp(16)
                        : message.error
                            ? RoundedCorners.dp(14)
                            : undefined,
                // A message is a tonal container, not a surface: `background.surface`
                // and the canvas are two steps apart in the surface ladder, which at
                // the top of the ladder is a separation of dE 1.8..4.5 depending on
                // the hue -- below the threshold of perceptibility for the blues and
                // purples, so the bubble came and went with the theme. A container
                // sits a full tone band away (dE 14+) whatever the hue.
                color: message.hasDroppedFile
                    ? Color.Transparent
                    : message.user
                        ? AmbientTheme().colors.container.primary
                        : message.error
                            ? AmbientTheme().colors.container.error
                            : Color.Transparent,
                padding: message.hasDroppedFile
                    ? indents(0, 0)
                    : message.type == ChatMessageType.Request
                        ? indents(18, 12)
                        : message.type == ChatMessageType.UISurface
                            ? indents(0, 0)
                            : message.error
                                ? indents(18, 12)   // an error is a bubble, not a caption
                                : indents(18, 0, 18, 12),
            }) {
                content()
            }

            // Copy button row - aligned above bubble
            if (debug && message.isContentCopyable) {
                const context = AmbientContext()
                CopyButtonInToolbar(message, (textToCopy: string) => {
                    context.copyToClipboard(textToCopy);
                })
            }

            // Traffic copy buttons (IN/OUT)
            if (debug && (message.hasInboundTraffic || message.hasOutboundTraffic)) {
                TrafficCopyButtons(message)
            }

        }
    }
}

@memo
function CopyButtonInToolbar(message: ChatMessage, onCopy: (text: string) => void) {
    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: Color.Transparent,
        contentAlignment: message.user
            ? Alignment.EndCenter
            : Alignment.StartCenter,
        padding: indents(14, 4, 4, 0),
    }) {
        Container({
            width: 24,
            height: 24,
            color: Color.Transparent,
            corners: RoundedCorners.Circle,
            onClick: () => {
                const textToCopy = message.getCopyText()
                onCopy(textToCopy)
            },
        }) {
            IconByPathSVG(14, SvgIcons.Copy, {
                foreground: AmbientTheme().colors.foreground.level2,
            })
        }
    }
}

@memo
function TrafficCopyButtons(message: ChatMessage) {
    const context = AmbientContext()

    // In playground mode, hide outbound traffic to prevent API key exposure
    const isPlayground = Process.current().getEnv("STF_PROXY").length > 0

    Row({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 4,
        color: Color.Transparent,
        contentAlignment: message.user ? Alignment.EndCenter : Alignment.StartCenter,
        padding: indents(14, 4, 4, 0)
    }) {
        // Inbound traffic copy button (green)
        if (message.hasInboundTraffic) {
            Container({
                width: 24,
                height: 24,
                color: Color.Transparent,
                corners: RoundedCorners.Circle,
                onClick: () => {
                    const text = message.getInboundTrafficText()
                    if (text != "") {
                        context.copyToClipboard(text)
                    }
                }
            }) {
                IconByPathSVG(14, SvgIcons.Copy, {
                    foreground: AmbientTheme().colors.special.success
                })
            }
        }

        // Outbound traffic copy button (blue) - hidden in playground mode to protect API key
        if (!isPlayground && message.hasOutboundTraffic) {
            Container({
                width: 24,
                height: 24,
                color: Color.Transparent,
                corners: RoundedCorners.Circle,
                onClick: () => {
                    const text = message.getOutboundTrafficText()
                    if (text != "") {
                        context.copyToClipboard(text)
                    }
                }
            }) {
                IconByPathSVG(14, SvgIcons.Copy, {
                    foreground: AmbientTheme().colors.special.info
                })
            }
        }
    }
}

@memo
function SimplifiedStatusBadge(surfaceId: string, hasError: boolean, orderedSurfaceIds: string[]): void {
    if (hasError) {
        const theme = AmbientTheme()
        Row({
            contentGap: 6,
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Wrapped,
            padding: indents(5, 10),
            alignment: Alignment.Center,
            corners: roundedCorners(12),
            color: theme.colors.background.surface,
        }) {
            IconByPathSVG(14, SvgIcons.Error, {
                foreground: Color.rgb(239, 68, 68),
            })
            Text("Error", {
                fontSize: 11,
                color: theme.colors.foreground.level2,
            })
        }
        return
    }

    const isIdle = rememberMutableState<boolean>(true)

    // Animator as debounced timer: each update restarts 3s countdown, onEnd sets idle
    let animatorRef: StateAnimator<int, number> | undefined = undefined
    const animator = rememberAnimator<int, number>(
        0,
        (cycle: int): TimeAnimation<number> => {
            if (cycle > 0) {
                return numberAnimation(
                    {
                        duration: 3000,
                        easing: Easing.EaseInOut,
                        onEnd: (): void => {
                            console.log(`[StatusBadge] ${surfaceId} -> Idle (3s debounce)`)
                            isIdle.value = true
                            const currentAnimator = animatorRef
                            if (currentAnimator !== undefined) {
                                currentAnimator.parameter = 0
                            }
                        },
                    },
                    14.0,
                    4.0,
                )
            }
            return smoothAnimation(2000, 5.0, 7.0)
        },
    )
    animatorRef = animator

    // Mutable set of surface IDs to watch — updated on each re-evaluation as DSL surfaces are added
    const watchedIds = remember<Set<string>>(() => new Set<string>())
    const statusSurfaceId = surfaceId
    watchedIds.clear()
    watchedIds.add(surfaceId)
    watchedIds.add(statusSurfaceId)
    for (const id of orderedSurfaceIds) {
        watchedIds.add(id)
    }

    const mgr = currentSurfaceManager()
    const onUpdate = (updatedId: string): void => {
        if (watchedIds.has(updatedId)) {
            console.log(`[StatusBadge] ${surfaceId} -> Working (${updatedId} updated)`)
            isIdle.value = false
            animator.parameter = animator.parameter + 1
        }
    }

    rememberDisposable((): void => {
        console.log(`[StatusBadge] ${surfaceId} registering global listener, watching: ${Array.from(watchedIds).join(',')}`)
        mgr.addGlobalUpdateListener(onUpdate)
    }, (_: void | undefined) => {
        mgr.removeGlobalUpdateListener(onUpdate)
    })

    Row({
        contentGap: 6,
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Wrapped,
        padding: indents(5, 10),
        alignment: Alignment.Center,
        corners: roundedCorners(12),
        color: AmbientTheme().colors.background.surface,
    }) {
        Container({
            width: animator.value,
            height: animator.value,
            corners: RoundedCorners.dp(animator.value / 2.0),
            color: isIdle.value
                ? Color.rgb(100, 180, 100)
                : Color.rgb(59, 130, 246),
        })
        Text(isIdle.value ? "Idle" : "Working", {
            fontSize: 11,
            color: AmbientTheme().colors.foreground.level2,
        })
    }
}

@memo
export function SurfaceBox(surfaceId: string): void {
    Container({
        // padding: indents(4),
        color: Color.Transparent,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        minHeight: 48,
        foreground: Color.Black,
        // TODO Set default font size
    }) {
        Surface(surfaceId)
    }
}
