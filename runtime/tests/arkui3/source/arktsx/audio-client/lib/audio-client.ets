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

import { ByteStream, DirectBuffer } from "arktsx.io"
import { AudioPlayer, Mp3Decoder } from "arktsx.audio"
import { HttpClient } from "arktsx.http-client"
import { AudioSource, createFileSource, createUrlSource } from "./audio-source"
import { AudioState, AudioClientError, AudioClientErrorCode } from "./audio-events"

const READ_BUF_SIZE: int = 32768
const PCM_BUF_SIZE: int = 8192
const POSITION_REPORT_INTERVAL: number = 0.5
const PROBE_SIZE: int = 44

enum AudioFormat {
    MP3,
    WAV,
}

/**
 * High-level audio playback client.
 *
 * Usage:
 *   const client = new AudioClient()
 *   await client.play("/path/to/audio.mp3")
 *   await client.play("https://example.com/audio.mp3")  // requires HttpClient in constructor
 *   client.close()
 */
export class AudioClient {
    private player: AudioPlayer = AudioPlayer.create()
    private _state: AudioState = AudioState.IDLE
    private _volume: number = 1.0
    private _cancelled: boolean = false
    private _paused: boolean = false
    private _position: number = 0.0
    private _duration: number = -1.0
    private _sampleRate: int = 0
    private _channels: int = 0
    private _lastReportedPos: number = -1.0
    private _activeStream: ByteStream | undefined = undefined
    private _decoder: Mp3Decoder | undefined = undefined
    private readonly _httpClient: HttpClient | undefined

    public onCompletion: (() => void) | undefined = undefined
    public onError: ((error: AudioClientError) => void) | undefined = undefined
    public onPositionChange: ((position: number) => void) | undefined = undefined

    constructor(httpClient?: HttpClient) {
        this._httpClient = httpClient
    }

    get state(): AudioState { return this._state }
    get duration(): number { return this._duration }
    get position(): number { return this._position }
    get volume(): number { return this._volume }

    setVolume(v: number): void {
        this._volume = v
        this.player.setVolume(v.toFloat())
    }

    /**
     * Play audio from a file path or HTTP/HTTPS URL.
     * URL playback requires an HttpClient passed to the constructor.
     */
    async play(source: string): Promise<void> {
        return this.playFromSource(this.resolveSource(source))
    }

    /**
     * Play audio from an AudioSource.
     */
    async play(source: AudioSource): Promise<void> {
        return this.playFromSource(source)
    }

    private async playFromSource(src: AudioSource): Promise<void> {
        if (this._state === AudioState.PLAYING || this._state === AudioState.PAUSED) {
            throw new AudioClientError("Already playing", AudioClientErrorCode.ALREADY_PLAYING)
        }

        this._cancelled = false
        this._paused = false

        try {
            const stream = await src.open()
            this._activeStream = stream

            // Probe first bytes to detect audio format
            const probeBuf = new DirectBuffer(PROBE_SIZE)
            const probeSize = await stream.read(probeBuf, 0)
            const format = this.detectFormat(probeBuf, probeSize)

            if (format === AudioFormat.WAV) {
                const channels = probeBuf.readInt16(22)
                const sampleRate = probeBuf.readInt32(24)
                probeBuf.close()
                await this.wavStreamLoop(stream, sampleRate, channels)
            } else {
                // For MP3: copy probe data into a fresh buffer for decodeLoop
                const preReadBuf = new DirectBuffer(probeSize)
                preReadBuf.copyFrom(probeBuf, 0, 0, probeSize)
                probeBuf.close()
                // decodeLoop takes ownership of preReadBuf and closes it after copyFrom
                try {
                    await this.decodeLoop(stream, src.label, preReadBuf, probeSize)
                } catch (e) {
                    // Safety net: close if decodeLoop closed its copy but threw later,
                    // or if it never reached the copyFrom. Double-close is safe (no-op).
                    try { preReadBuf.close() } catch (_e) { /* already closed */ }
                    throw e
                }
            }
        } catch (e) {
            if (this._cancelled) {
                this.setState(AudioState.STOPPED)
                return
            }
            this.setState(AudioState.ERROR)
            const err = e instanceof AudioClientError
                ? e
                : new AudioClientError(
                    // @SuppressWarnings("constant-condition")
                    e instanceof Error ? (e as Error).message : String(e),
                    AudioClientErrorCode.DECODE_ERROR
                )
            const handler = this.onError
            if (handler !== undefined) handler(err)
            throw err
        }
    }

    pause(): void {
        if (this._state !== AudioState.PLAYING) {
            throw new AudioClientError("Not playing", AudioClientErrorCode.NOT_PLAYING)
        }
        this._paused = true
        this.player.pause()
        this.setState(AudioState.PAUSED)
    }

    resume(): void {
        if (this._state !== AudioState.PAUSED) {
            throw new AudioClientError("Not paused", AudioClientErrorCode.NOT_PLAYING)
        }
        this._paused = false
        this.player.play()
        this.setState(AudioState.PLAYING)
    }

    stop(): void {
        this._cancelled = true
        this._paused = false
        this.onCompletion = undefined
        this.onPositionChange = undefined
        this.onError = undefined
        this.player.stop()
        this.cleanupPlayback()
        this.setState(AudioState.STOPPED)
    }

    async seekTo(positionSeconds: number): Promise<void> {
        if (this._state !== AudioState.PLAYING && this._state !== AudioState.PAUSED) {
            throw new AudioClientError("Not playing", AudioClientErrorCode.NOT_PLAYING)
        }
        const decoder = this._decoder
        if (decoder !== undefined) {
            decoder.seekTo(positionSeconds)
            const wasPaused = this._paused
            this.player.stop()
            if (this._sampleRate > 0) {
                const ringSize = this._sampleRate * this._channels * 2 * 4
                this.player.open(this._sampleRate, this._channels, ringSize)
            }
            this._position = positionSeconds
            if (!wasPaused) {
                this.player.play()
                this.setState(AudioState.PLAYING)
            } else {
                this.setState(AudioState.PAUSED)
            }
        }
    }

    async seekBy(offsetSeconds: number): Promise<void> {
        await this.seekTo(this._position + offsetSeconds)
    }

    close(): void {
        this.stop()
        this.player = AudioPlayer.create()
        this._duration = -1.0
        this._position = 0.0
        this._sampleRate = 0
        this._channels = 0
        this.setState(AudioState.IDLE)
    }

    /**
     * Play a raw PCM buffer (16-bit signed little-endian) synchronously.
     * The buffer is written and playback starts immediately.
     * If already playing, stops first.
     */
    playPcm(buffer: DirectBuffer, size: int, sampleRate: int, channels: int): void {
        if (size > buffer.length()) {
            throw new Error("playPcm: size " + size.toString() + " exceeds buffer capacity " + buffer.length().toString())
        }
        if (this._state === AudioState.PLAYING || this._state === AudioState.PAUSED) {
            this.stop()
        }
        const ringSize = sampleRate * channels * 2 * 4
        this.player.open(sampleRate, channels, ringSize)
        this._sampleRate = sampleRate
        this._channels = channels
        this.player.write(buffer.address(), size)
        this.player.play()
        this.setState(AudioState.PLAYING)
        this.drainPcmLoop()
    }

    /** Watches the ring buffer until the PCM is fully consumed, then reports
        completion. Fire-and-forget: `needData()` blocks until the audio callback
        signals more space, so the loop idles while playback drains. */
    private async drainPcmLoop(): Promise<void> {
        try {
            while (this.player.buffered() > 0 && this.player.isPlaying()) {
                if (this._cancelled) return
                // @SuppressWarnings("unchecked-cast")
                await (this.player.needData() as Promise<undefined>)
            }
            if (!this._cancelled) {
                this.player.stop()
                this.cleanupPlayback()
                this.setState(AudioState.IDLE)
                const handler = this.onCompletion
                if (handler !== undefined) handler()
            }
        } catch (e) {
            // needData() rejects when the native player is stopped mid-drain;
            // playback has already ended, so there is nothing to report.
        }
    }

    // --- Internal ---

    private setState(state: AudioState): void {
        this._state = state
    }

    private resolveSource(arg: string): AudioSource {
        if (arg.startsWith("http://") || arg.startsWith("https://")) {
            const http = this._httpClient
            if (http === undefined) {
                throw new AudioClientError(
                    "HTTP playback requires an HttpClient — pass one to the AudioClient constructor",
                    AudioClientErrorCode.IO_ERROR
                )
            }
            return createUrlSource(arg, http)
        }
        return createFileSource(arg)
    }

    private detectFormat(buf: DirectBuffer, size: int): AudioFormat {
        if (size < PROBE_SIZE) return AudioFormat.MP3
        // RIFF magic: bytes 0-3 = "RIFF"
        if (buf.readInt8(0) !== 0x52) return AudioFormat.MP3
        if (buf.readInt8(1) !== 0x49) return AudioFormat.MP3
        if (buf.readInt8(2) !== 0x46) return AudioFormat.MP3
        if (buf.readInt8(3) !== 0x46) return AudioFormat.MP3
        // WAVE magic: bytes 8-11 = "WAVE"
        if (buf.readInt8(8) !== 0x57) return AudioFormat.MP3
        if (buf.readInt8(9) !== 0x41) return AudioFormat.MP3
        if (buf.readInt8(10) !== 0x56) return AudioFormat.MP3
        if (buf.readInt8(11) !== 0x45) return AudioFormat.MP3
        // Only PCM (audioFormat == 1) with 16-bit samples
        if (buf.readInt16(20) !== 1) return AudioFormat.MP3
        if (buf.readInt16(34) !== 16) return AudioFormat.MP3
        return AudioFormat.WAV
    }

    private cleanupPlayback(): void {
        this._decoder = undefined
        const stream = this._activeStream
        if (stream !== undefined) {
            stream.close()
            this._activeStream = undefined
        }
    }

    private async decodeLoop(stream: ByteStream, label: string, preRead?: DirectBuffer, preReadSize?: int): Promise<void> {
        const decoder = Mp3Decoder.create()
        decoder.initStreaming()
        this._decoder = decoder

        const readBuf = new DirectBuffer(READ_BUF_SIZE)
        const pcmBuf = new DirectBuffer(PCM_BUF_SIZE)
        let totalFrames: int = 0
        let started: boolean = false
        let streamEof: boolean = false

        this.setState(AudioState.PLAYING)

        try {
            let firstBytes: int
            if (preRead !== undefined && preReadSize !== undefined && preReadSize > 0) {
                readBuf.copyFrom(preRead, 0, 0, preReadSize)
                preRead.close()
                firstBytes = preReadSize
            } else {
                firstBytes = await stream.read(readBuf, 0)
            }
            if (firstBytes <= 0) {
                throw new AudioClientError("No data from stream", AudioClientErrorCode.IO_ERROR)
            }
            decoder.feed(readBuf.address(), firstBytes)

            while (true) {
                if (this._cancelled) return

                if (this._sampleRate === 0) {
                    this._sampleRate = decoder.getSampleRate()
                    this._channels = decoder.getChannels()
                    if (this._sampleRate === 0) {
                        if (streamEof) break
                        const n = await stream.read(readBuf, 0)
                        if (n <= 0) {
                            streamEof = true
                            decoder.finishStreaming()
                        } else {
                            decoder.feed(readBuf.address(), n)
                        }
                        continue
                    }
                    const ringSize = this._sampleRate * this._channels * 2 * 4
                    this.player.open(this._sampleRate, this._channels, ringSize)
                    this._duration = decoder.getDuration()
                }

                const frames = decoder.decode(pcmBuf.address(), pcmBuf.length())

                if (frames <= 0) {
                    if (streamEof) break
                    if (this._cancelled) return
                    const n = await stream.read(readBuf, 0)
                    if (n <= 0) {
                        streamEof = true
                        decoder.finishStreaming()
                        const lastFrames = decoder.decode(pcmBuf.address(), pcmBuf.length())
                        if (lastFrames <= 0) break
                        totalFrames += lastFrames
                        const bytes = lastFrames * this._channels * 2
                        if (!started && totalFrames >= this._sampleRate / 4) {
                            this.player.play()
                            started = true
                        }
                        // @SuppressWarnings("unchecked-cast")
                        while (this.player.available() < bytes) await (this.player.needData() as Promise<undefined>)
                        this.player.write(pcmBuf.address(), bytes)
                        break
                    }
                    decoder.feed(readBuf.address(), n)
                    continue
                }

                totalFrames += frames
                const bytes = frames * this._channels * 2

                if (!started && totalFrames >= this._sampleRate / 4) {
                    this.player.play()
                    started = true
                }

                while (this.player.available() < bytes) {
                    if (this._cancelled) return
                    // @SuppressWarnings("unchecked-cast")
                    await (this.player.needData() as Promise<undefined>)
                }
                this.player.write(pcmBuf.address(), bytes)

                this._position = this.player.getPosition()
                this.reportPosition()
            }

            if (started) {
                if (!this.player.isPlaying()) this.player.play()
                while (this.player.buffered() > 0 && this.player.isPlaying()) {
                    if (this._cancelled) return
                    // @SuppressWarnings("unchecked-cast")
                    await (this.player.needData() as Promise<undefined>)
                    this._position = this.player.getPosition()
                    this.reportPosition()
                }
                this._position = this.player.getPosition()
            }

            if (!this._cancelled) {
                this.player.stop()
                this.cleanupPlayback()
                this.setState(AudioState.IDLE)
                const completionHandler = this.onCompletion
                if (completionHandler !== undefined) completionHandler()
            }
        } finally {
            readBuf.close()
            pcmBuf.close()
        }
    }

    private async wavStreamLoop(stream: ByteStream, sampleRate: int, channels: int): Promise<void> {
        if (channels !== 1 && channels !== 2) {
            throw new AudioClientError("WAV: unsupported channel count " + channels.toString(), AudioClientErrorCode.DECODE_ERROR)
        }
        if (sampleRate < 8000 || sampleRate > 96000) {
            throw new AudioClientError("WAV: unsupported sample rate " + sampleRate.toString(), AudioClientErrorCode.DECODE_ERROR)
        }

        const ringSize = sampleRate * channels * 2 * 4
        this._sampleRate = sampleRate
        this._channels = channels
        this._duration = -1.0
        this.player.open(sampleRate, channels, ringSize)

        const readBuf = new DirectBuffer(READ_BUF_SIZE)
        let totalFrames: int = 0
        let started: boolean = false

        this.setState(AudioState.PLAYING)

        try {
            while (true) {
                if (this._cancelled) return

                const bytesRead = await stream.read(readBuf, 0)
                if (bytesRead <= 0) break

                const frames = bytesRead / (channels * 2)
                totalFrames += frames

                while (this.player.available() < bytesRead) {
                    if (this._cancelled) return
                    // @SuppressWarnings("unchecked-cast")
                    await (this.player.needData() as Promise<undefined>)
                }
                this.player.write(readBuf.address(), bytesRead)

                if (!started && totalFrames >= sampleRate / 4) {
                    this.player.play()
                    started = true
                }

                this._position = this.player.getPosition()
                this.reportPosition()
            }

            // Drain remaining buffered audio
            if (started) {
                if (!this.player.isPlaying()) this.player.play()
                while (this.player.buffered() > 0 && this.player.isPlaying()) {
                    if (this._cancelled) return
                    // @SuppressWarnings("unchecked-cast")
                    await (this.player.needData() as Promise<undefined>)
                    this._position = this.player.getPosition()
                    this.reportPosition()
                }
                this._position = this.player.getPosition()
            }

            if (!this._cancelled) {
                this.player.stop()
                this.cleanupPlayback()
                this.setState(AudioState.IDLE)
                const completionHandler = this.onCompletion
                if (completionHandler !== undefined) completionHandler()
            }
        } finally {
            readBuf.close()
        }
    }

    private reportPosition(): void {
        const handler = this.onPositionChange
        if (handler !== undefined && this._position - this._lastReportedPos >= POSITION_REPORT_INTERVAL) {
            this._lastReportedPos = this._position
            handler(this._position)
        }
    }
}
