/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { Picture, Image, EncodedImageFormat, Data, Graphics, CanvasBase } from './generated'
import { Mat33 } from './Matrix'
import { DirectBuffer } from 'arktsx.io'
import { dataToDirectBuffer, dataToDirectBufferNoTransfer } from './DataUtils'

/**
 * Descriptor for a rendered frame.
 *
 * Ownership / reuse model:
 *   - The frame holds the LIVE `Picture` it was captured from (an immutable,
 *     refcounted snapshot; holding it is what keeps nested images alive) and
 *     re-rasterizes from it on demand. It does NOT serialize the picture
 *     eagerly: a serialize->deserialize round-trip was measured to LOSE
 *     drawImageRect ops (image pixels silently dropped, "black screenshot
 *     pane") and cost ~96 MB per frame — see Rendering_Engine.md.
 *   - `toData()` still serializes, but lazily, for callers that explicitly
 *     want the serialized form.
 *   - JPEG encoding of the default quality (80) is **eager** from the live
 *     picture; other qualities rasterize lazily on demand.
 *   - `reset(picture, ...)` re-seeds this instance for a new frame and releases
 *     the previous frame's data. The redrawer reuses a single FrameData across
 *     frames — frame data is valid only until the next frame is captured.
 *   - `dispose()` releases the serialized/JPEG `Data` and drops the picture.
 */
export class FrameData {
    private picture: Picture | undefined = undefined
    private rawData: Data | undefined = undefined
    private jpegData: Data | undefined = undefined
    private pngData: Data | undefined = undefined
    private jpegQuality: int = 0
    private released: boolean = false
    public width: int
    public height: int
    public scale: float

    constructor(
        picture: Picture | undefined,
        width: int,
        height: int,
        scale: float,
    ) {
        if (picture !== undefined) {
            this.seed(picture, width, height, scale)
        } else {
            // Encoded-bytes mode: fields are set by resetFromEncoded.
            this.width = width
            this.height = height
            this.scale = scale
        }
        this.released = false
    }

    /**
     * Reuse this instance for a new frame: release the previous frame's Skia Data and
     * re-seed from `picture` (rasterize + JPEG-encode directly from the LIVE picture —
     * no deserialize round-trip). Re-activates a previously-disposed instance. Used by
     * the FrameData pool so frames are recycled instead of allocated per capture.
     */
    reset(picture: Picture, width: int, height: int, scale: float): void {
        this.release()
        this.seed(picture, width, height, scale)
        this.released = false
    }

    /**
     * Seed from pre-encoded bytes (Graphics_CaptureRetained readback of the
     * retained GPU surface). No picture is involved — idle windows have none
     * worth rasterizing under the damage gate, and picture CPU rasterization
     * of GPU-composed frames is unreliable. Either input may be undefined if
     * that encode failed; at least one must be present.
     */
    resetFromEncoded(png: Data | undefined, jpeg: Data | undefined, width: int, height: int, scale: float): void {
        this.release()
        this.pngData = png
        this.jpegData = jpeg
        this.jpegQuality = jpeg !== undefined ? 80 : 0
        this.picture = undefined
        this.width = width
        this.height = height
        this.scale = scale
        this.released = false
    }

    private seed(picture: Picture, width: int, height: int, scale: float): void {
        this.picture = picture
        const matrix = Mat33.makeScale(scale, scale)
        const physicalWidth = (width.toFloat() * scale).toInt()
        const physicalHeight = (height.toFloat() * scale).toInt()
        const image = Image.makeFromPicture(picture, physicalWidth, physicalHeight, matrix)
        const jpegData = image.encodeToData(EncodedImageFormat.JPEG, 80)
        image.close()
        if (jpegData !== undefined) {
            this.jpegData = jpegData
            this.jpegQuality = 80
        }
        this.width = width
        this.height = height
        this.scale = scale
    }

    private release(): void {
        // Idempotent: caller-dispose and pool-release may both run.
        if (this.released) return
        const raw = this.rawData
        if (raw !== undefined) {
            raw.release()
            this.rawData = undefined
        }
        const jpeg = this.jpegData
        if (jpeg !== undefined) {
            jpeg.release()
            this.jpegData = undefined
        }
        const png = this.pngData
        if (png !== undefined) {
            png.release()
            this.pngData = undefined
        }
        const picture = this.picture
        if (picture !== undefined) {
            // The draw interops take an extra reference (picture->ref()) so the
            // wrapper outlives the DrawJob; release it now that the frame is done.
            Graphics.unrefPicture(picture)
            this.picture = undefined
        }
        this.jpegQuality = 0
        this.released = true
    }

    /** Release the Skia Data held by this frame. Idempotent. The frame is unusable until reset(). */
    dispose(): void {
        this.release()
    }

    private toImageFromPicture(scale?: float): Image {
        const picture = this.picture
        if (picture === undefined) {
            throw new Error("Frame data is not active (disposed or pooled)")
        }
        // The picture holds logical-space vector ops, so rasterizing it under a
        // larger matrix re-renders at full sharpness — this is how exports get
        // hi-dpi stills without a hi-dpi window.
        const rasterScale = scale == undefined ? this.scale : scale
        const matrix = Mat33.makeScale(rasterScale, rasterScale)
        const physicalWidth = (this.width.toFloat() * rasterScale).toInt()
        const physicalHeight = (this.height.toFloat() * rasterScale).toInt()
        return Image.makeFromPicture(picture, physicalWidth, physicalHeight, matrix)
    }

    /**
     * Replay the live `Picture` into `canvas` as vector commands (no
     * rasterization). This is the vector export path — a PDF backend canvas
     * receives the same draw ops the screen did, so text stays text and
     * shapes stay shapes. Throws when the frame is not active.
     */
    playback(canvas: CanvasBase): void {
        const picture = this.picture
        if (picture === undefined) {
            throw new Error("Frame data is not active (disposed or pooled)")
        }
        picture.playback(canvas, 0)
    }

    toData(): Data {
        // Lazy serialization: no current callers on the hot path, and the
        // round-trip is both expensive and (see class comment) lossy for
        // image ops — serialize only when the bytes are explicitly requested.
        const existing = this.rawData
        if (existing !== undefined) {
            return existing
        }
        const picture = this.picture
        if (picture === undefined) {
            throw new Error("Frame data is not active (disposed or pooled)")
        }
        const data = picture.serializeToData()
        this.rawData = data
        return data
    }

    toPNG(): DirectBuffer {
        const cachedPng = this.pngData
        if (cachedPng !== undefined) {
            return dataToDirectBuffer(cachedPng)
        }
        const image = this.toImageFromPicture()
        const pngData = image.encodeToData(EncodedImageFormat.PNG, 100)
        image.close()
        if (pngData === undefined) {
            throw new Error("Failed to encode frame to PNG")
        }
        return dataToDirectBuffer(pngData)
    }

    toJPEG(quality: int = 80): DirectBuffer {
        const preEncoded = this.jpegData
        if (preEncoded !== undefined && this.jpegQuality === quality) {
            return dataToDirectBuffer(preEncoded)
        }
        // Fallback: rasterize from the live picture at the requested quality.
        const image = this.toImageFromPicture()
        const jpegData = image.encodeToData(EncodedImageFormat.JPEG, quality)
        image.close()
        if (jpegData === undefined) {
            throw new Error("Failed to encode frame to JPEG")
        }
        return dataToDirectBuffer(jpegData)
    }

    toJPEGTo(buffer: DirectBuffer, quality: int = 80, scale?: float): int {
        const preEncoded = this.jpegData
        // An explicit scale skips the cache: the eager JPEG was encoded at the
        // window's own scale, which is not what an exporting caller asked for.
        if (preEncoded !== undefined && this.jpegQuality === quality && scale == undefined) {
            const size = preEncoded.size
            if (size > buffer.length()) {
                throw new Error("Buffer too small for JPEG data")
            }
            const srcBuffer = dataToDirectBufferNoTransfer(preEncoded)
            buffer.copyFrom(srcBuffer, 0, 0, size)
            return size
        }
        // Fallback: rasterize from the live picture into the caller's buffer.
        const image = this.toImageFromPicture(scale)
        const result = image.encodeToBuffer(EncodedImageFormat.JPEG, quality, buffer.address(), buffer.length())
        image.close()
        if (result === -2) {
            throw new Error("Buffer too small for JPEG data")
        }
        if (result < 0) {
            throw new Error("Failed to encode frame to JPEG")
        }
        return result
    }

    toPNGTo(buffer: DirectBuffer, scale?: float): int {
        // A scale re-rasterizes from the live picture at the multiplier, so an
        // exporter can emit a sharp 2x PNG of a logical-size frame — not an
        // upscale. Size the buffer for w*scale × h*scale × 4 (the raw RGBA
        // upper bound) like toJPEGTo callers do.
        const image = this.toImageFromPicture(scale)
        const result = image.encodeToBuffer(EncodedImageFormat.PNG, 100, buffer.address(), buffer.length())
        image.close()
        if (result === -2) {
            throw new Error("Buffer too small for PNG data")
        }
        if (result < 0) {
            throw new Error("Failed to encode frame to PNG")
        }
        return result
    }
}

/**
 * Pool of recyclable FrameData objects. Producers `acquire` a frame (re-using a freed
 * shell if available, else allocating), seed it with a Picture, and hand it to a
 * consumer. Consumers `release` it when done (or call `frameData.dispose()`, which is
 * idempotent against release). Recycling the shells avoids per-capture allocation and
 * guarantees the previous frame's refcounted Skia Data is returned promptly.
 *
 * Kept small; in practice one pool per window/redrawer is sufficient because frames are
 * produced/consumed synchronously within a capture.
 */
export class FrameDataPool {
    private free: FrameData[] = []

    acquire(picture: Picture, width: int, height: int, scale: float): FrameData {
        const fd = this.free.pop()
        if (fd !== undefined) {
            fd.reset(picture, width, height, scale)
            return fd
        }
        return new FrameData(picture, width, height, scale)
    }

    acquireFromEncoded(png: Data | undefined, jpeg: Data | undefined, width: int, height: int, scale: float): FrameData {
        const fd = this.free.pop()
        if (fd !== undefined) {
            fd.resetFromEncoded(png, jpeg, width, height, scale)
            return fd
        }
        const created = new FrameData(undefined, width, height, scale)
        created.resetFromEncoded(png, jpeg, width, height, scale)
        return created
    }

    release(fd: FrameData): void {
        fd.dispose()
        this.free.push(fd)
    }

    dispose(): void {
        this.free = []
    }
}
