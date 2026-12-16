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

import { CameraInfo, CameraPosition, CameraStatus, FrameData, FrameCallback } from "./types"
import { CameraCapture } from "./generated"
import { DirectBuffer, Dispatcher } from "arktsx.io"

// Minimum spacing between ffmpeg-stream restart attempts after native
// readFrame reports the pipe dead or the frame content frozen. Generous
// enough that a wedged device is not hammered; short enough that a
// transiently failed reopen is retried within seconds.
const STREAM_RESTART_THROTTLE_MS: long = 3000

export class Camera {
    info: CameraInfo
    private capture: CameraCapture
    width: int = 640
    height: int = 480
    // True when the sensor's native orientation is 90/270°, so the native layer
    // swaps width/height (and rotates frames) to match the display.
    private rotated: boolean = false
    private opened: boolean = false
    private previewing: boolean = false
    private previewCallback: FrameCallback | undefined = undefined
    private previewTimer: int = -1
    private dispatcher: Dispatcher | undefined = undefined
    private frameBufA: DirectBuffer | undefined = undefined
    private frameBufB: DirectBuffer | undefined = undefined
    // Reused destination for captureStill(): stills are occasional and
    // full-res, and a fresh DirectBuffer per capture would leak (FrameData
    // hands the buffer to the caller, and nothing closed it). Same lifetime
    // as frameBufA/B — closed by close(), reused across captures.
    private stillBuf: DirectBuffer | undefined = undefined
    private stillBufSize: int = 0
    private bufIdx: int = 0
    private pollCount: int = 0
    // Last ffmpeg-stream restart attempt (see restartStalledStream).
    private lastRestartMs: long = 0

    constructor(id: string) {
        this.info = new CameraInfo(id, `Camera ${id}`, CameraPosition.UNSPECIFIED, CameraStatus.AVAILABLE)
        this.capture = CameraCapture.create()
    }

    private frameSize(): int {
        return this.width * this.height * 4
    }

    private ensureBuffers(): void {
        if (this.frameBufA === undefined) {
            const sz = this.frameSize()
            this.frameBufA = new DirectBuffer(sz)
            this.frameBufB = new DirectBuffer(sz)
            this.bufIdx = 0
        }
    }

    private nextBuffer(): DirectBuffer {
        this.ensureBuffers()
        const buf = this.bufIdx === 0 ? this.frameBufA! : this.frameBufB!
        this.bufIdx = 1 - this.bufIdx
        return buf
    }

    open(width: int, height: int): int {
        this.width = width
        this.height = height
        const deviceIndex = this.resolveDeviceIndex()
        const rc = this.capture.open(deviceIndex, width, height)
        if (rc === 0) {
            this.opened = true
            // Update dimensions from native (may differ due to sensor rotation)
            this.width = this.capture.getWidth()
            this.height = this.capture.getHeight()
            this.rotated = this.width !== width
        }
        this.ensureBuffers()
        return rc
    }

    setDispatcher(dispatcher: Dispatcher): void {
        this.dispatcher = dispatcher
    }

    captureStill(rawWidth: int, rawHeight: int): Promise<FrameData | undefined> {
        // The full-res query (getCameraMaxWidth/Height) reports 0 where the
        // platform cannot enumerate still sizes (desktop/ffmpeg, OHOS devices
        // without photo profiles); capture at the opened size instead.
        if (rawWidth <= 0 || rawHeight <= 0) {
            rawWidth = this.rotated ? this.height : this.width
            rawHeight = this.rotated ? this.width : this.height
        }
        const bytes = rawWidth * rawHeight * 4
        // Reallocate only when the requested still size grows; the buffer is
        // Camera-owned and valid until the next captureStill/close, like the
        // preview buffers — consume the frame promptly.
        if (this.stillBuf === undefined || this.stillBufSize < bytes) {
            if (this.stillBuf !== undefined) this.stillBuf!.close()
            this.stillBuf = new DirectBuffer(bytes)
            this.stillBufSize = bytes
        }
        const buf = this.stillBuf!
        // A still blocks for the photo, the decode, or a device retry — up to
        // the native 5 s timeout. Run it on the dispatcher worker when one is
        // set (the preview poller's): the promise resolves from there, exactly
        // like Dispatcher.delay(). Without a dispatcher the capture runs
        // inline on the caller's thread.
        const dispatcher = this.dispatcher
        if (dispatcher !== undefined) {
            return new Promise<FrameData | undefined>((resolve) => {
                // The ! is required: null-narrowing does not flow into closures.
                dispatcher.setTimeout(() => {
                    resolve(this.readStillInto(buf, bytes, rawWidth, rawHeight))
                }, 0)
            })
        }
        return Promise.resolve(this.readStillInto(buf, bytes, rawWidth, rawHeight))
    }

    // Blocking core of captureStill(); runs on the dispatcher worker when one
    // is set. The still buffer is native-orientation — display dimensions are
    // swapped for 90/270° sensors, same convention as open().
    private readStillInto(buf: DirectBuffer, bytes: int, rawWidth: int, rawHeight: int): FrameData | undefined {
        const n = this.capture.captureStill(buf.address(), bytes, rawWidth, rawHeight)
        if (n <= 0) return undefined
        if (n < bytes) {
            // Short read — the still came back smaller than requested: either
            // the Android HAL chose a smaller size (native then reports the
            // actual dimensions) or an OHOS device without photo profiles
            // delivered a preview-resolution frame (preview dimensions apply).
            const actualWidth = this.capture.getLastStillWidth()
            const actualHeight = this.capture.getLastStillHeight()
            if (actualWidth > 0 && actualHeight > 0) {
                return new FrameData(buf, this.rotated ? actualHeight : actualWidth,
                    this.rotated ? actualWidth : actualHeight, Date.now().toDouble())
            }
            return new FrameData(buf, this.width, this.height, Date.now().toDouble())
        }
        return new FrameData(buf, this.rotated ? rawHeight : rawWidth, this.rotated ? rawWidth : rawHeight, Date.now().toDouble())
    }

    startStream(): int {
        if (this.previewing) return -1
        if (!this.opened) return -1
        this.previewing = true
        this.pollCount = 0
        this.ensureBuffers()
        const rc = this.capture.startStream()
        if (rc !== 0) {
            this.previewing = false
        }
        return rc
    }

    tryReadFrame(): FrameData | undefined {
        if (!this.previewing) return undefined
        const bytes = this.frameSize()
        const buf = this.nextBuffer()
        const n = this.capture.readFrame(buf.address(), bytes)
        if (n > 0) {
            return new FrameData(buf, this.width, this.height, Date.now().toDouble())
        }
        if (n < 0) this.restartStalledStream()
        return undefined
    }

    // Native readFrame reports a dead stream as a negative count: on desktop
    // the ffmpeg pipe died or the frame content froze; on OHOS no frame was
    // delivered while streaming (session torn down or frozen service-side —
    // the camera service does not notify the client). Recover, throttled:
    // first a quick stop/start; if that fails the session object is unusable,
    // so rebuild the whole capture (close + open + start). Without this a
    // mid-session camera wedge silently ends frame delivery for good.
    // Returns true when a working stream was restored.
    private restartStalledStream(): boolean {
        if (!this.opened) return false
        const now = Date.now()
        if (now - this.lastRestartMs < STREAM_RESTART_THROTTLE_MS) return false
        this.lastRestartMs = now
        console.log("[Camera] stream stalled; restarting capture")
        this.capture.stopStream()
        this.previewing = false
        if (this.startStream() === 0) return true
        console.log("[Camera] quick restart failed; reopening camera")
        const width = this.width
        const height = this.height
        this.capture.close()
        this.opened = false
        // Drop stale buffers: a reopen may negotiate different dimensions.
        if (this.frameBufA !== undefined) {
            this.frameBufA!.close()
            this.frameBufA = undefined
        }
        if (this.frameBufB !== undefined) {
            this.frameBufB!.close()
            this.frameBufB = undefined
        }
        if (this.open(width, height) === 0 && this.startStream() === 0) return true
        console.error("[Camera] camera reopen failed")
        return false
    }

    startPreview(callback: FrameCallback): int {
        if (this.previewing) return -1
        if (!this.opened) return -1
        this.previewCallback = callback
        const rc = this.startStream()
        if (rc !== 0) return rc
        const d = this.dispatcher
        if (d !== undefined) {
            this.pollFrameDispatcher()
        }
        return 0
    }

    private pollFrameDispatcher(): void {
        if (!this.previewing) return
        const bytes = this.frameSize()
        const buf = this.nextBuffer()
        const n = this.capture.readFrame(buf.address(), bytes)
        this.pollCount++
        if (this.pollCount % 300 === 1) {
            console.log(`[Camera] pollFrame #${this.pollCount.toString()}: readFrame=${n.toString()}/${bytes.toString()}`)
        }
        if (n < 0) this.restartStalledStream()
        if (n > 0) {
            const cb = this.previewCallback
            if (cb !== undefined) {
                cb(new FrameData(buf, this.width, this.height, Date.now().toDouble()))
            }
        }
        if (this.previewing) {
            const d = this.dispatcher
            if (d !== undefined) {
                this.previewTimer = d.setTimeout(() => {
                    this.pollFrameDispatcher()
                }, 33)
            }
        }
    }

    stopPreview(): void {
        this.previewing = false
        this.previewCallback = undefined
        if (this.previewTimer !== -1) {
            const d = this.dispatcher
            if (d !== undefined) {
                d.clearTimeout(this.previewTimer)
            }
            this.previewTimer = -1
        }
        this.capture.stopStream()
    }

    setMirrorFilter(mirrored: boolean): void {
        this.capture.setMirrorFilter(mirrored)
    }

    close(): void {
        this.previewing = false
        this.previewCallback = undefined
        if (this.previewTimer !== -1) {
            const d = this.dispatcher
            if (d !== undefined) {
                d.clearTimeout(this.previewTimer)
            }
            this.previewTimer = -1
        }
        this.opened = false
        this.capture.close()
        if (this.frameBufA !== undefined) {
            this.frameBufA!.close()
            this.frameBufA = undefined
        }
        if (this.frameBufB !== undefined) {
            this.frameBufB!.close()
            this.frameBufB = undefined
        }
        if (this.stillBuf !== undefined) {
            this.stillBuf!.close()
            this.stillBuf = undefined
            this.stillBufSize = 0
        }
    }

    private resolveDeviceIndex(): int {
        const count = CameraCapture.getDeviceCount()
        for (let i: int = 0; i < count; i++) {
            const name = CameraCapture.getDeviceName(i)
            if (name === this.info.id) return i
        }
        return 0
    }

    static enumerateDevices(): CameraInfo[] {
        const devices: CameraInfo[] = []
        const count = CameraCapture.getDeviceCount()
        for (let i: int = 0; i < count; i++) {
            const name = CameraCapture.getDeviceName(i)
            const pos = CameraCapture.getDevicePosition(i)
            let position = CameraPosition.UNSPECIFIED
            if (pos === 1) position = CameraPosition.FRONT
            else if (pos === 2) position = CameraPosition.BACK
            devices.push(new CameraInfo(name, name, position, CameraStatus.AVAILABLE))
        }
        return devices
    }
}

export function isValidDevicePath(path: string): boolean {
    return CameraCapture.isValidDevicePath(path)
}

/** Resolves a device id (from getCameraDevices) to its enumeration index. */
function resolveDeviceIndexById(id: string): int {
    const count: int = CameraCapture.getDeviceCount()
    for (let i: int = 0; i < count; i++) {
        if (CameraCapture.getDeviceName(i) === id) return i
    }
    return 0
}

/** Largest still-output width the sensor supports (0 when unknown/unsupported). */
export function getCameraMaxWidth(id: string): int {
    return CameraCapture.getMaxWidth(resolveDeviceIndexById(id))
}

/** Largest still-output height the sensor supports (0 when unknown/unsupported). */
export function getCameraMaxHeight(id: string): int {
    return CameraCapture.getMaxHeight(resolveDeviceIndexById(id))
}
