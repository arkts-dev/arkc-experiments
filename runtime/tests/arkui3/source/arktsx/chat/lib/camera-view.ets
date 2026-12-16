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
    mutableState,
    scheduleCallback,
    getCurrentStateManager,
    setCurrentStateManager,
    remember,
    rememberDisposable,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import {
    Alignment,
    AmbientTheme,
    CanvasCore,
    Color,
    Column,
    Container,
    IconByPathSVG,
    ImageCore,
    ImageFit,
    ImagePainter,
    ImageStyle,
    Layer,
    OrderType,
    RoundedCorners,
    Row,
    SizePolicy,
    Text,
    TextField,
    TextStyle,
    ToastHost,
    ToastState,
    ZStack,
    indents,
    makeSkoalaImagePainter,
    rememberTextFieldState,
    SvgIcons,
    WindowContext,
} from 'arktsx.ui'
import { CAMERA_SHADER_WATER_RIPPLE, CAMERA_SHADER_CHROMATIC,
         CAMERA_SHADER_EDGE_GLOW, CAMERA_SHADER_INK_WASH,
         compileCameraEffect, ShaderEffectOverlay,
         cameraEffectLabel } from 'arktsx.ui'
import { pointer } from '@koalaui/interop'
import { Canvas, Paint, PaintMode, RoundedRectangle, FontStyle, Image as SkiaImage, ColorType, ColorAlphaType, ImageInfo, ColorInfo, ColorSpace, Data, EncodedImageFormat, Extension, VideoTexture, DirectContext, Redrawer, Platform, PointerEvent } from 'arktsx.graphics'
import { DirectBuffer, Dispatcher, PipeWaiter, Process } from 'arktsx.io'
import { Libc } from 'arktsx.libc'
import { Camera, openCamera, isValidDevicePath, FrameData, getCameraDevices, CameraInfo, CameraPosition } from 'arktsx.camera'
import { QrScanner, DecodeHints, Interrupter } from 'arktsx.qr'
import { ObjectClassifier } from 'arktsx.cv'
import { AudioClient } from 'arktsx.audio-client'
import { isSettingsQr } from './config'
import { GazeController, StartGaze, GazeOptions, GazeMode, OnWink, OnBlink, OnNod, OnShakeRight, OnShakeLeft, WinkSide, GazeEvent, WinkGazeEvent } from 'arktsx.gaze'

const QR_SCAN_TIMEOUT_MS: int = 500

// Upper bound for waiting on the inference worker during stop(); only reached
// if the worker died mid-task. See releaseObjectPipelineWhenIdle().
const OBJECT_QUIESCE_TIMEOUT_MS: long = 3000

class ScanTimeLimit implements Interrupter {
    private deadline: long = 0
    start(): void {
        this.deadline = Date.now() + QR_SCAN_TIMEOUT_MS
    }
    shallStop(): boolean {
        return Date.now() >= this.deadline
    }
}

// Chinese mobile payment code detection
// WeChat Pay: 18-digit pure numeric, prefixes 10-15
// Alipay: 16-24 digit strings, prefixes 25-30
// WeChat contact: https://u.wechat.com/... URLs
// WeChat Pay transfer: wxp://... URLs
enum PaymentCodeType {
    UNKNOWN,
    WECHAT,
    ALIPAY,
    WECHAT_CONTACT,
    WECHAT_PAY_URL,
    ALIPAY_TRANSFER,
}

const WECHAT_CONTACT_PREFIX = "https://u.wechat.com/"
const WXP_PREFIX = "wxp://"
const ALIPAY_TRANSFER_PREFIX = "https://qr.alipay.com/"

function detectPaymentCode(text: string): PaymentCodeType {
    if (text.startsWith(WECHAT_CONTACT_PREFIX)) return PaymentCodeType.WECHAT_CONTACT
    if (text.startsWith(WXP_PREFIX)) return PaymentCodeType.WECHAT_PAY_URL
    if (text.startsWith(ALIPAY_TRANSFER_PREFIX)) return PaymentCodeType.ALIPAY_TRANSFER
    if (text.length < 16 || text.length > 24) return PaymentCodeType.UNKNOWN
    for (let i = 0; i < text.length; i++) {
        const c = text.charCodeAt(i)
        if (c < 48 || c > 57) return PaymentCodeType.UNKNOWN
    }
    const prefix2: int = (text.charCodeAt(0) - 48) * 10 + (text.charCodeAt(1) - 48)
    if (text.length === 18 && prefix2 >= 10 && prefix2 <= 15) return PaymentCodeType.WECHAT
    if (prefix2 >= 25 && prefix2 <= 30) return PaymentCodeType.ALIPAY
    return PaymentCodeType.UNKNOWN
}

function paymentCodeLabel(type: PaymentCodeType): string {
    if (type === PaymentCodeType.WECHAT) return "WeChat Pay"
    if (type === PaymentCodeType.ALIPAY) return "Alipay"
    if (type === PaymentCodeType.WECHAT_CONTACT) return "WeChat"
    if (type === PaymentCodeType.WECHAT_PAY_URL) return "WeChat Transfer"
    if (type === PaymentCodeType.ALIPAY_TRANSFER) return "Alipay Transfer"
    return ""
}

function extractWechatUserId(text: string): string {
    return text.substring(WECHAT_CONTACT_PREFIX.length)
}

function isValidAmount(text: string): boolean {
    const dot: int = text.indexOf('.')
    if (dot < 0) return text.length > 0 && isAllDigits(text)
    if (dot === 0) return false
    const before: string = text.substring(0, dot)
    const after: string = text.substring(dot + 1)
    return before.length > 0 && isAllDigits(before) && after.length > 0 && after.length <= 2 && isAllDigits(after)
}

function isAllDigits(text: string): boolean {
    for (let i = 0; i < text.length; i++) {
        const c = text.charCodeAt(i)
        if (c < 48 || c > 57) return false
    }
    return true
}

// Redact payment codes for logging — show type and first/last few chars only
export function redactQrForLog(text: string): string {
    const pt = detectPaymentCode(text)
    if (pt === PaymentCodeType.UNKNOWN) return text
    const label = paymentCodeLabel(pt)
    if (text.length <= 8) return `[${label}] ${text}`
    return `[${label}] ${text.substring(0, 4)}...${text.substring(text.length - 4)}`
}

export { PaymentCodeType, detectPaymentCode, paymentCodeLabel }

export const QR_SCAN_PREFIX: string = "arkui3-qr:"

export function isQrScan(text: string): boolean {
    return text.startsWith(QR_SCAN_PREFIX)
}

// Structured QR code classification as JSON.
// Produces a consistent schema the LLM can parse and route on.
export function classifyQrCode(qrText: string, amount?: string): string {
    const pt = detectPaymentCode(qrText)
    const safeCode: string = qrText.length > 8
        ? qrText.substring(0, 4) + "..." + qrText.substring(qrText.length - 4)
        : qrText

    const root: jsonx.JsonElement = new jsonx.JsonElement()
    root.setElement("schema", jsonx.JsonElement.createString("qr-scan-v1"))

    if (pt === PaymentCodeType.WECHAT) {
        root.setElement("type", jsonx.JsonElement.createString("payment_code"))
        root.setElement("provider", jsonx.JsonElement.createString("wechat"))
        root.setElement("label", jsonx.JsonElement.createString("WeChat Pay"))
        root.setElement("code", jsonx.JsonElement.createString(safeCode))
        if (amount !== undefined && amount.length > 0) root.setElement("amount", jsonx.JsonElement.createString(amount))
        return QR_SCAN_PREFIX + JSON.stringifyJsonElement(root)
    }
    if (pt === PaymentCodeType.ALIPAY) {
        root.setElement("type", jsonx.JsonElement.createString("payment_code"))
        root.setElement("provider", jsonx.JsonElement.createString("alipay"))
        root.setElement("label", jsonx.JsonElement.createString("Alipay"))
        root.setElement("code", jsonx.JsonElement.createString(safeCode))
        if (amount !== undefined && amount.length > 0) root.setElement("amount", jsonx.JsonElement.createString(amount))
        return QR_SCAN_PREFIX + JSON.stringifyJsonElement(root)
    }
    if (pt === PaymentCodeType.WECHAT_PAY_URL) {
        root.setElement("type", jsonx.JsonElement.createString("transfer"))
        root.setElement("provider", jsonx.JsonElement.createString("wechat"))
        root.setElement("label", jsonx.JsonElement.createString("WeChat Transfer"))
        root.setElement("url", jsonx.JsonElement.createString(qrText))
        if (amount !== undefined && amount.length > 0) root.setElement("amount", jsonx.JsonElement.createString(amount))
        return QR_SCAN_PREFIX + JSON.stringifyJsonElement(root)
    }
    if (pt === PaymentCodeType.ALIPAY_TRANSFER) {
        root.setElement("type", jsonx.JsonElement.createString("transfer"))
        root.setElement("provider", jsonx.JsonElement.createString("alipay"))
        root.setElement("label", jsonx.JsonElement.createString("Alipay Transfer"))
        root.setElement("url", jsonx.JsonElement.createString(qrText))
        if (amount !== undefined && amount.length > 0) root.setElement("amount", jsonx.JsonElement.createString(amount))
        return QR_SCAN_PREFIX + JSON.stringifyJsonElement(root)
    }
    if (pt === PaymentCodeType.WECHAT_CONTACT) {
        root.setElement("type", jsonx.JsonElement.createString("contact"))
        root.setElement("provider", jsonx.JsonElement.createString("wechat"))
        root.setElement("label", jsonx.JsonElement.createString("WeChat"))
        root.setElement("userId", jsonx.JsonElement.createString(extractWechatUserId(qrText)))
        root.setElement("url", jsonx.JsonElement.createString(qrText))
        return QR_SCAN_PREFIX + JSON.stringifyJsonElement(root)
    }
    // Generic QR (URL or text)
    const isUrl: boolean = qrText.startsWith("http://") || qrText.startsWith("https://")
    root.setElement("type", jsonx.JsonElement.createString(isUrl ? "url" : "text"))
    root.setElement("label", jsonx.JsonElement.createString("QR Code"))
    root.setElement("content", jsonx.JsonElement.createString(qrText))
    return QR_SCAN_PREFIX + JSON.stringifyJsonElement(root)
}

const BEEP_SAMPLE_RATE: int = 44100
const BEEP_NUM_SAMPLES: int = BEEP_SAMPLE_RATE * 350 / 1000  // 350ms
const BEEP_BUF_SIZE: int = BEEP_NUM_SAMPLES * 2               // 16-bit mono

let cachedBeepBuf: DirectBuffer | undefined = undefined

function ensureBeepBuffer(): DirectBuffer {
    if (cachedBeepBuf === undefined) {
        const buf: DirectBuffer = new DirectBuffer(BEEP_BUF_SIZE)
        const frequency: double = 3500.0
        for (let i: int = 0; i < BEEP_NUM_SAMPLES; i++) {
            const t: double = i.toDouble() / BEEP_SAMPLE_RATE.toDouble()
            const sample: double = Math.sin(2.0 * Math.PI * frequency * t) * 0.5
            const val: int = (sample * 32767.0).toInt()
            buf.writeInt16(i * 2, val)
        }
        cachedBeepBuf = buf
    }
    return cachedBeepBuf!
}

function cameraPositionLabel(position: CameraPosition, id: string): string {
    if (position === CameraPosition.FRONT) return "Front"
    if (position === CameraPosition.BACK) return "Back"
    return id
}


const MOBILENET_PARAM = "../cv/models/mobilenetv2.param"
const MOBILENET_BIN = "../cv/models/mobilenetv2.bin"
const MOBILENET_LABELS = "../cv/models/mobilenet_labels.txt"

export class CameraPreviewState {
    private dispatcher: Dispatcher
    private inferenceDispatcher: Dispatcher | undefined = undefined
    private previewWidth: int = 640
    private previewHeight: int = 480
    private useGpuRendering: boolean
    private active: boolean = false
    private camera: Camera | undefined = undefined
    private redrawer: Redrawer | undefined = undefined
    private frameCount: int = 0
    private cachedImageInfo: ImageInfo | undefined = undefined
    private frameBufIdx: int = 0
    private frameBufs: DirectBuffer[] = []
    private frameDataWrappers: Data[] = []
    private lastImage: SkiaImage | undefined = undefined
    private captureBuf: DirectBuffer | undefined = undefined
    private videoTexture: VideoTexture | undefined = undefined
    private pendingCapture: boolean = false
    private capturedJpeg: DirectBuffer | undefined = undefined
    private scanning: boolean = false
    private scanHints: DecodeHints | undefined = undefined
    private qrScanner: QrScanner = new QrScanner()
    private beepPlayer: AudioClient | undefined = undefined
    private scanBuf: DirectBuffer | undefined = undefined
    private scanBufSize: int = 0
    private devicePath: string = ""
    private devices: CameraInfo[] = []
    readonly gazeController: GazeController
    readonly eyeTrackingEnabled: MutableState<boolean> = mutableState<boolean>(true)
    private objectClassifier: ObjectClassifier = new ObjectClassifier()
    private objectModelLoaded: boolean = false
    private objectScanBuf: DirectBuffer | undefined = undefined
    private objectScanBufSize: int = 0
    readonly objectLabel: MutableState<string> = mutableState<string>("")
    private objectLastRun: long = 0
    // Cross-thread busy flag for the object classifier: set on the UI thread
    // before enqueueing, cleared in the worker task's finally — stop() waits
    // for it before freeing the model and scan buffer.
    private objectProcessing: AtomicInt = new AtomicInt(0)
    // Token bumped on every stop()/start() so a deferred release can tell
    // whether the session it was scheduled for is still the current one.
    private stopGeneration: int = 0

    painter: MutableState<ImagePainter | undefined>
    isActive: MutableState<boolean>
    isCapturing: MutableState<boolean>
    frameVersion: MutableState<int>
    qrResult: MutableState<string>
    error: MutableState<string>
    mirrored: MutableState<boolean>
    cameraPositionLabel: MutableState<string>
    canSwitchCamera: MutableState<boolean>

    constructor(
        dispatcher: Dispatcher,
        painter: MutableState<ImagePainter | undefined>,
        isActive: MutableState<boolean>,
        isCapturing: MutableState<boolean>,
        frameVersion: MutableState<int>,
        qrResult: MutableState<string>,
        error: MutableState<string>,
        mirrored: MutableState<boolean>,
        cameraPositionLabel: MutableState<string>,
        canSwitchCamera: MutableState<boolean>,
        windowContext: WindowContext,
        useGpuRendering: boolean = false,
    ) {
        // On Android and OHOS the ncnn models ship as bundled assets (APK
        // assets / rawfile assets.zip) and are extracted at startup; the
        // runtime glue points ARKUI3_ASSETS_DIR there. On desktop they are
        // read straight from the checkout.
        const assetsDir = Process.current().getEnv("ARKUI3_ASSETS_DIR")
        const modelDir = assetsDir.length > 0 ? assetsDir + "/models" : "../cv/models"
        this.gazeController = StartGaze(new GazeOptions("", GazeMode.IRIS, 640, 480, modelDir), windowContext)
        this.gazeController.setMirrored(mirrored.value)
        this.dispatcher = dispatcher
        this.painter = painter
        this.isActive = isActive
        this.isCapturing = isCapturing
        this.frameVersion = frameVersion
        this.qrResult = qrResult
        this.error = error
        this.mirrored = mirrored
        this.cameraPositionLabel = cameraPositionLabel
        this.canSwitchCamera = canSwitchCamera
        this.useGpuRendering = useGpuRendering
    }

    // Dedicated dispatcher for CV inference (face detect, gaze, object classify)
    // so the heavy ncnn models don't block the main dispatcher's chat/UI work.
    private inferenceDispatcherOrMain(): Dispatcher {
        if (this.inferenceDispatcher === undefined) {
            const pipeWaiter = PipeWaiter.create()
            if (pipeWaiter !== undefined) {
                const inference = new Dispatcher(pipeWaiter, undefined, undefined)
                // Bind the app's state manager to the inference worker, the same way
                // the framework does for the main dispatcher. Without it
                // getCurrentStateManager() throws on that thread, so scheduleCallback()
                // from inference callbacks would fail. This runs on the main thread, and
                // timers with equal expiration fire in insertion order, so this is queued
                // ahead of any inference work scheduled by our callers below.
                const manager = getCurrentStateManager()
                inference.setTimeout(() => {
                    setCurrentStateManager(manager)
                    console.log("[Camera] inference worker bound to app state manager")
                }, 0)
                this.inferenceDispatcher = inference
            } else {
                // Fall back to the main dispatcher, already seeded by the framework.
                this.inferenceDispatcher = this.dispatcher
            }
        }
        return this.inferenceDispatcher!
    }

    private ensureImageInfo(width: int, height: int): ImageInfo {
        if (this.cachedImageInfo === undefined) {
            this.cachedImageInfo = new ImageInfo(
                new ColorInfo(ColorType.RGBA_8888, ColorAlphaType.OPAQUE, ColorSpace.makeSRGB()),
                width,
                height
            )
        }
        return this.cachedImageInfo!
    }

    private playBeep(): void {
        if (this.beepPlayer === undefined) {
            this.beepPlayer = new AudioClient()
        }
        const player = this.beepPlayer!
        this.dispatcher.setTimeoutAsync(async (): Promise<void> => {
            // The beep task can run after stop() closed the player; the guard
            // keeps it from touching a freed native AudioClient.
            if (!this.active) return
            player.playPcm(ensureBeepBuffer(), BEEP_BUF_SIZE, BEEP_SAMPLE_RATE, 1)
        }, 0)
    }

    private getScanHints(): DecodeHints {
        if (this.scanHints === undefined) {
            const hints: DecodeHints = new DecodeHints()
            hints.tryHarder = true
            hints.alsoInverted = false
            hints.maxRotations = 1
            hints.maxTriples = 5
            hints.thresholdSpread = 10
            hints.allowUpscale = true
            hints.upscaleFactor = 4
            this.scanHints = hints
        }
        return this.scanHints!
    }

    start(redrawer: Redrawer, devicePath: string, gpuContext?: DirectContext, gpuPeer?: pointer, gpuFrame?: pointer): void {
        if (this.active) {
            this.stop()
        }
        if (this.error.value.length > 0) {
            return
        }
        if (!isValidDevicePath(devicePath)) {
            this.error.value = "Invalid camera device"
            return
        }
        console.log(`[Camera] Starting preview on ${devicePath}`)
        this.redrawer = redrawer

        // Lock screen orientation to prevent rotation issues with camera
        redrawer.requestOrientationLock(true)
        const cam = openCamera(devicePath, this.previewWidth, this.previewHeight)
        if (cam === undefined) {
            this.error.value = "Failed to open camera. Check permissions and that no other app is using the camera."
            return
        }
        this.camera = cam
        this.camera!.setMirrorFilter(!this.mirrored.value)
        this.gazeController.setMirrored(this.mirrored.value)
        // A previous session's deferred object-pipeline release (see stop())
        // must not free resources this new session is about to reuse; bumping
        // the generation token cancels it. resume() re-arms the gaze controller
        // after a previous stop() paused it.
        this.stopGeneration = this.stopGeneration + 1
        this.gazeController.resume()
        this.active = true
        this.isActive.value = true
        this.devicePath = devicePath
        this.devices = getCameraDevices()
        this.refreshDeviceInfo()

        // Update dimensions from camera (may differ due to sensor rotation)
        this.previewWidth = cam.width
        this.previewHeight = cam.height

        const frameSize = this.previewWidth * this.previewHeight * 4
        for (let i: int = 0; i < 2; i++) {
            this.frameBufs.push(new DirectBuffer(frameSize))
        }

        // GPU VideoTexture creation (must run on main thread via scheduleCallback)
        if (this.useGpuRendering && gpuContext !== undefined && gpuPeer !== undefined && gpuFrame !== undefined) {
            const ctx = gpuContext
            // @SuppressWarnings("redundant-non-null-assertion")
            const peer = gpuPeer!
            // @SuppressWarnings("redundant-non-null-assertion")
            const frame = gpuFrame!
            const texW = this.previewWidth
            const texH = this.previewHeight
            scheduleCallback(() => {
                if (!this.active) return
                try {
                    this.videoTexture = VideoTexture.create(ctx, texW, texH, peer, frame)
                    console.log(`[Camera] GPU rendering path initialized ${texW}x${texH}`)
                } catch (e) {
                    console.log(`[Camera] GPU init failed: ${e}, falling back to CPU path`)
                }
            })
        }

        // Start streaming, then drive polling on main thread via scheduleCallback
        const rc = cam.startStream()
        if (rc !== 0) {
            this.active = false
            this.isActive.value = false
            cam.close()
            this.camera = undefined
            return
        }

        this.pollOnMainThread()
    }

    private pollSeq: int = 0
    private pollOnMainThread(): void {
        if (!this.active) return
        const cam = this.camera
        if (cam === undefined) return
        this.pollSeq++
        const seq = this.pollSeq

        try {
            if (seq <= 10 || seq % 300 === 0) {
                console.log(`[Camera] poll #${seq}: start`)
            }
            const frame = cam.tryReadFrame()
            if (frame !== undefined) {
                if (seq <= 10 || seq % 300 === 0) {
                    console.log(`[Camera] poll #${seq}: got frame ${frame.width}x${frame.height}`)
                }
                this.onPreviewFrame(frame)
            } else {
                if (seq <= 10) {
                    console.log(`[Camera] poll #${seq}: no frame`)
                }
            }
        } catch (e) {
            console.error(`[Camera] poll #${seq} error: ${e}`)
        }

        if (this.active) {
            scheduleCallback(() => {
                this.pollOnMainThread()
            })
        }
    }

    private capturedCallback: ((jpegBuf: DirectBuffer) => void) | undefined = undefined

    private onPreviewFrame(frame: FrameData): void {
        if (!this.active) return
        this.frameCount++
        if (this.frameCount <= 5 || this.frameCount % 300 === 0) {
            console.log(`[Camera] onPreviewFrame #${this.frameCount} ${frame.width}x${frame.height}`)
        }
        const frameSize = frame.width * frame.height * 4

        if (this.videoTexture !== undefined) {
            this.onPreviewFrameGpu(frame, frameSize)
        } else {
            this.onPreviewFrameCpu(frame, frameSize)
        }

        // Check if capture completed
        if (this.capturedJpeg !== undefined && this.capturedCallback !== undefined) {
            const buf = this.capturedJpeg!
            this.capturedJpeg = undefined
            const cb = this.capturedCallback!
            this.capturedCallback = undefined
            this.active = false
            this.stop()
            cb(buf)
        }

        // Non-blocking QR detection — enqueue latest frame for scanning
        if (this.frameCount % 5 === 0 && this.active && this.qrResult.value.length === 0) {
            this.enqueueFrameForScan(frame)
        }

        // Face/eye detection — GazeController.processFrame applies
        // options.frameStride and its own busy-flag, bounding GPU load.
        if (this.active && this.eyeTrackingEnabled.value) {
            this.gazeController.processFrame(frame)
        }

        // Object description — throttled to ~2.5s
        if (this.active) {
            const now = Date.now()
            if (now - this.objectLastRun > 2500) {
                this.objectLastRun = now
                this.enqueueObjectDetect(frame)
            }
        }
    }

    private onPreviewFrameGpu(frame: FrameData, frameSize: int): void {
        this.videoTexture!.updateFrameFromPointer(frame.data.address(), frameSize)
        if (this.pendingCapture) {
            if (this.captureBuf === undefined) {
                this.captureBuf = new DirectBuffer(frameSize)
            }
            Libc.memoryCopy(this.captureBuf!.address(), frameSize, frame.data.address(), frameSize)
            this.pendingCapture = false
            const encoded = SkiaImage.encodeRgbaToJpeg(this.captureBuf!.address(), this.previewWidth, this.previewHeight, 90)
            const size = encoded.size
            const buf = new DirectBuffer(size)
            Libc.memoryCopy(buf.address(), size, encoded.writableData(), size)
            encoded.close()
            this.capturedJpeg = buf
        }
        const vt = this.videoTexture!
        const image = vt.getImage()
        // @SuppressWarnings("constant-condition")
        if (image !== undefined) {
            const prev = this.lastImage
            this.lastImage = image
            this.painter.value = makeSkoalaImagePainter(image)
            this.frameVersion.value = this.frameVersion.value + 1
            if (prev !== undefined) prev.close()
        } else {
            if (this.frameCount <= 5) {
                console.log(`[Camera] onPreviewFrameGpu #${this.frameCount}: getImage returned undefined`)
            }
        }
    }

    private onPreviewFrameCpu(frame: FrameData, frameSize: int): void {
        const info = this.ensureImageInfo(frame.width, frame.height)

        const idx = this.frameBufIdx % this.frameBufs.length
        let data: Data
        if (idx < this.frameDataWrappers.length) {
            data = this.frameDataWrappers[idx]
        } else {
            const buf = this.frameBufs[idx]
            data = Data.makeWithoutCopy(buf.address(), frameSize)
            this.frameDataWrappers.push(data)
        }
        Libc.memoryCopy(this.frameBufs[idx].address(), frameSize, frame.data.address(), frameSize)
        if (this.qrResult.value.length === 0) {
            this.drawScanOverlay(this.frameBufs[idx], frame.width, frame.height)
        }
        const image = SkiaImage.makeRasterData(info, data, frame.width * 4)
        // @SuppressWarnings("constant-condition")
        if (image !== undefined) {
            const prev = this.lastImage
            this.lastImage = image
            this.painter.value = makeSkoalaImagePainter(image)
            this.frameVersion.value = this.frameVersion.value + 1
            if (prev !== undefined) prev.close()
            this.frameBufIdx = idx + 1
        }
    }


    private scanAttempts: int = 0
    private pendingScanBuf: DirectBuffer | undefined = undefined
    private pendingScanW: int = 0
    private pendingScanH: int = 0
    private hasPendingScan: boolean = false

    private enqueueFrameForScan(frame: FrameData): void {
        if (this.qrResult.value.length > 0) return
        const width = frame.width
        const height = frame.height
        const rgbaSize: int = width * height * 4
        if (this.scanBuf === undefined || this.scanBufSize < rgbaSize) {
            if (this.scanBuf !== undefined) this.scanBuf!.close()
            this.scanBuf = new DirectBuffer(rgbaSize)
            this.scanBufSize = rgbaSize
        }
        Libc.memoryCopy(this.scanBuf!.address(), rgbaSize, frame.data.address(), rgbaSize)
        this.pendingScanBuf = this.scanBuf!
        this.pendingScanW = width
        this.pendingScanH = height
        this.hasPendingScan = true
        if (!this.scanning) {
            this.startNextScan()
        }
    }

    private startNextScan(): void {
        if (!this.hasPendingScan || this.pendingScanBuf === undefined) return
        if (this.qrResult.value.length > 0) return
        this.scanning = true
        this.hasPendingScan = false
        this.scanAttempts++
        const scanBuf: DirectBuffer = this.pendingScanBuf!
        const width: int = this.pendingScanW
        const height: int = this.pendingScanH
        const hints = this.getScanHints()

        this.dispatcher.setTimeoutAsync(async (): Promise<void> => {
            if (!this.active) {
                this.scanning = false
                return
            }
            const timeLimit = new ScanTimeLimit()
            timeLimit.start()
            this.qrScanner.interrupter = timeLimit
            const t0: number = Date.now().toDouble()
            try {
                const result = this.qrScanner.scanFromRgbaWithHints(scanBuf, width, height, -1, 0, hints)
                const elapsed: int = (Date.now().toDouble() - t0).toInt()
                if (result !== undefined && result.text.length > 0) {
                    console.log("[QR-SCAN] Decoded in " + elapsed.toString() + "ms: " + redactQrForLog(result.text))
                    this.playBeep()
                    this.active = false
                    scheduleCallback(() => {
                        this.qrResult.value = result.text
                    })
                } else {
                    console.error("[QR-SCAN] Attempt " + this.scanAttempts.toString() + " not found in " + elapsed.toString() + "ms")
                }
            } catch (e) {
                const elapsed: int = (Date.now().toDouble() - t0).toInt()
                console.error("[QR-SCAN] Attempt " + this.scanAttempts.toString() + " error in " + elapsed.toString() + "ms: " + e.message)
            } finally {
                this.qrScanner.interrupter = undefined
                this.scanning = false
                if (this.hasPendingScan && this.active) {
                    scheduleCallback(() => { this.startNextScan() })
                }
            }
        }, 0)
    }

    // EMA the detected face box to damp SCRFD frame-to-frame jitter, which
    // otherwise destabilizes the iris crop and the overlay every frame.
    toggleEyeTracking(): void {
        this.eyeTrackingEnabled.value = !this.eyeTrackingEnabled.value
    }

    private ensureObjectClassifier(): boolean {
        if (this.objectModelLoaded) return true
        if (this.objectClassifier.load(MOBILENET_PARAM, MOBILENET_BIN, MOBILENET_LABELS)) {
            this.objectModelLoaded = true
            return true
        }
        console.error("[OBJECT] model load failed")
        return false
    }

    private enqueueObjectDetect(frame: FrameData): void {
        const width = frame.width
        const height = frame.height
        const rgbaSize: int = width * height * 4
        if (this.objectScanBuf === undefined || this.objectScanBufSize < rgbaSize) {
            if (this.objectScanBuf !== undefined) this.objectScanBuf!.close()
            this.objectScanBuf = new DirectBuffer(rgbaSize)
            this.objectScanBufSize = rgbaSize
        }
        Libc.memoryCopy(this.objectScanBuf!.address(), rgbaSize, frame.data.address(), rgbaSize)
        const scanBuf = this.objectScanBuf!
        // Mark busy before enqueueing so stop() knows a classify may be in
        // flight on the worker and defers the frees (releaseObjectPipelineWhenIdle).
        this.objectProcessing.store(1)
        this.inferenceDispatcherOrMain().setTimeoutAsync(async (): Promise<void> => {
            try {
                if (!this.active) return
                // Model load runs here (on the worker), not on the UI thread.
                if (!this.ensureObjectClassifier()) return
                const label = this.objectClassifier.classify(scanBuf, width, height)
                scheduleCallback(() => { this.objectLabel.value = label })
            } catch (e) {
                // Classification failures are non-fatal, but must not be silent:
                // a swallowed throw here hides worker-side breakage indefinitely.
                console.error(`[OBJECT] classify failed: ${e}`)
            } finally {
                this.objectProcessing.store(0)
            }
        }, 0)
    }

    // Frees the object-classification pipeline once the inference worker is
    // provably idle: Dispatcher.shutdown() does not await in-flight tasks, so
    // closing the model and scan buffer while a classify() is still running on
    // the worker would be a use-after-free. Aborts if a newer camera session
    // took over (generation mismatch) — that session owns the resources now
    // and releases them at its own stop. The poll yields to the event loop;
    // the deadline only trips if the worker died mid-task.
    private releaseObjectPipelineWhenIdle(generation: int, deadline: long): void {
        if (generation !== this.stopGeneration) return
        if (this.objectProcessing.load() === 1) {
            if (Date.now() >= deadline) {
                console.error("[Camera] inference worker did not go idle; releasing object pipeline anyway")
            } else {
                scheduleCallback(() => { this.releaseObjectPipelineWhenIdle(generation, deadline) })
                return
            }
        }
        if (this.objectScanBuf !== undefined) {
            this.objectScanBuf!.close()
            this.objectScanBuf = undefined
        }
        this.objectScanBufSize = 0
        this.objectClassifier.close()
        this.objectModelLoaded = false
        if (this.inferenceDispatcher !== undefined) {
            this.inferenceDispatcher!.shutdown()
            this.inferenceDispatcher = undefined
        }
    }

    private drawScanOverlay(buf: DirectBuffer, width: int, height: int): void {
        const minDim: int = Math.min(width, height).toInt()
        const scanSize: int = minDim * 3 / 5
        const ox: int = (width - scanSize) / 2
        const oy: int = (height - scanSize) / 2
        const arm: int = 24
        const thick: int = 3
        const color: int = -1 // 0xFFFFFFFF white
        const end: int = scanSize - 1
        this.drawCornerBracket(buf, width, height, ox, oy, 1, 1, arm, thick, color)
        this.drawCornerBracket(buf, width, height, ox + end, oy, -1, 1, arm, thick, color)
        this.drawCornerBracket(buf, width, height, ox, oy + end, 1, -1, arm, thick, color)
        this.drawCornerBracket(buf, width, height, ox + end, oy + end, -1, -1, arm, thick, color)
    }

    private drawCornerBracket(buf: DirectBuffer, width: int, height: int, cx: int, cy: int, dx: int, dy: int, arm: int, thick: int, color: int): void {
        for (let t: int = 0; t < thick; t++) {
            for (let i: int = 0; i < arm; i++) {
                const hx: int = cx + dx * i
                const hy: int = cy + dy * t
                if (hx >= 0 && hx < width && hy >= 0 && hy < height) {
                    buf.writeInt32((hy * width + hx) * 4, color)
                }
                const vx: int = cx + dx * t
                const vy: int = cy + dy * i
                if (vx >= 0 && vx < width && vy >= 0 && vy < height) {
                    buf.writeInt32((vy * width + vx) * 4, color)
                }
            }
        }
    }

    capturePhoto(): DirectBuffer | undefined {
        this.active = false

        const buf = this.captureBuf
        if (buf === undefined) return undefined
        const frameSize = this.previewWidth * this.previewHeight * 4
        const outBuf = new DirectBuffer(frameSize)
        Libc.memoryCopy(outBuf.address(), frameSize, buf.address(), frameSize)
        return outBuf
    }

    requestCapture(callback: (jpegBuf: DirectBuffer) => void): void {
        this.capturedCallback = callback
        this.pendingCapture = true
    }

    toggleMirror(): void {
        this.mirrored.value = !this.mirrored.value
        // Native default mirrorFilter=true (hflip ON = un-mirrored). To show
        // mirrored selfie view, we invert: pass !mirrored to setMirrorFilter.
        if (this.camera !== undefined) {
            this.camera!.setMirrorFilter(!this.mirrored.value)
        }
        // Mirroring swaps which side of the frame each eye lands on, so the gaze
        // tracker has to know or it will report winks with the sides reversed.
        this.gazeController.setMirrored(this.mirrored.value)
    }

    switchCamera(): void {
        if (!this.active) return
        const redrawer = this.redrawer
        if (redrawer === undefined) return
        const target = this.findOtherDevice()
        if (target === undefined) return
        console.log(`[Camera] Switching from ${this.devicePath} to ${target.id}`)
        this.stop()
        this.start(redrawer, target.id, redrawer.directContext(), redrawer.peerPointer(), redrawer.framePointer())
    }

    private currentDevicePosition(): CameraPosition {
        for (let i: int = 0; i < this.devices.length; i++) {
            if (this.devices[i].id === this.devicePath) return this.devices[i].position
        }
        return CameraPosition.UNSPECIFIED
    }

    private findOtherDevice(): CameraInfo | undefined {
        if (this.devices.length < 2) return undefined
        const currentPos = this.currentDevicePosition()
        if (currentPos === CameraPosition.FRONT || currentPos === CameraPosition.BACK) {
            const wanted = currentPos === CameraPosition.FRONT ? CameraPosition.BACK : CameraPosition.FRONT
            for (let i: int = 0; i < this.devices.length; i++) {
                if (this.devices[i].id !== this.devicePath && this.devices[i].position === wanted) {
                    return this.devices[i]
                }
            }
        }
        for (let i: int = 0; i < this.devices.length; i++) {
            if (this.devices[i].id !== this.devicePath) return this.devices[i]
        }
        return undefined
    }

    private refreshDeviceInfo(): void {
        this.cameraPositionLabel.value = cameraPositionLabel(this.currentDevicePosition(), this.devicePath)
        this.canSwitchCamera.value = this.findOtherDevice() !== undefined
    }

    get captureWidth(): int { return this.previewWidth }
    get captureHeight(): int { return this.previewHeight }

    stop(): void {
        // Unlock screen orientation before cleanup
        if (this.redrawer !== undefined) {
            this.redrawer!.requestOrientationLock(false)
            this.redrawer = undefined
        }
        this.active = false
        this.isActive.value = false
        this.isCapturing.value = false
        this.error.value = ""
        this.painter.value = undefined
        this.frameVersion.value = 0
        this.qrResult.value = ""
        this.frameCount = 0
        this.frameBufIdx = 0
        this.pendingCapture = false
        this.scanning = false
        this.capturedCallback = undefined
        if (this.capturedJpeg !== undefined) {
            this.capturedJpeg!.close()
        }
        this.capturedJpeg = undefined
        if (this.lastImage !== undefined) {
            this.lastImage!.close()
        }
        this.lastImage = undefined
        if (this.captureBuf !== undefined) {
            this.captureBuf!.close()
            this.captureBuf = undefined
        }
        this.cachedImageInfo = undefined
        for (let i: int = 0; i < this.frameDataWrappers.length; i++) {
            this.frameDataWrappers[i].close()
        }
        this.frameDataWrappers = []
        if (this.videoTexture !== undefined) {
            this.videoTexture!.close()
            this.videoTexture = undefined
        }
        for (let i: int = 0; i < this.frameBufs.length; i++) {
            this.frameBufs[i].close()
        }
        this.frameBufs = []
        if (this.camera !== undefined) {
            this.camera!.stopPreview()
            this.camera!.close()
            this.camera = undefined
        }
        if (this.beepPlayer !== undefined) {
            this.beepPlayer!.close()
            this.beepPlayer = undefined
        }
        if (this.scanBuf !== undefined) {
            this.scanBuf!.close()
            this.scanBuf = undefined
        }
        this.scanBufSize = 0
        this.devicePath = ""
        this.devices = []
        this.cameraPositionLabel.value = ""
        this.canSwitchCamera.value = false
        // The object classifier may still be running on the inference worker;
        // its buffer and model are freed only once the worker is idle. The
        // generation token cancels the deferred release if a new camera session
        // starts before the worker quiesces.
        this.stopGeneration = this.stopGeneration + 1
        this.releaseObjectPipelineWhenIdle(this.stopGeneration, Date.now() + OBJECT_QUIESCE_TIMEOUT_MS)
        // Pause, not stop: the gaze controller's worker and models stay warm so
        // the next camera session resumes instantly (resume() in start()).
        this.gazeController.pause()
        this.previewWidth = 640
        this.previewHeight = 480
    }

    // Full teardown for component disposal. stop() only pauses the gaze
    // controller (its worker and models stay warm for the next camera
    // session); dispose() releases them for good.
    dispose(): void {
        this.stop()
        this.gazeController.stop()
    }
}

const YUAN_SIGN = '¥'

@memo
function CancelButton(@memo_skip onClick: (event: PointerEvent) => void): void {
    Container({
        height: 32,
        padding: indents(12, 6),
        color: Color.rgb(100, 100, 100),
        corners: RoundedCorners.dp(6),
        alignment: Alignment.Center,
        onClick: onClick,
    }) {
        Text("Cancel", {
            fontSize: 13,
            color: Color.White,
        } as TextStyle)
    }
}

@memo
function PaymentAmountRow(
    @memo_skip
    state: CameraPreviewState,
    qrText: string,
    paymentType: PaymentCodeType,
    @memo_skip
    onQr: (text: string) => void,
): void {
    const amountState = rememberTextFieldState('')
    Row({
        widthPolicy: SizePolicy.Stretched,
        contentAlignment: Alignment.Center,
        contentGap: 8,
    }) {
        Text(`${YUAN_SIGN} `, {
            fontSize: 18,
            color: Color.White,
            fontStyle: FontStyle.BOLD,
        } as TextStyle)
        Container({
            width: 100,
            height: 32,
            color: Color.White,
            corners: RoundedCorners.dp(6),
            padding: indents(6, 4),
        }) {
            TextField(amountState, {
                fontSize: 14,
                placeholderText: "0.00",
                oneline: true,
            })
        }
        Container({
            height: 32,
            padding: indents(12, 6),
            color: Color.rgb(230, 140, 0),
            corners: RoundedCorners.dp(6),
            alignment: Alignment.Center,
            onClick: () => {
                const amount = amountState.text.trim()
                if (amount.length > 0 && !isValidAmount(amount)) return
                state.stop()
                onQr(classifyQrCode(qrText, amount))
            },
        }) {
            Text("Pay", {
                fontSize: 13,
                color: Color.White,
            } as TextStyle)
        }
        CancelButton(() => { state.stop() })
    }
}

@memo
function QrResultBanner(
    @memo_skip
    state: CameraPreviewState,
    qrText: string,
    @memo_skip
    onQr: (text: string) => void,
): void {
    const isSettings = isSettingsQr(qrText)
    const paymentType = detectPaymentCode(qrText)
    const isPayment = paymentType !== PaymentCodeType.UNKNOWN
    const isContact = paymentType === PaymentCodeType.WECHAT_CONTACT
    const needsAmount = isPayment && !isContact
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: isSettings
            ? Color.rgba(0, 80, 160, 230)
            : isPayment
                ? Color.rgba(160, 60, 0, 230)
                : Color.rgba(0, 120, 60, 230),
        padding: indents(16, 8),
    }) {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 8,
        }) {
            Row({
                widthPolicy: SizePolicy.Stretched,
                contentAlignment: Alignment.StartCenter,
                contentGap: 12,
            }) {
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                }) {
                    if (isContact) {
                        Text("WeChat contact detected", {
                            fontSize: 12,
                            color: Color.rgb(100, 220, 100),
                        } as TextStyle)
                        Text(`Add WeChat user ${extractWechatUserId(qrText)} to my friends?`, {
                            fontSize: 13,
                            color: Color.White,
                        } as TextStyle)
                    } else if (isPayment) {
                        Text(`${paymentCodeLabel(paymentType)} code detected`, {
                            fontSize: 12,
                            color: Color.rgb(255, 200, 150),
                        } as TextStyle)
                        Text("Enter amount to pay (CNY):", {
                            fontSize: 13,
                            color: Color.White,
                        } as TextStyle)
                    } else {
                        Text(isSettings ? "Settings QR detected" : "QR Code detected", {
                            fontSize: 12,
                            color: isSettings
                                ? Color.rgb(180, 220, 255)
                                : Color.rgb(180, 255, 200),
                        } as TextStyle)
                        Text(isSettings ? "Tap Apply to update settings" : qrText, {
                            fontSize: 14,
                            color: Color.White,
                        } as TextStyle)
                    }
                }
            }
            if (needsAmount) {
                PaymentAmountRow(state, qrText, paymentType, onQr)
            } else if (isContact) {
                Row({
                    contentAlignment: Alignment.StartCenter,
                    contentGap: 8,
                }) {
                    Container({
                        height: 32,
                        padding: indents(12, 6),
                        color: Color.rgb(7, 193, 96),
                        corners: RoundedCorners.dp(6),
                        alignment: Alignment.Center,
                        onClick: () => {
                            state.stop()
                            onQr(classifyQrCode(qrText))
                        },
                    }) {
                        Text("Add Friend", {
                            fontSize: 13,
                            color: Color.White,
                        } as TextStyle)
                    }
                    CancelButton(() => { state.stop() })
                }
            } else {
                Row({
                    contentAlignment: Alignment.StartCenter,
                    contentGap: 8,
                }) {
                    Container({
                        height: 32,
                        padding: indents(12, 6),
                        color: Color.White,
                        corners: RoundedCorners.dp(6),
                        alignment: Alignment.Center,
                        onClick: () => {
                            state.stop()
                            onQr(classifyQrCode(qrText))
                        },
                    }) {
                        Text(isSettings ? "Apply" : "Send", {
                            fontSize: 13,
                            color: Color.Black,
                        } as TextStyle)
                    }
                    CancelButton(() => { state.stop() })
                }
            }
        }
    }
}

@memo
export function CameraView(
    @memo_skip
    state: CameraPreviewState,
    painter: ImagePainter | undefined,
    frameVersion: int,
    @memo_skip
    onCapture: (jpegBuf: DirectBuffer) => void,
    @memo_skip
    onQr: (text: string) => void,
    @memo_skip
    toastState: ToastState | undefined,
): void {
    const compiledEffects = remember(() => {
        return [compileCameraEffect(CAMERA_SHADER_INK_WASH),
                compileCameraEffect(CAMERA_SHADER_WATER_RIPPLE),
                compileCameraEffect(CAMERA_SHADER_CHROMATIC),
                compileCameraEffect(CAMERA_SHADER_EDGE_GLOW)]
    })
    const activeEffectIndex = rememberMutableState<int>(0)

    Layer({ orderType: OrderType.OnTop, modal: true }) {
        ZStack({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            // Gaze/wink demo: a right-eye wink advances the camera effect and a
            // (deliberate, held) blink clears back to no effect. A left-eye wink
            // is logged but ignored, so it is obvious when the two eyes are being
            // told apart correctly. (No per-gaze-event logging: it fires at the
            // inference rate for as long as the camera is open.)
            OnWink(state.gazeController, (event: WinkGazeEvent) => {
                const side = event.side === WinkSide.RIGHT ? "right" : "left"
                if (event.side === WinkSide.RIGHT) {
                    const next = (activeEffectIndex.value + 1) % (compiledEffects.length + 1)
                    activeEffectIndex.value = next
                    console.log(`[GAZE-DEMO] wink ${side} -> effect ${next} (${cameraEffectLabel(next)})`)
                } else {
                    console.log(`[GAZE-DEMO] wink ${side} (ignored)`)
                }
            })
            OnBlink(state.gazeController, (event: WinkGazeEvent) => {
                activeEffectIndex.value = 0
                console.log(`[GAZE-DEMO] blink -> effects off`)
            })
            OnNod(state.gazeController, (event: GazeEvent) => {
                toastState?.show("Nod detected", 700)
            })
            OnShakeRight(state.gazeController, (event: GazeEvent) => {
                toastState?.show("Shake right detected", 700)
            })
            OnShakeLeft(state.gazeController, (event: GazeEvent) => {
                toastState?.show("Shake left detected", 700)
            })

            // Background: camera preview fills entire screen
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                color: Color.rgb(30, 30, 30),
                alignment: Alignment.Center,
                corners: Platform.isMobile() ? undefined : RoundedCorners.dp(36),
                clippable: true,
            }) {
                if (painter !== undefined) {
                    const effectIndex = activeEffectIndex.value
                    const effect = effectIndex > 0 && effectIndex <= compiledEffects.length
                        ? compiledEffects[effectIndex - 1]?.value : undefined
                    ShaderEffectOverlay(effect) {
                        ImageCore(painter, {
                            imageFit: ImageFit.Cover,
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Stretched,
                        } as ImageStyle)
                    }
                } else {
                    const errMsg = state.error.value
                    if (errMsg.length > 0) {
                        Text(errMsg, {
                            fontSize: 14,
                            color: Color.rgb(255, 120, 120),
                        } as TextStyle)
                    } else {
                        Text("Starting camera...", {
                            fontSize: 14,
                            color: Color.rgb(180, 180, 180),
                        } as TextStyle)
                    }
                }
            }

            // Paints reused across draws (created once, closed on unmount —
            // each is a native Skia object that would otherwise leak one
            // instance per camera session).
            const eyePaint = rememberDisposable((): Paint => {
                const p = Paint.make()
                p.setColor(Color.Lime.value)
                p.setMode(PaintMode.STROKE)
                p.setStrokeWidth(2.0f)
                return p
            }, (p: Paint | undefined): void => { if (p !== undefined) p.close() })
            const gazePaint = rememberDisposable((): Paint => {
                const p = Paint.make()
                p.setColor(Color.rgb(255, 80, 80).value)
                return p
            }, (p: Paint | undefined): void => { if (p !== undefined) p.close() })
            const gazeDiscPaint = rememberDisposable((): Paint => {
                const p = Paint.make()
                p.setColor(Color.rgba(255, 80, 80, 90).value)
                p.setMode(PaintMode.STROKE)
                p.setStrokeWidth(2.0f)
                return p
            }, (p: Paint | undefined): void => { if (p !== undefined) p.close() })
            const calibrationPaint = rememberDisposable((): Paint => {
                const p = Paint.make()
                p.setColor(Color.rgb(80, 160, 255).value)
                return p
            }, (p: Paint | undefined): void => { if (p !== undefined) p.close() })
            const faceBoxPaint = rememberDisposable((): Paint => {
                const p = Paint.make()
                p.setColor(Color.rgb(255, 200, 0).value)
                p.setMode(PaintMode.STROKE)
                p.setStrokeWidth(2.0f)
                return p
            }, (p: Paint | undefined): void => { if (p !== undefined) p.close() })

            // Eye markers over the preview (face detection overlay)
            CanvasCore({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }, (canvas: Canvas, rect: RoundedRectangle): void => {
                const containerW = rect.right - rect.left
                const containerH = rect.bottom - rect.top
                if (containerW <= 0.0 || containerH <= 0.0) return

                // Face crop outline (what the gaze model sees) + eye dots
                const eyes = state.gazeController.eyeLandmarks.value
                const faceBox = state.gazeController.faceBox.value
                const imgW = state.gazeController.imageWidth.value.toFloat()
                const imgH = state.gazeController.imageHeight.value.toFloat()
                if (imgW > 0.0 && imgH > 0.0) {
                    const scale = Double.toFloat(Math.max(containerW / imgW, containerH / imgH))
                    const offsetX = (containerW - imgW * scale) / 2.0
                    const offsetY = (containerH - imgH * scale) / 2.0

                    if (faceBox !== undefined) {
                        const fx = Double.toFloat(rect.left + offsetX + faceBox.x * scale)
                        const fy = Double.toFloat(rect.top + offsetY + faceBox.y * scale)
                        const fw = Double.toFloat(faceBox.width * scale)
                        const fh = Double.toFloat(faceBox.height * scale)
                        canvas.drawRect(fx, fy, fx + fw, fy + fh, faceBoxPaint)
                    }

                    for (let i = 0; i < eyes.length; i++) {
                        const sx = Double.toFloat(rect.left + offsetX + eyes[i].x * scale)
                        const sy = Double.toFloat(rect.top + offsetY + eyes[i].y * scale)
                        canvas.drawCircle(sx, sy, Double.toFloat(14.0), eyePaint)
                    }
                }

                // Gaze location dot (red) plus the "spot of gaze" disc (outline):
                // the radius visualises the tracker's current uncertainty so the
                // adaptive sizing is directly visible.
                const gaze = state.gazeController.gazePoint.value
                if (gaze !== undefined) {
                    const gx = rect.left + gaze.x * containerW
                    const gy = rect.top + gaze.y * containerH
                    canvas.drawCircle(gx, gy, Double.toFloat(12.0), gazePaint)
                    const gr = state.gazeController.gazeRadius.value * containerW
                    if (gr > 1.0) {
                        canvas.drawCircle(gx, gy, Double.toFloat(gr), gazeDiscPaint)
                    }
                }

                // Calibration target dot (blue) — where the user should look
                const calDot = state.gazeController.calibrationDot.value
                if (calDot !== undefined) {
                    canvas.drawCircle(rect.left + calDot.x * containerW, rect.top + calDot.y * containerH, Double.toFloat(18.0), calibrationPaint)
                }
            })

            // Overlay: header, QR banner, and bottom controls float on top
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                // Header
                Container({
                    height: 52,
                    widthPolicy: SizePolicy.Stretched,
                    padding: indents(0, 16),
                }) {
                    ZStack({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                    }) {
                        Container({
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Stretched,
                            alignment: Alignment.Center,
                            padding: indents(120, 0),
                        }) {
                            Row({
                                contentGap: 4,
                                heightPolicy: SizePolicy.Wrapped,
                                widthPolicy: SizePolicy.Wrapped,
                                alignment: Alignment.Center,
                            }) {
                                Text("Camera Preview", {
                                    fontSize: 16,
                                    color: Color.White,
                                } as TextStyle)

                                const label = cameraEffectLabel(activeEffectIndex.value)
                                if (label !== "Off") {
                                    Text(" — " + label, {
                                        fontSize: 14,
                                        color: Color.rgb(180, 200, 255),
                                    } as TextStyle)
                                }
                            }
                        }

                        Container({
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Stretched,
                            alignment: Alignment.CenterRight,
                        }) {
                            Row({
                                contentGap: 8,
                                heightPolicy: SizePolicy.Wrapped,
                                widthPolicy: SizePolicy.Wrapped,
                                alignment: Alignment.Center,
                            }) {
                                if (state.canSwitchCamera.value) {
                                    Container({
                                        height: 30,
                                        padding: indents(10, 4),
                                        corners: RoundedCorners.Circle,
                                        color: AmbientTheme().colors.foreground.level4.withAlpha(16),
                                        alignment: Alignment.Center,
                                        onClick: () => { state.switchCamera() },
                                    }) {
                                        Row({
                                            contentGap: 4,
                                            heightPolicy: SizePolicy.Wrapped,
                                            widthPolicy: SizePolicy.Wrapped,
                                            alignment: Alignment.Center,
                                        }) {
                                            Text(state.cameraPositionLabel.value, {
                                                fontSize: 12,
                                                color: Color.White,
                                            } as TextStyle)
                                            IconByPathSVG(14, SvgIcons.SwapCamera, {
                                                foreground: Color.White,
                                            })
                                        }
                                    }
                                }

                                Row({
                                    contentGap: 4,
                                    heightPolicy: SizePolicy.Wrapped,
                                    widthPolicy: SizePolicy.Wrapped,
                                    alignment: Alignment.Center,
                                    corners: RoundedCorners.Circle,
                                    color: AmbientTheme().colors.foreground.level4.withAlpha(16),
                                    padding: indents(2, 2),
                                }) {
                                    Container({
                                        width: 30,
                                        height: 30,
                                        corners: RoundedCorners.Circle,
                                        color: state.mirrored.value
                                            ? AmbientTheme().colors.foreground.level1.withAlpha(20)
                                            : Color.Transparent,
                                        alignment: Alignment.Center,
                                        onClick: () => { state.toggleMirror() },
                                    }) {
                                        IconByPathSVG(16, SvgIcons.Mirror, {
                                            foreground: Color.White,
                                        })
                                    }
                                }
                            }
                        }
                    }
                }

                // Object description (rounded pill at top)
                //if (state.objectLabel.value.length > 0) {
                    Container({
                        height: 18,
                        widthPolicy: SizePolicy.Stretched,
                        color: Color.rgba(0, 0, 0, 70),
                        //padding: indents(0, 12),
                        corners: RoundedCorners.dp(10),
                        alignment: Alignment.Center,
                    }) {
                        Text(`Object: ` + state.objectLabel.value, {
                            fontSize: 11,
                            color: Color.White,
                        } as TextStyle)
                    }
                //}

                // Gaze status: calibration hint, or live NN confidence
                if (state.gazeController.calibrating.value) {
                    Container({
                        height: 18,
                        widthPolicy: SizePolicy.Stretched,
                        color: Color.rgba(0, 0, 80, 140),
                        corners: RoundedCorners.dp(10),
                        alignment: Alignment.Center,
                    }) {
                        Text("Calibrate: look at the blue dot", {
                            fontSize: 11,
                            color: Color.rgb(130, 190, 255),
                        } as TextStyle)
                    }
                } else if (state.gazeController.mode.value === GazeMode.NEURAL) {
                    Container({
                        height: 18,
                        widthPolicy: SizePolicy.Stretched,
                        color: Color.rgba(0, 0, 0, 70),
                        corners: RoundedCorners.dp(10),
                        alignment: Alignment.Center,
                    }) {
                        Text("NN conf: " + (state.gazeController.confidence.value * 100.0).toInt().toString() + "%", {
                            fontSize: 11,
                            color: Color.White,
                        } as TextStyle)
                    }
                }

                // Spacer pushes controls to bottom
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                })

                // QR code result banner
                const qrText = state.qrResult.value
                if (qrText.length > 0) {
                    QrResultBanner(state, qrText, onQr)
                }

                // Bottom controls
                Container({
                    height: 72,
                    widthPolicy: SizePolicy.Stretched,
                    padding: indents(0, 24),
                }) {
                    Row({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        alignment: Alignment.Center,
                    }) {
                        Container({ widthPolicy: SizePolicy.Stretched })

                        // Cancel button
                        Container({
                            width: 48,
                            height: 48,
                            color: Color.rgb(80, 80, 80),
                            corners: RoundedCorners.Circle,
                            alignment: Alignment.Center,
                            onClick: () => {
                                console.log("[CameraView] Cancel clicked")
                                state.stop()
                            },
                        }) {
                            IconByPathSVG(20, SvgIcons.Close, {
                                foreground: Color.White,
                            })
                        }

                        // Eye tracking toggle
                        Container({
                            width: 48,
                            height: 48,
                            color: state.eyeTrackingEnabled.value
                                ? Color.rgb(80, 180, 120)
                                : Color.rgb(80, 80, 80),
                            corners: RoundedCorners.Circle,
                            alignment: Alignment.Center,
                            onClick: () => { state.toggleEyeTracking() },
                        }) {
                            Text("eye", {
                                fontSize: 11,
                                color: Color.White,
                            } as TextStyle)
                        }

                        // Gaze detector switch (geometric / neural / iris)
                        Container({
                            width: 48,
                            height: 48,
                            color: state.gazeController.mode.value === GazeMode.NEURAL
                                ? Color.rgb(80, 160, 220)
                                : state.gazeController.mode.value === GazeMode.IRIS
                                    ? Color.rgb(80, 200, 130)
                                    : Color.rgb(80, 80, 80),
                            corners: RoundedCorners.Circle,
                            alignment: Alignment.Center,
                            onClick: () => { state.gazeController.switchMode() },
                        }) {
                            Text(state.gazeController.mode.value === GazeMode.NEURAL
                                ? "NN"
                                : state.gazeController.mode.value === GazeMode.IRIS ? "iris" : "geo", {
                                fontSize: 11,
                                color: Color.White,
                            } as TextStyle)
                        }

                        // Calibrate gaze (only meaningful in NN mode)
                        Container({
                            width: 48,
                            height: 48,
                            color: state.gazeController.calibrating.value
                                ? Color.rgb(80, 160, 255)
                                : Color.rgb(80, 80, 80),
                            corners: RoundedCorners.Circle,
                            alignment: Alignment.Center,
                            onClick: () => { state.gazeController.beginCalibration() },
                        }) {
                            Text("cal", {
                                fontSize: 11,
                                color: Color.White,
                            } as TextStyle)
                        }

                        // Effects button
                        Container({
                            width: 48,
                            height: 48,
                            color: activeEffectIndex.value > 0
                                ? Color.rgb(80, 120, 220)
                                : Color.rgb(80, 80, 80),
                            corners: RoundedCorners.Circle,
                            alignment: Alignment.Center,
                            onClick: () => {
                                activeEffectIndex.value = (activeEffectIndex.value + 1) % (compiledEffects.length + 1)
                            },
                        }) {
                            IconByPathSVG(20, SvgIcons.Star, {
                                foreground: Color.White,
                            })
                        }

                        Container({ width: 32 })

                        // Capture button
                        Container({
                            width: 56,
                            height: 56,
                            color: state.isCapturing.value
                                ? Color.rgb(180, 60, 60)
                                : Color.White,
                            corners: RoundedCorners.Circle,
                            alignment: Alignment.Center,
                            onClick: () => {
                                console.log("[CameraView] Capture clicked")
                                state.requestCapture(onCapture)
                            },
                        }) {
                            Container({
                                width: 48,
                                height: 48,
                                color: state.isCapturing.value
                                    ? Color.rgb(140, 40, 40)
                                    : Color.rgb(240, 240, 240),
                                corners: RoundedCorners.Circle,
                            })
                        }

                        Container({ widthPolicy: SizePolicy.Stretched })
                    }
                }
            }

            // Toast overlay (nod/shake feedback) — rendered last so it sits on
            // top of the camera preview and its controls.
            if (toastState !== undefined) {
                ToastHost(toastState)
            }
        }
    }
}
