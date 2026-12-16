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

import { MutableState, scheduleCallback, RuntimeProfiler } from 'arkui.incremental.runtime'
import { CaptureStream, WavEncoder } from 'arktsx.audio-client'
import { DirectBuffer, Dispatcher, base64EncodeBuffer, writeBufferToFile, ensureDirSync } from 'arktsx.io'
import { getStorageDirectory } from 'arktsx.ui'

export enum RecorderState {
    IDLE,
    RECORDING,
    STOPPING,
}

export class VoiceRecordingResult {
    wavPath: string = ""
    base64: string = ""
    fileName: string = ""
    durationMs: number = 0
}

const SAMPLE_RATE: int = 16000
const CHANNELS: int = 1
const MAX_DURATION_SEC: number = 30.0
const SILENCE_THRESHOLD: number = 0.01
const SILENCE_TIMEOUT_SEC: number = 3.0
const MAX_LEVELS: int = 32
const LEVEL_UPDATE_INTERVAL_MS: long = 200

export class LevelRing {
    readonly data: number[] = []
    private head: int = 0
    private count: int = 0

    constructor() {
        for (let i: int = 0; i < MAX_LEVELS; i++) this.data.push(0.0)
    }

    push(value: number): void {
        if (this.count < MAX_LEVELS) {
            this.data[this.count] = value
            this.count++
        } else {
            this.data[this.head] = value
            this.head = (this.head + 1) % MAX_LEVELS
        }
    }

    get length(): int { return this.count }

    reset(): void {
        for (let i: int = 0; i < this.data.length; i++) this.data[i] = 0.0
        this.head = 0
        this.count = 0
    }
}

export class VoiceRecorder {
    readonly state: MutableState<RecorderState>
    readonly levelVersion: MutableState<int>
    readonly elapsedMs: MutableState<number>
    readonly result: MutableState<VoiceRecordingResult | undefined>

    private readonly appName: string
    private dispatcher: Dispatcher
    private stream: CaptureStream | undefined = undefined
    private localState: RecorderState = RecorderState.IDLE
    private onResultCallback: ((result: VoiceRecordingResult) => void) | undefined = undefined
    readonly levelRing: LevelRing = new LevelRing()

    constructor(
        dispatcher: Dispatcher,
        state: MutableState<RecorderState>,
        levelVersion: MutableState<int>,
        elapsedMs: MutableState<number>,
        result: MutableState<VoiceRecordingResult | undefined>,
        appName: string = "ArkUI3Chat",
    ) {
        this.dispatcher = dispatcher
        this.state = state
        this.levelVersion = levelVersion
        this.elapsedMs = elapsedMs
        this.result = result
        this.appName = appName
    }

    setOnResult(callback: (result: VoiceRecordingResult) => void): void {
        this.onResultCallback = callback
    }

    clearOnResult(): void {
        this.onResultCallback = undefined
    }

    start(): void {
        if (this.localState !== RecorderState.IDLE) return

        this.localState = RecorderState.RECORDING
        this.levelRing.reset()
        console.info(`[VoiceRecorder] start()`)

        scheduleCallback(() => {
            this.result.value = undefined
            this.levelVersion.value = 0
            this.elapsedMs.value = 0
        })

        this.dispatcher.setTimeoutAsync(async (): Promise<void> => {
            try {
                console.info(`[VoiceRecorder] creating CaptureStream`)
                const stream = new CaptureStream(SAMPLE_RATE, CHANNELS, MAX_DURATION_SEC)
                this.stream = stream
                console.info(`[VoiceRecorder] CaptureStream created, queuing RECORDING state`)
                scheduleCallback(() => { this.state.value = RecorderState.RECORDING })
                await this.captureLoop(stream)
            } catch (err) {
                console.error(`[VoiceRecorder] Capture failed: ${err}`)
                scheduleCallback(() => { this.state.value = RecorderState.IDLE })
            }
        }, 0)
    }

    stop(): void {
        if (this.localState !== RecorderState.RECORDING) {
            console.warn(`[VoiceRecorder] stop() called but not RECORDING (localState=${this.localState})`)
            return
        }
        console.info(`[VoiceRecorder] stop()`)
        this.localState = RecorderState.IDLE
        const s = this.stream
        if (s) {
            s.close()
        }
    }

    dispose(): void {
        this.stop()
    }

    private async captureLoop(stream: CaptureStream): Promise<void> {
        console.info(`[VoiceRecorder] captureLoop started`)
        let pcmBuf: DirectBuffer | undefined
        let readBuf: DirectBuffer | undefined

        try {
            const maxBytes: int = (MAX_DURATION_SEC * SAMPLE_RATE * CHANNELS * 2).toInt()
            pcmBuf = new DirectBuffer(maxBytes)
            readBuf = new DirectBuffer(8192)
            let offset: int = 0
            let silenceSamples: int = 0
            const maxSilenceSamples: int = (SILENCE_TIMEOUT_SEC * SAMPLE_RATE).toInt()
            const startTime: long = Date.now()
            let lastLevelUpdateMs: long = 0

            while (offset < maxBytes) {
                if (this.localState !== RecorderState.RECORDING) break

                if (stream.available() < 1) {
                    try {
                        await stream.hasData()
                    } catch (_e) {
                        if (this.localState !== RecorderState.RECORDING) break
                    }
                    if (this.localState !== RecorderState.RECORDING) break
                    if (stream.available() < 1) {
                        // setTimeoutAsync returns a timer id, not a Promise — no sleep here.
                        this.dispatcher.setTimeoutAsync(async (): Promise<void> => {}, 50)
                        continue
                    }
                }

                const n: int = await stream.read(readBuf, 0)
                if (n <= 0) continue
                pcmBuf.copyFrom(readBuf, 0, offset, n)
                offset += n

                // Compute RMS
                const sampleCount: int = n / 2
                let sum: double = 0.0
                for (let i: int = 0; i < sampleCount; i++) {
                    const raw: int = readBuf.readInt16(i * 2)
                    const sample: int = raw >= 32768 ? raw - 65536 : raw
                    const normalized: double = sample.toDouble() / 32768.0
                    sum += normalized * normalized
                }
                const rms: double = Math.sqrt(sum / sampleCount.toDouble())
                const elapsed: long = Date.now() - startTime

                // Throttle level updates to reduce GC pressure
                if (elapsed - lastLevelUpdateMs >= LEVEL_UPDATE_INTERVAL_MS) {
                    lastLevelUpdateMs = elapsed

                    // Use localState (not MutableState) for guard since MutableState
                    // is updated asynchronously on the main thread via scheduleCallback
                    if (this.localState !== RecorderState.RECORDING) return
                    scheduleCallback(() => {
                        this.elapsedMs.value = elapsed.toDouble()
                        this.levelVersion.value = this.levelVersion.value + 1
                    })
                    this.levelRing.push(rms)
                }

                // Silence detection
                if (rms < SILENCE_THRESHOLD) {
                    silenceSamples += sampleCount
                } else {
                    silenceSamples = 0
                }

                if (silenceSamples >= maxSilenceSamples) {
                    break
                }
            }

            readBuf.close()
            readBuf = undefined

            await this.encodeAndFinalize(pcmBuf, offset)
        } catch (err) {
            // Clean up native buffers on error
            try { readBuf?.close() } catch (_) {}
            try { pcmBuf?.close() } catch (_) {}
            console.error(`[VoiceRecorder] Recording failed: ${err}`)
            this.localState = RecorderState.IDLE
            scheduleCallback(() => { this.state.value = RecorderState.IDLE })
        }
    }

    private async encodeAndFinalize(pcmBuf: DirectBuffer, offset: int): Promise<void> {
        console.info(`[VoiceRecorder] encodeAndFinalize: offset=${offset}`)
        const totalSamples: int = offset / 2
        const minSamples: int = (SAMPLE_RATE * CHANNELS * 0.5).toInt()
        if (totalSamples < minSamples) {
            pcmBuf.close()
            this.localState = RecorderState.IDLE
            scheduleCallback(() => { this.state.value = RecorderState.IDLE })
            return
        }

        this.localState = RecorderState.STOPPING
        scheduleCallback(() => { this.state.value = RecorderState.STOPPING })

        let wavBuf: DirectBuffer | undefined
        try {
            const encoder = WavEncoder.create()
            encoder.open(SAMPLE_RATE, CHANNELS)
            encoder.write(pcmBuf.address(), offset)
            const wavSize: int = 44 + offset
            wavBuf = new DirectBuffer(wavSize)
            encoder.flush(wavBuf.address(), wavBuf.length())
            encoder.close()

            const id = Date.now()
            const fileName = `voice-${id}.wav`
            const storageDir = getStorageDirectory(this.appName)
            ensureDirSync(storageDir, 0o755)
            const tempPath = storageDir + "/" + fileName
            writeBufferToFile(tempPath, wavBuf)
            const base64 = base64EncodeBuffer(wavBuf)
            wavBuf.close()
            wavBuf = undefined

            const durationMs = offset.toDouble() / (SAMPLE_RATE.toDouble() * CHANNELS.toDouble() * 2) * 1000.0
            const recordingResult = new VoiceRecordingResult()
            recordingResult.wavPath = tempPath
            recordingResult.base64 = base64
            recordingResult.fileName = fileName
            recordingResult.durationMs = durationMs

            this.localState = RecorderState.IDLE
            scheduleCallback(() => {
                this.result.value = recordingResult
                this.state.value = RecorderState.IDLE
            })

            const cb = this.onResultCallback
            if (cb) {
                cb(recordingResult)
            }
        } catch (err) {
            try { wavBuf?.close() } catch (_) {}
            pcmBuf.close()
            console.error(`[VoiceRecorder] Encoding failed: ${err}`)
            this.localState = RecorderState.IDLE
            scheduleCallback(() => { this.state.value = RecorderState.IDLE })
            return
        }
        pcmBuf.close()
    }
}
