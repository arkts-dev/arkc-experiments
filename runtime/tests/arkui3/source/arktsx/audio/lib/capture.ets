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

import { AudioRecorder, WavEncoder } from "./generated"
import { ByteStream, DataBuffer, DirectBuffer } from "arktsx.io"

/**
 * Stream-oriented audio capture from the microphone.
 *
 * Implements ByteStream so consumers read raw PCM s16le data from it.
 * read() is non-blocking — returns 0 if no data. Use hasData() to await data.
 */
export class CaptureStream implements ByteStream {
    private recorder: AudioRecorder
    private channels: int
    private maxFrames: int
    private totalFramesRead: int = 0
    private stopped: boolean = false

    constructor(sampleRate: int, channels: int, durationSec: number = 0.0) {
        this.channels = channels
        this.maxFrames = (durationSec * sampleRate).toInt()

        this.recorder = AudioRecorder.create()
        const ringSize = sampleRate * channels * 2 * 2
        const openResult = this.recorder.open(sampleRate, channels, ringSize)
        if (openResult !== 0) {
            throw new Error(`CaptureStream: failed to open recorder (code ${openResult})`)
        }
        const startResult = this.recorder.start()
        if (startResult !== 0) {
            throw new Error(`CaptureStream: failed to start recorder (code ${startResult}). Check microphone permission.`)
        }
    }

    available(): int {
        return this.recorder.available()
    }

    async hasData(): Promise<undefined> {
        // @SuppressWarnings("unchecked-cast")
        return this.recorder.hasData() as Promise<undefined>
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        if (this.stopped) return -1
        if (this.maxFrames > 0 && this.totalFramesRead >= this.maxFrames) {
            this.doStop()
            return -1
        }

        if (!(buffer instanceof DirectBuffer)) {
            throw new Error("CaptureStream.read requires DirectBuffer")
        }
        const db = buffer

        const newAvail = this.recorder.available()
        if (newAvail < 1) return 0

        const capacity = db.length() - offset
        let toRead: int = capacity
        if (newAvail < toRead) toRead = newAvail

        // Don't read past maxFrames
        if (this.maxFrames > 0) {
            const framesLeft = this.maxFrames - this.totalFramesRead
            const bytesLeft = framesLeft * this.channels * 2
            if (bytesLeft < toRead) toRead = bytesLeft
        }

        const n = this.recorder.read(db.address() + offset, toRead)
        if (n <= 0) return 0

        this.totalFramesRead += (n / (this.channels * 2)).toInt()
        return n
    }

    async write(_buffer: DataBuffer, _offset: int, _count: int): Promise<int> {
        throw new Error("CaptureStream is read-only")
    }

    async close(): Promise<void> {
        this.doStop()
    }

    getPosition(): number {
        return this.recorder.getPosition()
    }

    isCapturing(): boolean {
        return !this.stopped && this.recorder.isCapturing()
    }

    private doStop(): void {
        if (this.stopped) return
        this.stopped = true
        this.recorder.unblockHasData()
        this.recorder.stop()
    }
}

/**
 * Record audio from the microphone for a fixed duration.
 * Returns all captured PCM s16le data in a DirectBuffer.
 */
export async function record(sampleRate: int, channels: int, durationSec: number): Promise<DirectBuffer> {
    const totalBytes: int = (durationSec * sampleRate * channels * 2).toInt()
    const result = new DirectBuffer(totalBytes)
    const stream = new CaptureStream(sampleRate, channels, durationSec)
    const buf = new DirectBuffer(8192)

    let offset: int = 0
    while (offset < totalBytes) {
        const n = await stream.read(buf, 0)
        if (n <= 0) break
        result.copyFrom(buf, 0, offset, n)
        offset += n
    }

    buf.close()
    await stream.close()
    return result
}

/**
 * Record audio from the microphone and return as a complete WAV file.
 * Ready to save or upload.
 */
export async function recordWav(sampleRate: int, channels: int, durationSec: number): Promise<DirectBuffer> {
    const pcm = await record(sampleRate, channels, durationSec)

    const encoder = WavEncoder.create()
    encoder.open(sampleRate, channels)
    encoder.write(pcm.address(), pcm.length())

    const wavSize = 44 + pcm.length()
    const wavBuf = new DirectBuffer(wavSize)
    encoder.flush(wavBuf.address(), wavBuf.length())
    encoder.close()
    pcm.close()

    return wavBuf
}
