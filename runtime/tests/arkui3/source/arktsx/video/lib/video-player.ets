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

/**
 * VideoPlayer — the Video Stage 1 playback engine.
 *
 * Demuxes a container, feeds samples to a registry decoder session, and
 * presents RGBA frames on a presentation schedule (wall clock in M4; the
 * audio clock joins in M5). All pipeline state is owned by a single worker
 * dispatcher (single-writer discipline): public control methods only enqueue
 * worker closures, so no locks guard the pipeline.
 *
 * Frames are handed out through worker-thread callbacks (onFrame) into a
 * rotating ring of DirectBuffers; the sink stages them (e.g. into a
 * VideoTexture's thread-safe staging buffer) and hops to the main thread for
 * anything UI-facing. The engine itself never touches memo state.
 */

import { BinaryReader, DirectBuffer, Dispatcher, PipeWaiter, readFileBinarySync } from "arktsx.io"
import { pointer } from "@koalaui/interop"
import { StateManager, setCurrentStateManager } from "arkui.incremental.runtime"
import { HttpClient } from "arktsx.http-client"
import { AudioPlayer, Mp3Decoder } from "arktsx.audio"
import { MediaDemuxer } from "./generated"
import {
    DecodeStatus,
    MediaCodec,
    SampleStatus,
    TrackKind,
    VideoError,
    VideoSampleInfo,
    toMediaCodec,
    toTrackKind,
    toVideoError,
} from "./types"
import { DecoderSession, createDecoderSession, hasDecoderBackend } from "./decoder-registry"
import { FileVideoSource, NetworkVideoSource, VideoSource } from "./source"

/** Engine lifecycle. Numeric enum + string pair per house convention. */
export enum PlaybackState {
    IDLE = 0,
    PREPARING = 1,
    PREPARED = 2,
    PLAYING = 3,
    PAUSED = 4,
    COMPLETED = 5,
    FAILED = 6,
    CLOSED = 7,
}

/** Human-readable PlaybackState name (demo/test display). */
export function playbackStateToString(state: PlaybackState): string {
    switch (state) {
        case PlaybackState.IDLE: return "idle"
        case PlaybackState.PREPARING: return "preparing"
        case PlaybackState.PREPARED: return "prepared"
        case PlaybackState.PLAYING: return "playing"
        case PlaybackState.PAUSED: return "paused"
        case PlaybackState.COMPLETED: return "completed"
        case PlaybackState.FAILED: return "failed"
        case PlaybackState.CLOSED: return "closed"
    }
    return "unknown"
}

/**
 * Time source + async wait used by the presentation loop. Injectable so
 * headless tests can drive playback deterministically (ManualPlaybackClock)
 * while production uses the wall clock on the worker's dispatcher.
 */
export interface PlaybackClock {
    nowUs(): long
    sleepUs(durationUs: long): Promise<void>
}

/** Wall-clock PlaybackClock backed by Date.now() and Dispatcher.delay. */
export class WallPlaybackClock implements PlaybackClock {
    private readonly dispatcher: Dispatcher

    constructor(dispatcher: Dispatcher) {
        this.dispatcher = dispatcher
    }

    nowUs(): long {
        return (Date.now() * 1000).toLong()
    }

    sleepUs(durationUs: long): Promise<void> {
        // Sub-millisecond waits collapse to a 0 delay timer: the pump loop
        // re-checks the clock after every wake, so granularity is harmless.
        const ms: long = durationUs / 1000
        return this.dispatcher.delay(Long.toInt(ms > 0 ? ms : 0))
    }
}

/**
 * Deterministic clock for tests: time only moves when advanceUs() is called,
 * and sleepUs waiters are resolved by the same call. Test body, pump loop and
 * clock must share one thread (pass the test's dispatcher to the player).
 */
export class ManualPlaybackClock implements PlaybackClock {
    private currentUsValue: long = 0
    private waiters: ManualClockWaiter[] = []

    nowUs(): long {
        return this.currentUsValue
    }

    sleepUs(durationUs: long): Promise<void> {
        const dueUs = this.currentUsValue + durationUs
        return new Promise<void>((resolve: (value: undefined) => void) => {
            this.waiters.push(new ManualClockWaiter(dueUs, resolve))
        })
    }

    /** Move time forward, resolving every waiter that came due. */
    advanceUs(stepUs: long): void {
        this.currentUsValue = this.currentUsValue + stepUs
        const stillWaiting: ManualClockWaiter[] = []
        for (const waiter of this.waiters) {
            if (waiter.dueUs <= this.currentUsValue) {
                waiter.resolve(undefined)
            } else {
                stillWaiting.push(waiter)
            }
        }
        this.waiters = stillWaiting
    }
}

class ManualClockWaiter {
    readonly dueUs: long
    readonly resolve: (value: undefined) => void

    constructor(dueUs: long, resolve: (value: undefined) => void) {
        this.dueUs = dueUs
        this.resolve = resolve
    }
}

/**
 * Audio-master clock: presentation time is the audio device's playback
 * position (the master), so video frames sync to the audio even when the wall
 * clock drifts. sleepUs stays on the dispatcher's wall-clock timer — the audio
 * position advances in real time, so the sleep granularity is harmless.
 */
class AudioPlaybackClock implements PlaybackClock {
    private readonly audioPlayer: AudioPlayer
    private readonly dispatcher: Dispatcher

    constructor(audioPlayer: AudioPlayer, dispatcher: Dispatcher) {
        this.audioPlayer = audioPlayer
        this.dispatcher = dispatcher
    }

    nowUs(): long {
        return (this.audioPlayer.getPosition() * 1000000).toLong()
    }

    sleepUs(durationUs: long): Promise<void> {
        const ms: long = durationUs / 1000
        return this.dispatcher.delay(Long.toInt(ms > 0 ? ms : 0))
    }
}

/** One presented frame: a view over a ring slot, valid until the next onFrame. */
export class DecodedVideoFrame {
    private readonly pixels: DirectBuffer
    readonly width: int
    readonly height: int
    readonly ptsUs: long

    constructor(pixels: DirectBuffer, width: int, height: int, ptsUs: long) {
        this.pixels = pixels
        this.width = width
        this.height = height
        this.ptsUs = ptsUs
    }

    /** Native address of the RGBA_8888 payload. */
    address(): pointer {
        return this.pixels.address()
    }

    /** Payload size in bytes (width * height * 4). */
    sizeBytes(): int {
        return this.pixels.length()
    }

    /**
     * The engine ring slot backing this frame. Valid only until the next
     * onFrame callback — copy out (DirectBuffer.copyFrom) to keep the bytes.
     */
    buffer(): DirectBuffer {
        return this.pixels
    }
}

/** Construction options; every field has a working default. */
export class VideoPlayerOptions {
    /** Clock driving presentation; default = wall clock on the worker. */
    clock: PlaybackClock | undefined = undefined
    /** Dispatcher owning the pipeline; default = a private worker. */
    dispatcher: Dispatcher | undefined = undefined
    /**
     * App state manager captured on the main thread and bound to the worker
     * so sinks can scheduleCallback() from onFrame. Leave undefined in
     * headless tests.
     */
    stateManager: StateManager | undefined = undefined
    loop: boolean = false
}

// Present when the frame's pts is within this window of the clock (compensates
// scheduling jitter), drop when further than this behind it.
const PRESENT_AHEAD_US: long = 5000
const LATE_DROP_US: long = 40000
const AUDIO_STALL_MS = 1000
const RGBA_RING_SLOTS: int = 3
const INITIAL_SAMPLE_CAPACITY: int = 1024 * 1024
const INFO_CAPACITY: int = 32
const CONFIG_CAPACITY: int = 4096
const NETWORK_CHUNK_BYTES: int = 65536
const AUDIO_SAMPLE_CAPACITY: int = 32768 // one compressed MP3 frame is ≪ this
const AUDIO_PCM_CAPACITY: int = 8192 // decode output buffer (frames * channels * 2)

export class VideoPlayer {
    // --- Cross-thread snapshot fields (written on the worker only, except
    // close(), which writes stateValue = CLOSED from the calling thread so
    // the terminal state is observable synchronously). ---
    private stateValue: PlaybackState = PlaybackState.IDLE
    private trackWidth: int = 0
    private trackHeight: int = 0
    private frameWidth: int = 0
    private frameHeight: int = 0
    private durationUsValue: long = 0
    private anchorClockUs: long = 0
    private anchorPositionUs: long = 0
    private errorCodeValue: VideoError = VideoError.OK
    private errorTextValue: string = ""

    // --- Worker-owned pipeline state (single-writer). ---
    private readonly worker: Dispatcher
    private readonly ownsWorker: boolean
    private clock: PlaybackClock // swapped to audio-master once an audio track is found
    private readonly loop: boolean
    private fileBuffer: DirectBuffer | undefined = undefined
    private demuxer: MediaDemuxer | undefined = undefined
    private session: DecoderSession | undefined = undefined
    private videoTrack: int = -1
    private sampleBuffer: DirectBuffer | undefined = undefined
    private infoBuffer: DirectBuffer | undefined = undefined
    private rgbaRing: DirectBuffer[] = []
    // Ring replaced by a mid-stream resolution change; the pending frame may
    // still live in one of its slots, so it is closed one resize later.
    private retiredRing: DirectBuffer[] = []
    private ringIndex: int = 0
    private pendingReady: boolean = false
    private pendingPtsUs: long = 0
    // The decoded-but-unpresented frame: its exact slot and dimensions, kept
    // because a resolution change can swap the ring between decode and
    // present (ringIndex re-derivation would then hand out the wrong slot).
    private pendingSlot: DirectBuffer | undefined = undefined
    private pendingWidth: int = 0
    private pendingHeight: int = 0
    private endOfSamples: boolean = false
    private drainIndex: int = 0
    private lastSamplePtsUs: long = 0
    private previousSamplePtsUs: long = 0
    private generation: int = 0
    private closed: boolean = false

    // --- Audio pipeline (mp4a MP3 via arktsx.audio; PCM via direct write). ---
    private audioTrack: int = -1
    private audioCodec: MediaCodec = MediaCodec.NONE
    private mp3Decoder: Mp3Decoder | undefined = undefined
    private audioPlayer: AudioPlayer | undefined = undefined
    private audioSampleRate: int = 0
    private audioChannels: int = 0
    private audioSampleBuffer: DirectBuffer | undefined = undefined
    private audioPcmBuffer: DirectBuffer | undefined = undefined
    private muted: boolean = false
    private volume: float = 1.0f

    // --- Sink callbacks, invoked on the worker thread. ---
    onStateChanged: ((from: PlaybackState, to: PlaybackState) => void) | undefined = undefined
    onFrame: ((frame: DecodedVideoFrame) => void) | undefined = undefined
    onResolutionChanged: ((width: int, height: int) => void) | undefined = undefined
    onCompleted: (() => void) | undefined = undefined
    onError: ((code: VideoError, text: string) => void) | undefined = undefined

    constructor(options?: VideoPlayerOptions) {
        const opts = options === undefined ? new VideoPlayerOptions() : options
        const injected = opts.dispatcher
        if (injected !== undefined) {
            this.worker = injected
            this.ownsWorker = false
        } else {
            const pipeWaiter = PipeWaiter.create()
            if (pipeWaiter === undefined) {
                throw new Error("VideoPlayer: PipeWaiter.create() failed — cannot start the pipeline worker")
            }
            this.worker = new Dispatcher(pipeWaiter, undefined, undefined)
            this.ownsWorker = true
            const manager = opts.stateManager
            if (manager !== undefined) {
                // Bind the app's state manager to the worker before any
                // pipeline work so scheduleCallback() works from onFrame
                // callbacks. Equal-expiration timers fire in insertion order,
                // so this runs ahead of everything enqueued below (camera
                // precedent).
                this.worker.setTimeout((): void => {
                    setCurrentStateManager(manager)
                }, 0)
            }
        }
        const clock = opts.clock
        if (clock !== undefined) {
            this.clock = clock
        } else {
            this.clock = new WallPlaybackClock(this.worker)
        }
        this.loop = opts.loop
    }

    // --- Observables (safe from any thread; fields written on the worker). ---

    playbackState(): PlaybackState {
        return this.stateValue
    }

    isPlaying(): boolean {
        return this.stateValue === PlaybackState.PLAYING
    }

    width(): int {
        return this.frameWidth
    }

    height(): int {
        return this.frameHeight
    }

    durationUs(): long {
        return this.durationUsValue
    }

    positionUs(): long {
        if (this.stateValue === PlaybackState.PLAYING) {
            const elapsed = this.clock.nowUs() - this.anchorClockUs
            const advance: long = elapsed > 0 ? elapsed : 0
            return this.anchorPositionUs + advance
        }
        return this.anchorPositionUs
    }

    errorCode(): VideoError {
        return this.errorCodeValue
    }

    errorText(): string {
        return this.errorTextValue
    }

    // --- Control (enqueue on the worker). ---

    /**
     * Fetch the source, open the container, configure a decoder and decode the
     * first frame. Resolves false (with errorText() set) on failure.
     */
    load(source: VideoSource): Promise<boolean> {
        return new Promise<boolean>((resolve: (value: boolean) => void) => {
            this.enqueue((): void => {
                this.prepareOnWorker(source)
                    .then((ok: boolean): void => {
                        resolve(ok)
                    })
                    .catch((e: Error): void => {
                        this.fail(VideoError.INTERNAL, `load: ${e}`)
                        resolve(false)
                    })
            })
        })
    }

    play(): void {
        this.enqueue((): void => {
            this.playOnWorker()
        })
    }

    pause(): void {
        this.enqueue((): void => {
            if (this.stateValue !== PlaybackState.PLAYING) return
            this.anchorPositionUs = this.positionUs()
            this.audioPlayer?.pause()
            // Wake an audio feed parked on needData() so it observes the
            // generation bump instead of sleeping until the ring drains
            // (which never happens while the device is paused).
            this.audioPlayer?.unblockNeedData()
            this.setState(PlaybackState.PAUSED)
            this.generation++
        })
    }

    /** Seek to the keyframe at or before targetUs; resumes if was playing. */
    seekTo(targetUs: long): void {
        this.enqueue((): void => {
            this.seekOnWorker(targetUs)
        })
    }

    /** Set playback volume [0.0, 1.0]. Safe from any thread (enqueued). */
    setVolume(volume: float): void {
        this.enqueue((): void => {
            this.volume = volume < 0.0f ? 0.0f : (volume > 1.0f ? 1.0f : volume)
            if (!this.muted) {
                this.audioPlayer?.setVolume(this.volume)
            }
        })
    }

    /** Mute/unmute without disturbing the stored volume. */
    setMuted(muted: boolean): void {
        this.enqueue((): void => {
            this.muted = muted
            this.audioPlayer?.setVolume(muted ? 0.0f : this.volume)
        })
    }

    isMuted(): boolean {
        return this.muted
    }

    /** Stop playback and release the decoder; the source must be re-loaded. */
    stop(): void {
        this.enqueue((): void => {
            this.teardownPipeline()
            this.anchorPositionUs = 0
            this.setState(PlaybackState.IDLE)
        })
    }

    close(): void {
        if (this.closed) return
        this.closed = true
        // CLOSED is observable synchronously from the calling thread: sinks
        // are closing alongside, so no state-change callback fires for it.
        // setState() refuses to leave CLOSED afterwards, so a late in-flight
        // worker closure cannot clobber the terminal state.
        this.stateValue = PlaybackState.CLOSED
        // shutdown() cancels queued timers. Shut down the private dispatcher
        // from the teardown callback so closing a tab releases its native handles.
        this.worker.setTimeout((): void => {
            this.teardownPipeline()
            if (this.ownsWorker) this.worker.shutdown()
        }, 0)
    }

    // --- Worker side: preparation. ---

    private enqueue(action: () => void): void {
        if (this.closed) return
        this.worker.setTimeout(action, 0)
    }

    private async prepareOnWorker(source: VideoSource): Promise<boolean> {
        if (this.stateValue !== PlaybackState.IDLE) {
            this.fail(VideoError.INVALID_ARGUMENT, "load: player is not idle (stop() first)")
            return false
        }
        this.errorCodeValue = VideoError.OK
        this.errorTextValue = ""
        this.setState(PlaybackState.PREPARING)

        const data = await this.fetchSourceData(source)
        if (data === undefined) {
            return false // fetchSourceData already reported the error
        }
        if (this.closed) {
            // close() ran while the fetch was suspended: teardown may already
            // have executed; do not resurrect pipeline state on a dead player.
            data.close()
            return false
        }
        this.fileBuffer = data

        const demuxer = MediaDemuxer.create()
        const openCode = demuxer.open(data.address(), data.length().toLong())
        if (openCode !== VideoError.OK.valueOf()) {
            this.fail(toVideoErrorOrInternal(openCode), `load: open failed: ${demuxer.getLastError()}`)
            demuxer.close()
            return false
        }
        this.demuxer = demuxer

        const track = this.findVideoTrack(demuxer)
        if (track < 0) {
            this.fail(VideoError.UNSUPPORTED_TRACK, `load: ${demuxer.getContainerName()} has no video track`)
            return false
        }
        this.videoTrack = track
        this.trackWidth = demuxer.getTrackWidth(track)
        this.trackHeight = demuxer.getTrackHeight(track)
        if (this.trackWidth <= 0 || this.trackHeight <= 0) {
            this.fail(VideoError.UNSUPPORTED_TRACK, "load: track has no coded dimensions")
            return false
        }

        const codec = toMediaCodec(demuxer.getTrackCodec(track))
        if (codec === MediaCodec.UNSUPPORTED || codec === MediaCodec.NONE) {
            this.fail(VideoError.UNSUPPORTED_TRACK, `load: track codec is unsupported in this build`)
            return false
        }
        if (!hasDecoderBackend(codec)) {
            this.fail(
                VideoError.NO_DECODER_BACKEND,
                `load: no decoder backend registered for '${codec}' — import the backend package ` +
                    `and register it once at app entry, e.g. ` +
                    `import { registerGav1Backend } from "arktsx.video-codec-gav1"; registerGav1Backend()`)
            return false
        }

        const session = this.tryCreateSession(codec)
        if (session === undefined) {
            return false // tryCreateSession already reported the error
        }
        this.session = session

        const config = new DirectBuffer(CONFIG_CAPACITY)
        try {
            const configLength = demuxer.getTrackConfig(track, config.address(), config.length())
            if (configLength <= 0) {
                this.fail(VideoError.UNSUPPORTED_TRACK, `load: no codec config in track: ${demuxer.getLastError()}`)
                return false
            }
            // threadCount 1 forces libgav1 into non-frame-parallel mode: the
            // wrapper's enqueue-one → drain-to-frame discipline (and its
            // config priming) are only correct when the internal queue holds a
            // single temporal unit. 0 would auto-pick min(4, hw-1) → frame-
            // parallel, which the discipline does not handle and yields
            // garbage frames on multi-core machines (the decode goldens pin 1).
            const configureCode = session.configure(config.address(), configLength, 1)
            if (configureCode !== VideoError.OK.valueOf()) {
                this.fail(
                    toVideoErrorOrInternal(configureCode),
                    `load: configure failed: ${session.getLastErrorText()}`)
                return false
            }
        } finally {
            config.close()
        }

        this.durationUsValue = demuxer.getTrackDurationUs(track)
        this.sampleBuffer = new DirectBuffer(INITIAL_SAMPLE_CAPACITY)
        this.infoBuffer = new DirectBuffer(INFO_CAPACITY)
        this.allocateRing(this.trackWidth, this.trackHeight)

        // Prepare an audio track if one exists (MP3/PCM); AAC is silent.
        const audioTrack = this.findAudioTrack(demuxer)
        if (audioTrack >= 0) {
            this.setupAudio(demuxer, audioTrack)
        }

        // Decode + present the first frame so sinks can show it immediately.
        if (!this.decodeNextFrame()) {
            return false
        }
        this.presentPending()
        this.anchorPositionUs = 0
        this.setState(PlaybackState.PREPARED)
        return true
    }

    private async fetchSourceData(source: VideoSource): Promise<DirectBuffer | undefined> {
        if (source instanceof FileVideoSource) {
            // readFileBinarySync maps the file pages — zero copy, and the
            // demuxer keeps only a view, so the mapping must outlive it.
            return readFileBinarySync((source as FileVideoSource).path)
        }
        if (!(source instanceof NetworkVideoSource)) {
            this.fail(VideoError.INVALID_ARGUMENT, "load: unsupported video source")
            return undefined
        }
        const network = source as NetworkVideoSource
        // Tracked outside the try so the finally block frees native memory on
        // every exit path — a mid-stream failure must not leak the chunks read so far.
        const chunks: DirectBuffer[] = []
        let reader: BinaryReader | undefined = undefined
        try {
            const client = new HttpClient()
            const response = await client.GetBinary(network.url, { headers: network.headers })
            if (this.closed) return undefined
            reader = response.reader
            const statusCode = await response.getStatusCode()
            if (this.closed) return undefined
            if (statusCode < 200 || statusCode >= 300) {
                this.fail(VideoError.INVALID_ARGUMENT, `load: HTTP ${statusCode} for ${network.url}`)
                return undefined
            }
            while (true) {
                const chunk = new DirectBuffer(NETWORK_CHUNK_BYTES)
                chunks.push(chunk)
                const bytesRead = await response.reader.read(chunk, 0)
                if (this.closed) return undefined
                if (bytesRead <= 0) {
                    break
                }
                chunk.shrink(bytesRead)
            }
            return DirectBuffer.concat(chunks)
        } catch (e) {
            this.fail(VideoError.INTERNAL, `load: network error: ${e}`)
            return undefined
        } finally {
            for (let i: int = 0; i < chunks.length; i++) {
                chunks[i].close()
            }
            // Best effort: closing a connection that already broke mid-stream
            // may itself fail, and that must not mask the recorded error.
            try {
                await reader?.close()
            } catch (closeError) {
                console.error("[VideoPlayer] Failed to close response reader: " + String(closeError))
            }
        }
    }

    private findVideoTrack(demuxer: MediaDemuxer): int {
        const count = demuxer.getTrackCount()
        for (let track: int = 0; track < count; track++) {
            if (toTrackKind(demuxer.getTrackKind(track)) === TrackKind.VIDEO) {
                return track
            }
        }
        return -1
    }

    private findAudioTrack(demuxer: MediaDemuxer): int {
        const count = demuxer.getTrackCount()
        for (let track: int = 0; track < count; track++) {
            if (toTrackKind(demuxer.getTrackKind(track)) === TrackKind.AUDIO) {
                return track
            }
        }
        return -1
    }

    /**
     * Prepare the audio track for playback on the worker. MP3 (mp4a OTI 0x69/0x6B)
     * goes through Mp3Decoder streaming into an AudioPlayer ring; uncompressed
     * PCM (ipcm) is written straight to the ring. AAC is named-unsupported and
     * plays silently (video-only) — its samples are simply skipped in the feed.
     */
    private setupAudio(demuxer: MediaDemuxer, track: int): void {
        const codec = toMediaCodec(demuxer.getTrackCodec(track))
        this.audioTrack = track
        this.audioCodec = codec
        this.audioSampleRate = demuxer.getTrackSampleRate(track)
        this.audioChannels = demuxer.getTrackChannels(track)
        if (codec === MediaCodec.MP3) {
            const decoder = Mp3Decoder.create()
            decoder.initStreaming()
            this.mp3Decoder = decoder
            this.audioSampleBuffer = new DirectBuffer(AUDIO_SAMPLE_CAPACITY)
            this.audioPcmBuffer = new DirectBuffer(AUDIO_PCM_CAPACITY)
        }
        // Only MP3 and PCM can actually play; AAC is present but silent.
        if ((codec === MediaCodec.MP3 || codec === MediaCodec.PCM_S16LE) &&
            this.audioSampleRate > 0 && this.audioChannels > 0) {
            const player = AudioPlayer.create()
            const ringSize = this.audioSampleRate * this.audioChannels * 2 * 4
            const openResult = player.open(this.audioSampleRate, this.audioChannels, ringSize)
            if (openResult !== 0) {
                // No usable audio device (headless / no sound card): degrade to
                // video-only playback on the wall clock. Swapping in the
                // audio-master clock against a dead device would read a frozen
                // position and stall every frame, so leave this.clock as-is.
                console.warn(`[VideoPlayer] audio device open failed (code ${openResult}); playing video-only`)
                return
            }
            player.setVolume(this.muted ? 0.0f : this.volume)
            this.audioPlayer = player
            // Audio is the master clock: video frames sync to the device position.
            this.clock = new AudioPlaybackClock(player, this.worker)
        }
    }

    private tryCreateSession(codec: MediaCodec): DecoderSession | undefined {
        try {
            return createDecoderSession(codec)
        } catch (e) {
            this.fail(VideoError.NO_DECODER_BACKEND, `load: ${e}`)
            return undefined
        }
    }

    // --- Worker side: playback loop. ---

    private playOnWorker(): void {
        if (this.closed) return
        if (this.stateValue === PlaybackState.PREPARED || this.stateValue === PlaybackState.PAUSED) {
            this.startPump()
            return
        }
        if (this.stateValue === PlaybackState.COMPLETED) {
            this.rewindForReplay()
            return
        }
    }

    private rewindForReplay(): void {
        this.seekPipeline(0)
        this.startPump()
    }

    private startPump(): void {
        // Anchor while the state is still non-PLAYING so positionUs() reads
        // the frozen anchor rather than extrapolating from the new clock base.
        this.anchorPositionUs = this.positionUsForAnchor()
        this.anchorClockUs = this.clock.nowUs()
        this.setState(PlaybackState.PLAYING)
        this.generation++
        const generation = this.generation
        this.worker.setTimeoutAsync((): Promise<void> => {
            return this.runPump(generation)
        }, 0)
        this.restartAudioFeed()
    }

    /**
     * Start (or restart) the audio device and its feed loop for the current
     * generation. Called from startPump, after a seek re-opened the device,
     * and at a loop wrap — every path where the audio pipeline must come
     * back up alongside the pump. play() begins emitting (silence until the
     * ring fills), then runAudioFeed keeps it topped up with needData()
     * backpressure.
     */
    private restartAudioFeed(): void {
        if (this.audioPlayer === undefined || this.audioCodec === MediaCodec.AAC) return
        const player = this.audioPlayer!
        player.play()
        const generation = this.generation
        this.worker.setTimeoutAsync((): Promise<void> => {
            return this.runAudioFeed(generation)
        }, 0)
    }

    /**
     * Feed compressed audio samples to the decoder (MP3) or write raw PCM
     * (ipcm) straight into the AudioPlayer ring, paced by needData() so the
     * feed never runs ahead of the device.
     */
    private async runAudioFeed(generation: int): Promise<void> {
        if (this.audioPlayer === undefined || this.audioCodec === MediaCodec.AAC) return
        const player = this.audioPlayer!
        try {
            let audioEos = false
            while (!this.closed && this.generation === generation) {
                if (this.stateValue !== PlaybackState.PLAYING) return
                if (!audioEos) {
                    const status = this.demuxer!.readSample(
                        this.audioTrack, this.audioSampleBuffer!.address(),
                        this.audioSampleBuffer!.length(), this.infoBuffer!.address())
                    if (status === SampleStatus.EOS.valueOf()) {
                        audioEos = true
                        this.mp3Decoder?.finishStreaming()
                    } else if (status === SampleStatus.OK.valueOf()) {
                        const info = VideoSampleInfo.fromInfoArray(this.infoBuffer!)
                        if (this.audioCodec === MediaCodec.MP3) {
                            this.mp3Decoder!.feed(this.audioSampleBuffer!.address(), info.sizeBytes)
                        } else {
                            if (!(await this.writePcm(generation, player, this.audioSampleBuffer!, info.sizeBytes))) {
                                return
                            }
                        }
                    } else {
                        this.fail(VideoError.DECODER_ERROR, `audio readSample: ${this.demuxer!.getLastError()}`)
                        return
                    }
                }
                if (this.audioCodec === MediaCodec.MP3) {
                    while (true) {
                        const frames = this.mp3Decoder!.decode(
                            this.audioPcmBuffer!.address(), this.audioPcmBuffer!.length())
                        if (frames <= 0) {
                            if (audioEos) return // drained
                            break // need more input
                        }
                        if (!(await this.writePcm(generation, player, this.audioPcmBuffer!, frames * this.audioChannels * 2))) {
                            return
                        }
                    }
                } else if (audioEos) {
                    return // PCM drained
                }
            }
        } catch (e) {
            if (!this.closed) {
                this.fail(VideoError.INTERNAL, `audio feed: ${e}`)
            }
        }
    }

    /**
     * Write PCM into the ring, parking on needData() while it is full.
     * Returns false when the write was cancelled: a pause/seek/stop bumped
     * the generation while parked (or the space opened only after a newer
     * feed took over) — the caller must return instead of writing stale PCM
     * out of order.
     */
    private async writePcm(generation: int, player: AudioPlayer, buffer: DirectBuffer, bytes: int): Promise<boolean> {
        while (player.available() < bytes) {
            await (player.needData() as Promise<undefined>)
            if (this.closed || this.generation !== generation) return false
        }
        if (this.closed || this.generation !== generation) return false
        player.write(buffer.address(), bytes)
        return true
    }

    private async runPump(generation: int): Promise<void> {
        let lastPosition: long = -1
        let lastAdvance = Date.now()
        try {
            while (!this.closed && this.generation === generation) {
                if (this.stateValue !== PlaybackState.PLAYING) {
                    return
                }
                if (!this.ensurePendingFrame()) {
                    return
                }
                const nowUs = this.positionUs()
                const lateByUs = nowUs - this.pendingPtsUs
                if (lateByUs > LATE_DROP_US) {
                    this.pendingReady = false // too late to be worth showing
                    continue
                }
                if (nowUs + PRESENT_AHEAD_US >= this.pendingPtsUs) {
                    this.presentPending()
                    continue
                }
                // Some audio backends open successfully but never consume a sample.
                // A frozen audio clock would leave the first video frame on screen forever.
                const audio = this.audioPlayer
                if (audio !== undefined) {
                    if (nowUs !== lastPosition) {
                        lastPosition = nowUs
                        lastAdvance = Date.now()
                    } else if (Date.now() - lastAdvance >= AUDIO_STALL_MS) {
                        console.warn("[VideoPlayer] Audio clock stopped advancing. Continuing without audio.")
                        // Invalidate the feed before waking any writer blocked on the full ring.
                        this.generation++
                        generation = this.generation
                        audio.unblockNeedData()
                        audio.stop()
                        this.audioPlayer = undefined
                        this.clock = new WallPlaybackClock(this.worker)
                        this.anchorPositionUs = nowUs
                        this.anchorClockUs = this.clock.nowUs()
                    }
                }
                await this.clock.sleepUs(this.pendingPtsUs - PRESENT_AHEAD_US - nowUs)
            }
        } catch (e) {
            // close()/shutdown() rejects in-flight dispatcher sleeps with
            // "Timer cancelled" — that is the intended stop path, not a fault.
            if (!this.closed) {
                this.fail(VideoError.INTERNAL, `playback loop: ${e}`)
            }
        }
    }

    private positionUsForAnchor(): long {
        return this.stateValue === PlaybackState.PLAYING ? this.positionUs() : this.anchorPositionUs
    }

    /**
     * Decode ahead until a frame is pending. Returns false once the stream is
     * fully drained (completion handled by the caller) or after a failure.
     */
    private ensurePendingFrame(): boolean {
        if (this.pendingReady) return true
        if (!this.decodeNextFrame()) {
            if (this.stateValue === PlaybackState.PLAYING || this.stateValue === PlaybackState.PAUSED) {
                this.completePlayback()
            }
            // A loop restart rewinds the stream and stays PLAYING; keep pumping
            // (frame 0 was just presented by seekPipeline inside completePlayback).
            return this.loop && this.stateValue === PlaybackState.PLAYING
        }
        return true
    }

    private completePlayback(): void {
        this.anchorPositionUs = this.durationUsValue
        if (this.loop) {
            // Wrap: seekPipeline(0) re-opens the audio device (stop() is
            // destructive) and restartAudioFeed brings the feed back up —
            // without it the audio-master clock freezes at 0 and the pump
            // never presents past frame 0 of the next pass.
            this.seekPipeline(0)
            this.anchorClockUs = this.clock.nowUs()
            this.anchorPositionUs = 0
            this.restartAudioFeed()
            return
        }
        this.setState(PlaybackState.COMPLETED)
        this.generation++
        const completed = this.onCompleted
        if (completed !== undefined) {
            completed()
        }
    }

    /**
     * Pull one displayable frame into the next ring slot. Returns false on
     * failure or when samples and the decoder reorder tail are exhausted.
     */
    private decodeNextFrame(): boolean {
        while (!this.endOfSamples) {
            const sample = this.sampleBuffer!
            const info = this.infoBuffer!
            const status = this.demuxer!.readSample(this.videoTrack, sample.address(), sample.length(), info.address())
            if (status === SampleStatus.EOS.valueOf()) {
                this.endOfSamples = true
                break
            }
            if (status === SampleStatus.BUFFER_TOO_SMALL.valueOf()) {
                // A code, not error text: readSample left the cursor in place.
                this.growSampleBuffer()
                continue
            }
            if (status !== SampleStatus.OK.valueOf()) {
                this.fail(
                    VideoError.DECODER_ERROR,
                    `readSample failed: ${this.demuxer!.getLastError()}`)
                return false
            }
            const sampleInfo = VideoSampleInfo.fromInfoArray(info)
            const slot = this.rgbaRing[this.ringIndex % RGBA_RING_SLOTS]
            const decodeStatus = this.session!.decode(
                sample.address(), sampleInfo.sizeBytes, slot.address(), slot.length())
            if (decodeStatus === DecodeStatus.FRAME_READY.valueOf()) {
                this.recordDecodedFrame(sampleInfo.ptsUs, slot)
                return true
            }
            if (decodeStatus === DecodeStatus.ERROR.valueOf()) {
                // A mid-stream resolution growth decodes into a too-small
                // slot before the new size is knowable — re-size the ring
                // and keep going rather than failing the stream (the frame
                // that reported the new size is lost, the next one decodes).
                if (this.ringGrewForResolution()) {
                    continue
                }
                this.fail(
                    VideoError.DECODER_ERROR,
                    `decode failed: ${this.session!.getLastErrorText()}`)
                return false
            }
            // NEED_MORE_INPUT: B-frame reorder — keep feeding samples.
        }

        // Sample stream exhausted: drain the decoder's reorder tail. Flush
        // frames carry no timestamps; extrapolate from the last sample gap.
        const slot = this.rgbaRing[this.ringIndex % RGBA_RING_SLOTS]
        while (this.drainIndex < RGBA_RING_SLOTS + 8) {
            const flushStatus = this.session!.flush(slot.address(), slot.length())
            if (flushStatus === DecodeStatus.FRAME_READY.valueOf()) {
                const gap = this.lastSamplePtsUs - this.previousSamplePtsUs
                this.recordDecodedFrame(this.lastSamplePtsUs + gap * (this.drainIndex + 1).toLong(), slot)
                this.drainIndex++
                return true
            }
            if (flushStatus === DecodeStatus.ERROR.valueOf()) {
                this.fail(
                    VideoError.DECODER_ERROR,
                    `flush failed: ${this.session!.getLastErrorText()}`)
                return false
            }
            break // EOS: nothing buffered
        }
        return false
    }

    private recordDecodedFrame(ptsUs: long, slot: DirectBuffer): void {
        this.previousSamplePtsUs = this.lastSamplePtsUs
        this.lastSamplePtsUs = ptsUs
        this.pendingPtsUs = ptsUs
        this.pendingSlot = slot
        // Snap the frame's dimensions before checkResolution() can swap
        // frameWidth/Height for the NEXT frame after a mid-stream resize.
        this.pendingWidth = this.session!.getWidth()
        this.pendingHeight = this.session!.getHeight()
        this.pendingReady = true
        this.ringIndex++
        this.checkResolution()
    }

    /**
     * True when the decoder reports dimensions larger than the current ring
     * (a mid-stream size change surfaced as a decode capacity failure);
     * re-sizes the ring and fires onResolutionChanged.
     */
    private ringGrewForResolution(): boolean {
        const width = this.session!.getWidth()
        const height = this.session!.getHeight()
        if (width <= 0 || height <= 0) return false
        const slotBytes = this.rgbaRing.length > 0 ? this.rgbaRing[0].length() : 0
        if (width * height * 4 <= slotBytes) return false
        this.frameWidth = width
        this.frameHeight = height
        this.allocateRing(width, height)
        const changed = this.onResolutionChanged
        if (changed !== undefined) {
            changed(width, height)
        }
        return true
    }

    /** Double the sample buffer; readSample left the cursor in place. */
    private growSampleBuffer(): void {
        const old = this.sampleBuffer!
        const grown = new DirectBuffer(old.length() * 2)
        this.sampleBuffer = grown
        old.close()
    }

    private checkResolution(): void {
        const width = this.session!.getWidth()
        const height = this.session!.getHeight()
        if (width <= 0 || height <= 0) return
        if (width === this.frameWidth && height === this.frameHeight) return
        const firstFrame = this.frameWidth === 0
        this.frameWidth = width
        this.frameHeight = height
        if (!firstFrame) {
            this.allocateRing(width, height)
        }
        const changed = this.onResolutionChanged
        if (changed !== undefined) {
            changed(width, height)
        }
    }

    private presentPending(): void {
        if (!this.pendingReady) return
        const slot = this.pendingSlot
        if (slot === undefined) return
        this.pendingReady = false
        // Snap the anchor to "at the current clock, position = this frame's pts".
        // Updating only anchorPositionUs (the old code) left anchorClockUs at the
        // start time, so positionUs() = lastPts + elapsed → every later frame was
        // immediately "due" and the pump ran at decode speed instead of 24 fps.
        this.anchorPositionUs = this.pendingPtsUs
        this.anchorClockUs = this.clock.nowUs()
        const frame = new DecodedVideoFrame(
            slot, this.pendingWidth, this.pendingHeight, this.pendingPtsUs)
        const presented = this.onFrame
        if (presented !== undefined) {
            presented(frame)
        }
    }

    // --- Worker side: seek. ---

    private seekOnWorker(targetUs: long): void {
        if (this.closed) return
        const seekable = this.stateValue === PlaybackState.PREPARED
            || this.stateValue === PlaybackState.PAUSED
            || this.stateValue === PlaybackState.PLAYING
            || this.stateValue === PlaybackState.COMPLETED
        if (!seekable || this.demuxer === undefined || this.session === undefined) {
            return
        }
        const wasPlaying = this.stateValue === PlaybackState.PLAYING
        if (wasPlaying) {
            this.generation++
            this.setState(PlaybackState.PAUSED)
        }
        // Async: the decode-forward yields to the worker between frames so
        // control calls and the audio feed stay responsive during a long GOP.
        this.worker.setTimeoutAsync((): Promise<void> => {
            return this.seekPipelineAsync(targetUs).then((): void => {
                if (wasPlaying && !this.closed && this.stateValue === PlaybackState.PAUSED) {
                    this.startPump()
                }
            })
        }, 0)
    }

    /**
     * Position the demuxer at the keyframe <= target and decode forward to the
     * first frame at/after the target, presenting it. The sync form runs to
     * completion on the worker (loop wrap, where the pump is between passes);
     * the async form yields every few decodes so a user seek stays responsive.
     */
    private async seekPipelineAsync(targetUs: long): Promise<void> {
        let sinceYield = 0
        const bounded = this.seekPipelinePrepare(targetUs)
        if (bounded < 0) return
        while (true) {
            if (!this.decodeNextFrame()) {
                if (this.stateValue === PlaybackState.PLAYING) {
                    this.completePlayback()
                }
                return
            }
            if (this.pendingPtsUs >= bounded) {
                this.presentPending()
                this.anchorPositionUs = bounded
                return
            }
            this.pendingReady = false
            sinceYield++
            if (sinceYield >= 8) {
                sinceYield = 0
                await this.worker.delay(0)
                if (this.closed) return
            }
        }
    }

    private seekPipeline(targetUs: long): void {
        const bounded = this.seekPipelinePrepare(targetUs)
        if (bounded < 0) return
        while (true) {
            if (!this.decodeNextFrame()) {
                if (this.stateValue === PlaybackState.PLAYING) {
                    this.completePlayback()
                }
                return
            }
            if (this.pendingPtsUs >= bounded) {
                this.presentPending()
                this.anchorPositionUs = bounded
                return
            }
            this.pendingReady = false
        }
    }

    /** Shared seek preamble: reset pipeline state and land the demuxer. */
    private seekPipelinePrepare(targetUs: long): long {
        const invalidSeek: long = -1
        const bounded: long = targetUs < 0 ? 0 : (targetUs > this.durationUsValue ? this.durationUsValue : targetUs)
        this.session!.flushToIdle()
        this.pendingReady = false
        this.pendingSlot = undefined
        this.endOfSamples = false
        this.drainIndex = 0
        this.ringIndex = 0
        this.lastSamplePtsUs = 0
        this.previousSamplePtsUs = 0
        const landedUs = this.demuxer!.seekTrack(this.videoTrack, bounded)
        if (landedUs < 0) {
            this.fail(
                toVideoErrorOrInternal(Long.toInt(-landedUs)),
                `seek failed: ${this.demuxer!.getLastError()}`)
            return invalidSeek
        }
        this.resetAudioForSeek(bounded)
        return bounded
    }

    /**
     * Re-open the audio device for the new position, reset the decoder, and
     * re-seek the audio track. stop() alone is destructive (the device is
     * un-inited and getPosition() returns 0 forever), which would freeze the
     * audio-master clock and wedge playback on the seek frame.
     */
    private resetAudioForSeek(targetUs: long): void {
        if (this.audioPlayer === undefined || this.audioCodec === MediaCodec.AAC) return
        const player = this.audioPlayer!
        player.stop()
        const ringSize = this.audioSampleRate * this.audioChannels * 2 * 4
        const reopened = player.open(this.audioSampleRate, this.audioChannels, ringSize)
        if (reopened !== 0) {
            // Device vanished between load and seek: fall back to video-only
            // on the wall clock rather than freeze on a dead master clock.
            console.warn(`[VideoPlayer] audio device re-open failed (code ${reopened}); video-only from seek`)
            this.audioPlayer = undefined
            this.clock = new WallPlaybackClock(this.worker)
            return
        }
        player.setVolume(this.muted ? 0.0f : this.volume)
        const decoder = this.mp3Decoder
        if (decoder !== undefined) {
            decoder.initStreaming()
        }
        this.demuxer!.seekTrack(this.audioTrack, targetUs)
    }

    // --- Worker side: state + teardown. ---

    private setState(state: PlaybackState): void {
        const from = this.stateValue
        if (from === state) return
        if (this.closed && state !== PlaybackState.CLOSED) return
        this.stateValue = state
        const changed = this.onStateChanged
        if (changed !== undefined) {
            changed(from, state)
        }
    }

    private fail(code: VideoError, text: string): void {
        // A load or pump iteration that was in flight when close() ran must
        // not surface as FAILED (or fire onError into a torn-down sink).
        if (this.closed) return
        this.errorCodeValue = code
        this.errorTextValue = text
        console.error(`[VideoPlayer] ${code}: ${text}`)
        this.setState(PlaybackState.FAILED)
        const failed = this.onError
        if (failed !== undefined) {
            failed(code, text)
        }
    }

    private allocateRing(width: int, height: int): void {
        // Retire the outgoing rings instead of closing them: the pending
        // frame may still live in one of its slots until presented, and a
        // consumer holding a DecodedVideoFrame keeps that slot valid. At
        // most one ring is retired at a time — closed on the next resize
        // or teardown.
        for (let i: int = 0; i < this.retiredRing.length; i++) {
            this.retiredRing[i].close()
        }
        this.retiredRing = this.rgbaRing
        this.rgbaRing = []
        const bytes = width * height * 4
        for (let i: int = 0; i < RGBA_RING_SLOTS; i++) {
            this.rgbaRing.push(new DirectBuffer(bytes))
        }
        this.ringIndex = 0
    }

    private teardownPipeline(): void {
        this.generation++
        this.pendingReady = false
        this.pendingSlot = undefined
        // Audio teardown: stop the device, drop decoder + buffers (the
        // Finalizable peers free their native state on GC; stop() halts the
        // playback thread so nothing races the demuxer/file teardown below).
        this.audioPlayer?.stop()
        this.audioPlayer = undefined
        this.mp3Decoder?.finishStreaming()
        this.mp3Decoder = undefined
        this.audioSampleBuffer?.close()
        this.audioSampleBuffer = undefined
        this.audioPcmBuffer?.close()
        this.audioPcmBuffer = undefined
        this.audioTrack = -1
        this.audioCodec = MediaCodec.NONE
        this.audioSampleRate = 0
        this.audioChannels = 0
        this.clock = new WallPlaybackClock(this.worker)

        if (this.session !== undefined) {
            this.session!.close()
            this.session = undefined
        }
        if (this.demuxer !== undefined) {
            this.demuxer!.close()
            this.demuxer = undefined
        }
        this.sampleBuffer?.close()
        this.sampleBuffer = undefined
        this.infoBuffer?.close()
        this.infoBuffer = undefined
        for (let i: int = 0; i < this.rgbaRing.length; i++) {
            this.rgbaRing[i].close()
        }
        this.rgbaRing = []
        for (let i: int = 0; i < this.retiredRing.length; i++) {
            this.retiredRing[i].close()
        }
        this.retiredRing = []
        this.fileBuffer?.close()
        this.fileBuffer = undefined
        this.endOfSamples = false
        this.drainIndex = 0
        this.videoTrack = -1
        this.trackWidth = 0
        this.trackHeight = 0
        this.frameWidth = 0
        this.frameHeight = 0
        this.durationUsValue = 0
    }
}

/** Native result code -> VideoError, keeping INTERNAL for unknown values. */
function toVideoErrorOrInternal(code: int): VideoError {
    if (code >= 0 && code <= 10) {
        return toVideoError(code)
    }
    return VideoError.INTERNAL
}
