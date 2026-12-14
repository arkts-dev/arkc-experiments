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

import { HttpClient } from "arktsx.http-client"
import { Codec, Bitmap, Image, ImageInfo, Canvas, Paint, Data, Rect, SamplingMode } from "arktsx.graphics"
import { BinaryReader, DirectBuffer } from "arktsx.io"
import { VideoSource, VideoSourceType, NetworkVideoSource, FileVideoSource } from "./source"

// Chunk size for streaming the network body into native DirectBuffer chunks.
const CHUNK_SIZE: int = 65536

/**
 * AnimatedImagePlayer decodes and plays animated images (GIF, animated WebP)
 * from network URLs or local files.
 *
 * Uses HttpClient for network streaming via DirectBuffer,
 * and Skia Codec for frame decoding.
 */
export class AnimatedImagePlayer {
    private source: VideoSource | undefined
    private codec: Codec | undefined
    private bitmap: Bitmap | undefined
    private cachedImage: Image | undefined
    private _currentFrame: int = 0
    private _playing: boolean = false
    private _looping: boolean = true
    private _frameCount: int = 0
    private _frameDurations: int[] = []
    private _elapsedMs: number = 0
    private _imageWidth: int = 0
    private _imageHeight: int = 0
    private _loaded: boolean = false
    private _error: string = ""

    get isPlaying(): boolean { return this._playing }
    get isLoaded(): boolean { return this._loaded }
    get loop(): boolean { return this._looping }
    get frameCount(): int { return this._frameCount }
    get currentFrameIndex(): int { return this._currentFrame }
    get width(): int { return this._imageWidth }
    get height(): int { return this._imageHeight }
    get error(): string { return this._error }
    get totalDurationMs(): number {
        let total: number = 0
        for (let i = 0; i < this._frameDurations.length; i++) {
            total += this._frameDurations[i]
        }
        return total
    }

    set loop(value: boolean) { this._looping = value }

    /**
     * Load animated image from a video source.
     * Supports NetworkVideoSource (URL) and FileVideoSource (local path).
     */
    async load(source: VideoSource): Promise<boolean> {
        this.close()
        this.source = source

        if (source.type === VideoSourceType.Network) {
            return this.loadFromNetwork(source as NetworkVideoSource)
        } else if (source.type === VideoSourceType.File) {
            return this.loadFromFile(source as FileVideoSource)
        } else {
            this._error = "Unsupported source type: " + source.type.valueOf()
            return false
        }
    }

    /** Start or resume playback */
    play(): void {
        if (this._loaded) {
            this._playing = true
        }
    }

    /** Pause playback */
    pause(): void {
        this._playing = false
    }

    /** Stop playback and reset to first frame */
    stop(): void {
        this._playing = false
        this._currentFrame = 0
        this._elapsedMs = 0
    }

    /** Seek to a specific frame index */
    seekFrame(frameIndex: int): void {
        if (frameIndex < 0 || frameIndex >= this._frameCount) return
        this._currentFrame = frameIndex
        this.decodeFrame(frameIndex)
    }

    /**
     * Advance animation by deltaMs milliseconds.
     * Returns true if a new frame should be rendered.
     */
    tick(deltaMs: number): boolean {
        if (!this._playing || !this._loaded) return false

        this._elapsedMs += deltaMs
        const duration = this.getCurrentFrameDuration()
        if (duration <= 0) return false

        let advanced = false
        while (this._elapsedMs >= duration) {
            this._elapsedMs -= duration
            this._currentFrame++
            if (this._currentFrame >= this._frameCount) {
                if (this._looping) {
                    this._currentFrame = 0
                } else {
                    this._currentFrame = this._frameCount - 1
                    this._playing = false
                    return false
                }
            }
            advanced = true
        }

        if (advanced) {
            this.decodeFrame(this._currentFrame)
        }
        return advanced
    }

    /**
     * Render the current frame to a canvas at the specified rectangle.
     * Preserves the image aspect ratio by letterboxing within the target area.
     */
    renderFrame(canvas: Canvas, x: number, y: number, w: number, h: number): void {
        if (!this._loaded) return
        const image = this.cachedImage
        if (!image) return

        {
            const src = Rect.create(0.0f, 0.0f, this._imageWidth.toFloat(), this._imageHeight.toFloat())

            // Compute destination rect preserving aspect ratio (fit inside x,y,w,h)
            const imgAspect = this._imageWidth.toFloat() / this._imageHeight.toFloat()
            const dstAspect = w.toFloat() / h.toFloat()
            let dstX = x.toFloat()
            let dstY = y.toFloat()
            let dstW = w.toFloat()
            let dstH = h.toFloat()

            if (imgAspect > dstAspect) {
                // Image is wider — fit width, letterbox top/bottom
                dstH = dstW / imgAspect
                dstY = y.toFloat() + (h.toFloat() - dstH) / 2.0f
            } else {
                // Image is taller — fit height, letterbox left/right
                dstW = dstH * imgAspect
                dstX = x.toFloat() + (w.toFloat() - dstW) / 2.0f
            }

            const dst = Rect.create(dstX, dstY, dstX + dstW, dstY + dstH)
            canvas.drawImageRect(image, src, dst, SamplingMode.empty(), undefined, true)
        }
    }

    /** Release all resources */
    close(): void {
        const image = this.cachedImage
        if (image) {
            image.close()
            this.cachedImage = undefined
        }
        const bitmap = this.bitmap
        if (bitmap) {
            bitmap.close()
            this.bitmap = undefined
        }
        const codec = this.codec
        if (codec) {
            codec.close()
            this.codec = undefined
        }
        this._loaded = false
        this._playing = false
        this._currentFrame = 0
        this._frameCount = 0
        this._frameDurations = [] as int[]
        this._imageWidth = 0
        this._imageHeight = 0
        this._elapsedMs = 0
        this._error = ""
    }

    // --- Private methods ---

    private async loadFromNetwork(source: NetworkVideoSource): Promise<boolean> {
        // Tracked outside the try so the finally block can free native memory on
        // every exit path — a mid-stream failure must not leak the chunks read so far.
        const chunks: DirectBuffer[] = []
        let reader: BinaryReader | undefined = undefined
        let combined: DirectBuffer | undefined = undefined
        try {
            const client = new HttpClient()
            const response = await client.GetBinary(source.url, {
                headers: source.headers
            })
            reader = response.reader

            const statusCode = await response.getStatusCode()
            if (statusCode < 200 || statusCode >= 300) {
                this._error = `HTTP ${statusCode} for ${source.url}`
                return false
            }

            // Read the body into native DirectBuffer chunks, then concatenate.
            while (true) {
                const chunk = new DirectBuffer(CHUNK_SIZE)
                // Track the chunk before reading: if read() throws, the finally
                // block still frees it instead of leaking it.
                chunks.push(chunk)
                const bytesRead = await response.reader.read(chunk, 0)
                if (bytesRead <= 0) {
                    break
                }
                chunk.shrink(bytesRead)
            }

            const merged = DirectBuffer.concat(chunks)
            combined = merged

            // Hand the buffer's malloc'd memory to Skia — zero copy, Data owns it.
            const data = Data.makeFromMalloc(merged.address(), merged.length())
            // After release() the finally block's close() is a no-op: Skia owns
            // the memory now, and close() must not free it.
            merged.release()
            return this.initFromData(data)
        } catch (e) {
            this._error = `Network error: ${e}`
            return false
        } finally {
            // close() frees the native memory unless release() already
            // transferred ownership to Skia — then (and after an earlier
            // close) it is a safe no-op.
            for (let i = 0; i < chunks.length; i++) {
                chunks[i].close()
            }
            combined?.close()
            // Best effort: closing a connection that already broke mid-stream
            // may itself fail, and that must not mask the error recorded above.
            try {
                await reader?.close()
            } catch (closeError) {
                console.error("[AnimatedImagePlayer] Failed to close response reader: " + String(closeError))
            }
        }
    }

    private loadFromFile(source: FileVideoSource): boolean {
        const data = Data.makeFromFileName(source.path)
        if (!data) {
            this._error = `Cannot read file: ${source.path}`
            return false
        }
        return this.initFromData(data)
    }

    private initFromData(data: Data): boolean {
        try {
            const codec = Codec.makeFromData(data)
            data.close()
            if (!codec) {
                this._error = "Failed to create codec from data"
                return false
            }
            this.codec = codec

            const info = codec.imageInfo
            this._imageWidth = info.width
            this._imageHeight = info.height
            this._frameCount = codec.frameCount

            // Read per-frame durations, fall back to 100ms if unavailable
            this._frameDurations = [] as int[]
            for (let i = 0; i < this._frameCount; i++) {
                let duration = 100
                try {
                    const frameInfo = codec.getFrameInfo(i)
                    if (frameInfo) {
                        const ms = frameInfo.duration
                        if (ms > 0) duration = ms
                    }
                } catch (_e) {
                    // Fall back to default
                }
                this._frameDurations.push(duration)
            }

            // Allocate bitmap for decoding
            const bitmap = Bitmap.make()
            bitmap.allocPixelsRowBytes(info, info.width * 4)
            this.bitmap = bitmap

            // Decode first frame
            this.decodeFrame(0)
            this._loaded = true
            this._currentFrame = 0
            return true
        } catch (e) {
            this._error = `Decode error: ${e}`
            return false
        }
    }

    private decodeFrame(frameIndex: int): void {
        const codec = this.codec
        const bitmap = this.bitmap
        if (!codec || !bitmap) return
        try {
            const priorFrame = frameIndex > 0 ? frameIndex - 1 : -1
            codec.readPixels(bitmap, frameIndex, priorFrame)

            // Recreate cached image from updated bitmap pixels.
            // This only runs when the frame changes, not on every redraw.
            const oldImage = this.cachedImage
            this.cachedImage = Image.makeFromBitmap(bitmap)
            if (oldImage) {
                oldImage.close()
            }
        } catch (e) {
            console.error("[AnimatedImagePlayer] Failed to decode frame " + frameIndex.toString() + ": " + String(e))
        }
    }

    private getCurrentFrameDuration(): int {
        if (this._currentFrame < this._frameDurations.length) {
            const d = this._frameDurations[this._currentFrame]
            return d > 0 ? d : 100
        }
        return 100
    }
}
