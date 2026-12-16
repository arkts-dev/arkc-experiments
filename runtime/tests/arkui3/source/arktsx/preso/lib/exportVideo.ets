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

import { memo } from "arkui.incremental.runtime.annotations"
import {
    ApplicationContext,
    ApplicationControl,
    ApplicationOptions,
    LocalizedStrings,
    RunApplication,
    Theme,
} from "arktsx.ui"
import { FrameData } from "arktsx.graphics"
import { DirectBuffer, Process, ensureDirSync, writeBinarySync, writeFileSync } from "arktsx.io"
import { PresoDeck, PresoSlide, slideIndexName } from "./deck"
import { SlideCursor } from "./presentation"
import { DeckPlayer, presoSwipeOptions, PresoPlayerState } from "./player"
import { SlideSubtitle } from "./subtitle"
import { SlideTransitionKind } from "./transition"
import { NarrationSource, narrateDeckToMp3s, shellQuote, voiceForLanguage } from "./narration"

/**
 * Video export renders every fully-revealed slide to a JPEG still, voices each
 * one with edge-tts, then hands both to ffmpeg (spawned as subprocesses) to
 * encode a narrated MP4. The render loop mirrors [exportDeckToPdf]; only the
 * encode/mux step leaves the process, because the framework ships no video
 * encoder or muxer.
 */

/** Options for [exportDeckToVideo]. */
export interface ExportVideoOptions {
    /** edge-tts voice name (default "en-US-AvaNeural"). */
    // @SuppressWarnings("optional-interface-property")
    voice?: string
    /** Narration language (ISO-639-1 or edge-tts locale prefix). Selects the slide's localized notes and a default voice for that language. */
    // @SuppressWarnings("optional-interface-property")
    language?: string
    /**
     * Burn the slides' notes in this language in as a caption. Independent of
     * [language] — narrate in English, caption in Chinese — and empty (the
     * default) leaves the video uncaptioned.
     */
    // @SuppressWarnings("optional-interface-property")
    subtitleLanguage?: string
    /** Where narration text comes from (default Notes — notes with a title fallback). */
    // @SuppressWarnings("optional-interface-property")
    narrate?: NarrationSource
    /** Minimum on-screen time in ms for slides without narration (default 3000, floored to whole seconds). */
    // @SuppressWarnings("optional-interface-property")
    minSlideMs?: int
    /** Video frame rate (default 30). In live mode this is also the capture cadence. */
    // @SuppressWarnings("optional-interface-property")
    fps?: int
    /** JPEG still quality 1–100 (default 92). */
    // @SuppressWarnings("optional-interface-property")
    quality?: int
    /** Pixel multiplier for captured stills (default 1, clamped to ≥1). Stills re-rasterize from the slide's vector picture, so 2 exports a 1280×720 deck as a sharp 2560×1440 video — not an upscale. */
    // @SuppressWarnings("optional-interface-property")
    scale?: int
    /** How the video is produced (default [ExportMode.Stills]). */
    // @SuppressWarnings("optional-interface-property")
    mode?: ExportMode
    /** Design tokens for the deck. Default: [DEFAULT_SLIDE_THEME]. */
    // @SuppressWarnings("optional-interface-property")
    theme?: Theme
    /** Localized strings for the deck; slide `tr()` calls resolve against it. */
    // @SuppressWarnings("optional-interface-property")
    strings?: LocalizedStrings
    /** Live mode: transition played between slides (default Fade). */
    // @SuppressWarnings("optional-interface-property")
    transition?: SlideTransitionKind
    /** Live mode: slide transition duration in ms (default 300). */
    // @SuppressWarnings("optional-interface-property")
    transitionDurationMs?: int
    /** Live mode: ms from one fragment advance to the next (default 1000 — the 250ms reveal animation plays inside it). */
    // @SuppressWarnings("optional-interface-property")
    fragmentHoldMs?: int
    /** Live mode: ms to hold the slide's final state before moving on (default 600; narration pads beyond it by cloning the last frame). */
    // @SuppressWarnings("optional-interface-property")
    tailHoldMs?: int
    /** Delay in ms before capture — must outlast the 600ms Reveal animation (default 700). */
    // @SuppressWarnings("optional-interface-property")
    settleMs?: int
    /** Working directory for intermediate stills/audio (default: `<output>.frames/`). */
    // @SuppressWarnings("optional-interface-property")
    workDir?: string
    /**
     * edge-tts executable (default "edge-tts"). Commands run through
     * `/bin/sh -c`, so a bare name resolves via the caller's PATH — an
     * embedding running exports under a less-trusted environment should pass
     * an explicit absolute path.
     */
    // @SuppressWarnings("optional-interface-property")
    edgeTtsCommand?: string
    /** ffmpeg executable (default "ffmpeg"; resolved via PATH, see [ExportVideoOptions.edgeTtsCommand]). */
    // @SuppressWarnings("optional-interface-property")
    ffmpegCommand?: string
    /** ffprobe executable for live-mode audio durations (default "ffprobe"; resolved via PATH, see [ExportVideoOptions.edgeTtsCommand]). */
    // @SuppressWarnings("optional-interface-property")
    ffprobeCommand?: string
}

/** How [exportDeckToVideo] produces the video. */
export enum ExportMode {
    /** One JPEG of each slide's final state — fast, no motion. */
    Stills = 0,
    /** Real-time frame capture: slide transitions and in-slide reveal animations play and are recorded. */
    Live = 1,
}

/** Maps a `--mode` value to an [ExportMode]; throws on an unknown value. */
export function parseExportMode(value: string): ExportMode {
    if (value === "live") return ExportMode.Live
    if (value === "stills") return ExportMode.Stills
    throw new Error(`unknown export mode "${value}" (expected live or stills)`)
}

/** Working directory beside the output path where stills/audio/segments are staged. */
export function workDirFor(outputPath: string): string {
    const slash = outputPath.lastIndexOf("/")
    if (slash < 0) return `${outputPath}.frames`
    return `${outputPath.substring(0, slash)}/${outputPath.substring(slash + 1)}.frames`
}

/** Still pixel multiplier from the options, clamped to ≥1. */
export function stillScaleOf(options: ExportVideoOptions): int {
    const requested = options.scale ?? 1
    return requested < 1 ? 1 : requested
}

/** Per-slide capture plan for live mode: when fragments advance and how many frames result. */
export interface LiveCapturePlan {
    /** Fragment states the slide walks through (0..fragmentCount). */
    fragmentCount: int
    /** ms captured before the first fragment advance — covers the slide-entry transition. */
    entryMs: int
    /** ms between fragment advances. */
    perFragmentMs: int
    /** ms held on the final fragment state. */
    tailMs: int
    /** Total capture duration in ms. */
    totalMs: int
    /** Frame count at the export fps. */
    frames: int
}

/** Capture plan for a slide with `fragmentCount` reveals under the live-mode options. */
export function livePlanFor(fragmentCount: int, options: ExportVideoOptions): LiveCapturePlan {
    const kind = options.transition ?? SlideTransitionKind.Fade
    const transitionMs = options.transitionDurationMs ?? 300
    // No transition to play: still settle past any incidental relayout.
    const entryMs = kind == SlideTransitionKind.None ? 350 : transitionMs + 150
    const perFragmentMs = options.fragmentHoldMs ?? 1000
    const tailMs = options.tailHoldMs ?? 600
    const totalMs = entryMs + fragmentCount * perFragmentMs + tailMs
    const fps = options.fps ?? 30
    // Ceiling division: the tail partial second still gets its frame.
    const frames = (totalMs * fps + 999) / 1000
    return {
        fragmentCount: fragmentCount,
        entryMs: entryMs,
        perFragmentMs: perFragmentMs,
        tailMs: tailMs,
        totalMs: totalMs,
        frames: frames,
    }
}

/** Fragment index that should be visible `ms` into the slide's capture. */
export function fragmentAt(plan: LiveCapturePlan, ms: float): int {
    if (ms <= plan.entryMs.toFloat()) return 0
    const advanced = ((ms - plan.entryMs.toFloat()) / plan.perFragmentMs.toFloat()).toInt() + 1
    return advanced > plan.fragmentCount ? plan.fragmentCount : advanced
}

/** Per-slide live-capture directory within the work directory. */
export function framesDirFor(workDir: string, index: int): string {
    return `${workDir}/frames-${slideIndexName(index)}`
}

/**
 * Frame filename matching ffmpeg's %04d sequence pattern. The planned frame
 * count is baked into the stem: a re-export with a different plan can never
 * have its sequence extended by stale frames from an interrupted run, because
 * ffmpeg reads the pattern only until the first missing number.
 */
export function frameFileName(frameCount: int, frameNumber: int): string {
    const stem = `f${frameCount}`
    if (frameNumber < 10) return `${stem}-000${frameNumber}.jpg`
    if (frameNumber < 100) return `${stem}-00${frameNumber}.jpg`
    if (frameNumber < 1000) return `${stem}-0${frameNumber}.jpg`
    return `${stem}-${frameNumber}.jpg`
}

/** The `%04d` input pattern [buildSequenceMuxCommand] feeds to ffmpeg. */
export function frameSequencePattern(frameCount: int): string {
    return `f${frameCount}-%04d.jpg`
}

export interface SlideFramePaths {
    jpeg: string
    text: string
    mp3: string
    segment: string
}

/** Per-slide intermediate file paths within the work directory. */
export function slideFramePaths(workDir: string, index: int): SlideFramePaths {
    const name = slideIndexName(index)
    return {
        jpeg: `${workDir}/slide-${name}.jpg`,
        text: `${workDir}/slide-${name}.txt`,
        mp3: `${workDir}/slide-${name}.mp3`,
        segment: `${workDir}/segment-${name}.mp4`,
    }
}

/** Bare segment filename for the concat list (resolved against the work directory). */
export function segmentFileName(index: int): string {
    return `segment-${slideIndexName(index)}.mp4`
}

export function buildSlideMuxCommand(
    executable: string,
    segment: string,
    jpeg: string,
    audio: string,
    fps: int,
    seconds: int,
    hasAudio: boolean,
): string {
    const head = `${shellQuote(executable)} -y -hide_banner -loglevel error -loop 1 -framerate ${fps} -i ${shellQuote(jpeg)}`
    // -ar/-ac normalize the audio across segments: edge-tts MP3s are 24 kHz
    // mono while the silent-track anullsrc is 44.1 kHz stereo, and the concat
    // copy at the end needs one stream shape.
    if (hasAudio) {
        return `${head} -i ${shellQuote(audio)} -c:v libx264 -tune stillimage -pix_fmt yuv420p -r ${fps} -c:a aac -b:a 128k -ar 44100 -ac 2 -shortest -movflags +faststart ${shellQuote(segment)}`
    }
    return `${head} -f lavfi -i anullsrc=channel_layout=stereo:sample_rate=44100 -t ${seconds} -c:v libx264 -tune stillimage -pix_fmt yuv420p -r ${fps} -c:a aac -b:a 128k -ar 44100 -ac 2 -movflags +faststart ${shellQuote(segment)}`
}

/** ffprobe invocation printing only the media duration in seconds. */
export function buildProbeDurationCommand(executable: string, media: string): string {
    return `${shellQuote(executable)} -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 ${shellQuote(media)}`
}

/**
 * Encodes one slide's live-capture JPEG sequence into a segment, cloning the
 * last frame for `holdSeconds` so the visuals cover the narration (or the
 * minimum silent-slide time) when the recording ended earlier.
 */
export function buildSequenceMuxCommand(
    executable: string,
    segment: string,
    framesPattern: string,
    audio: string,
    fps: int,
    holdSeconds: float,
    hasAudio: boolean,
): string {
    const head = `${shellQuote(executable)} -y -hide_banner -loglevel error -framerate ${fps} -i ${shellQuote(framesPattern)}`
    const pad = holdSeconds > 0.0f ? ` -vf tpad=stop_mode=clone:stop_duration=${holdSeconds.toString()}` : ""
    if (hasAudio) {
        return `${head} -i ${shellQuote(audio)}${pad} -c:v libx264 -tune stillimage -pix_fmt yuv420p -r ${fps} -c:a aac -b:a 128k -ar 44100 -ac 2 -shortest -movflags +faststart ${shellQuote(segment)}`
    }
    return `${head} -f lavfi -i anullsrc=channel_layout=stereo:sample_rate=44100${pad} -c:v libx264 -tune stillimage -pix_fmt yuv420p -r ${fps} -c:a aac -b:a 128k -ar 44100 -ac 2 -shortest -movflags +faststart ${shellQuote(segment)}`
}

export function buildConcatCommand(executable: string, listPath: string, outputPath: string): string {
    return `${shellQuote(executable)} -y -hide_banner -loglevel error -f concat -safe 0 -i ${shellQuote(listPath)} -c copy -movflags +faststart ${shellQuote(outputPath)}`
}

/** Headless deck with hard-cut transitions and no footer so each frame is pure slide content. */
@memo
function VideoExportApplication(appContext: ApplicationContext, deck: PresoDeck, state: PresoPlayerState, theme: Theme | undefined, strings: LocalizedStrings | undefined, subtitleLanguage: string): void {
    DeckPlayer({
        deck: deck,
        transition: SlideTransitionKind.None,
        transitionDurationMs: 0,
        state: state,
        tapToAdvance: false,
        showSlideNumber: false,
        showNavigator: false,
        theme: theme,
        strings: strings,
    })
    // The caption rides over the player rather than inside it, so the overlay
    // cannot perturb a slide's own layout — and so it lands in the captured
    // frame, which is the whole point of burning it in.
    SlideSubtitle(deck, state.cursor, subtitleLanguage)
}

/** Exports the deck to a narrated MP4 at `path` (edge-tts voice-over + ffmpeg mux). */
export function exportDeckToVideo(deck: PresoDeck, path: string, options?: ExportVideoOptions): void {
    const resolved: ExportVideoOptions = options ?? {}
    const workDir = resolved.workDir ?? workDirFor(path)
    ensureDirSync(workDir)
    // One reusable scratch buffer sized to a raw RGBA frame at the export
    // scale — the largest a JPEG of a slide can be, so toJPEGTo never reports
    // "buffer too small".
    const scale = stillScaleOf(resolved)
    const frameBuffer = new DirectBuffer(deck.design.width * scale * deck.design.height * scale * 4)
    let playerState: PresoPlayerState | undefined = undefined
    const live = (resolved.mode ?? ExportMode.Stills) == ExportMode.Live
    // Stills capture the settled final state, so transitions only blur frames;
    // live capture plays them and records every step.
    const transitionKind = live ? (resolved.transition ?? SlideTransitionKind.Fade) : SlideTransitionKind.None
    const transitionMs = live ? (resolved.transitionDurationMs ?? 300) : 0
    const applicationOptions: ApplicationOptions = {
        appTitle: deck.title,
        frameWidth: deck.design.width,
        frameHeight: deck.design.height,
        headless: true,
        onInitApp: (app: ApplicationContext, control: ApplicationControl): void => {
            playerState = new PresoPlayerState(
                false,
                deck.slideCount,
                presoSwipeOptions(transitionKind, transitionMs))
            app.getDispatcher().setTimeout(() => {
                if (live) {
                    captureLiveSlide(deck, path, workDir, resolved, frameBuffer, playerState!, app, control, 0)
                } else {
                    captureVideoLoop(deck, path, workDir, resolved, frameBuffer, playerState!, app, control, 0)
                }
            }, 100)
        },
        onDeinitApp: (): void => {
            new StdProcess.ProcessManager().exit(0)
        },
    }
    RunApplication((appContext: ApplicationContext): void => {
        VideoExportApplication(appContext, deck, playerState!, resolved.theme, resolved.strings,
            resolved.subtitleLanguage ?? "")
    }, applicationOptions)
}

/** Captures each slide's final state to a JPEG still, then hands off to the mux phase. */
function captureVideoLoop(
    deck: PresoDeck,
    path: string,
    workDir: string,
    options: ExportVideoOptions,
    frameBuffer: DirectBuffer,
    playerState: PresoPlayerState,
    app: ApplicationContext,
    control: ApplicationControl,
    index: int,
): void {
    if (index >= deck.slideCount) {
        app.getDispatcher().setTimeout(() => {
            finishVideoExport(deck, path, workDir, options, frameBuffer, control)
        }, 0)
        return
    }
    const slide = deck.slideAt(index)
    playerState.navigate(new SlideCursor(index, slide.fragmentCount))
    // Long enough for a slide's images to finish decoding off the app thread —
    // at the old 350ms the team portraits were missing from the movie's team
    // slide, exactly as they were from the PDF at 700 (see export.ets).
    const settleMs = options.settleMs ?? 900
    app.getDispatcher().setTimeout(() => {
        control.getFrameDataThen((frame: FrameData | undefined): void => {
            if (frame === undefined) {
                console.error(`[preso-export] no frame data for slide ${index + 1} ("${slide.title}")`)
                app.getDispatcher().setTimeout(() => {
                    finishVideoExport(deck, path, workDir, options, frameBuffer, control)
                }, 0)
                return
            }
            try {
                const size = frame.toJPEGTo(frameBuffer, options.quality ?? 92, stillScaleOf(options).toFloat())
                writeBinarySync(slideFramePaths(workDir, index).jpeg, frameBuffer, size)
            } catch (e) {
                const message = e.message
                console.error(`[preso-export] capture failed on slide ${index + 1}: ${message}`)
                frameBuffer.close()
                control.requestExit()
                return
            }
            console.log(`[preso-export] captured slide ${index + 1}/${deck.slideCount} ("${slide.title}")`)
            app.getDispatcher().setTimeout(() => {
                captureVideoLoop(deck, path, workDir, options, frameBuffer, playerState, app, control, index + 1)
            }, 0)
        })
    }, settleMs)
}

/**
 * Records one slide in live mode: navigates to its first fragment (playing the
 * slide-entry transition), then walks the fragment schedule while
 * [liveCaptureTick] samples frames at the export fps.
 */
function captureLiveSlide(
    deck: PresoDeck,
    path: string,
    workDir: string,
    options: ExportVideoOptions,
    frameBuffer: DirectBuffer,
    playerState: PresoPlayerState,
    app: ApplicationContext,
    control: ApplicationControl,
    index: int,
): void {
    if (index >= deck.slideCount) {
        app.getDispatcher().setTimeout(() => {
            finishVideoExport(deck, path, workDir, options, frameBuffer, control)
        }, 0)
        return
    }
    const slide = deck.slideAt(index)
    const plan = livePlanFor(slide.fragmentCount, options)
    ensureDirSync(framesDirFor(workDir, index))
    playerState.navigate(new SlideCursor(index, 0))
    console.log(`[preso-export] recording slide ${index + 1}/${deck.slideCount} ("${slide.title}") — ${plan.frames} frames, ${plan.totalMs}ms`)
    liveCaptureTick(deck, path, workDir, options, frameBuffer, playerState, app, control, index, plan, 0, Date.now())
}

/**
 * Captures frame `frameIndex` of a slide's live recording. Scheduling is
 * absolute against `startMillis` — JPEG encoding time does not accumulate
 * lag, so the nominal fps matches the wall-clock animation timeline.
 */
function liveCaptureTick(
    deck: PresoDeck,
    path: string,
    workDir: string,
    options: ExportVideoOptions,
    frameBuffer: DirectBuffer,
    playerState: PresoPlayerState,
    app: ApplicationContext,
    control: ApplicationControl,
    index: int,
    plan: LiveCapturePlan,
    frameIndex: int,
    startMillis: long,
): void {
    if (frameIndex >= plan.frames) {
        app.getDispatcher().setTimeout(() => {
            captureLiveSlide(deck, path, workDir, options, frameBuffer, playerState, app, control, index + 1)
        }, 0)
        return
    }
    const fps = options.fps ?? 30
    // msIntoSlide drives both the fragment schedule and the due time, so a
    // frame always records the state scheduled for its own timestamp.
    const msIntoSlide = ((frameIndex * 1000) / fps).toFloat()
    const dueMillis = startMillis + Int.toLong((frameIndex * 1000) / fps)
    const nowMillis = Date.now()
    const delay = dueMillis > nowMillis ? Long.toInt(dueMillis - nowMillis) : 0
    app.getDispatcher().setTimeout(() => {
        playerState.navigate(new SlideCursor(index, fragmentAt(plan, msIntoSlide)))
        app.getDispatcher().setTimeout(() => {
            control.getFrameDataThen((frame: FrameData | undefined): void => {
                if (frame === undefined) {
                    console.error(`[preso-export] no frame data while recording slide ${index + 1} frame ${frameIndex + 1}`)
                    frameBuffer.close()
                    control.requestExit()
                    return
                }
                try {
                    const size = frame.toJPEGTo(frameBuffer, options.quality ?? 92, stillScaleOf(options).toFloat())
                    writeBinarySync(`${framesDirFor(workDir, index)}/${frameFileName(plan.frames, frameIndex)}`, frameBuffer, size)
                } catch (e) {
                    const message = e.message
                    console.error(`[preso-export] capture failed on slide ${index + 1} frame ${frameIndex + 1}: ${message}`)
                    frameBuffer.close()
                    control.requestExit()
                    return
                }
                liveCaptureTick(deck, path, workDir, options, frameBuffer, playerState, app, control, index, plan, frameIndex + 1, startMillis)
            })
        }, 0)
    }, delay)
}
/** Voices each slide with edge-tts, encodes per-slide segments (still or recorded sequence), and concats them to `path`. */
function finishVideoExport(
    deck: PresoDeck,
    path: string,
    workDir: string,
    options: ExportVideoOptions,
    frameBuffer: DirectBuffer,
    control: ApplicationControl,
): void {
    frameBuffer.close()
    const language = options.language
    const voice = options.voice ?? voiceForLanguage(language, "en-US-AvaNeural")
    const narrate = options.narrate ?? NarrationSource.Notes
    const fps = options.fps ?? 30
    const requestedMs = options.minSlideMs ?? 3000
    const seconds = (requestedMs >= 1000 ? requestedMs : 1000) / 1000
    const ffmpeg = options.ffmpegCommand ?? "ffmpeg"
    const ffprobe = options.ffprobeCommand ?? "ffprobe"
    const edgeTts = options.edgeTtsCommand ?? "edge-tts"
    const live = (options.mode ?? ExportMode.Stills) == ExportMode.Live

    // All narration first (edge-tts per slide), then per-slide mux — the same
    // synthesis pass [Narrator] uses lazily, applied up front for the export.
    const clips = narrateDeckToMp3s(deck, workDir, voice, narrate, edgeTts, language)
    let concatLines = ""
    for (let i: int = 0; i < deck.slideCount; i++) {
        const slide = deck.slideAt(i)
        const paths = slideFramePaths(workDir, i)
        const hasAudio = clips[i] != ""
        const muxCommand = live
            ? liveMuxCommand(workDir, options, paths, slide, i, ffmpeg, ffprobe, fps, seconds, hasAudio)
            : buildSlideMuxCommand(ffmpeg, paths.segment, paths.jpeg, paths.mp3, fps, seconds, hasAudio)
        const muxResult = Process.exec(muxCommand)
        if (muxResult.exitCode !== 0) {
            console.error(`[preso-export] ffmpeg failed on slide ${i + 1}: ${muxCommand}`)
            control.requestExit()
            return
        }
        concatLines += `file '${segmentFileName(i)}'\n`
        console.log(`[preso-export] muxed slide ${i + 1}/${deck.slideCount} ("${slide.title}")`)
    }

    const listPath = `${workDir}/concat.txt`
    writeFileSync(listPath, concatLines)
    const concatResult = Process.exec(buildConcatCommand(ffmpeg, listPath, path))
    if (concatResult.exitCode !== 0) {
        console.error(`[preso-export] ffmpeg concat failed (intermediates kept in ${workDir})`)
        control.requestExit()
        return
    }
    console.log(`[preso-export] wrote video to ${path} (intermediates in ${workDir})`)
    control.requestExit()
}

/**
 * Segment command for one live-recorded slide. Narrated slides hold the last
 * captured frame until the narration ends (tpad); silent ones hold it to the
 * minimum slide time — both so `-shortest` never truncates below the target.
 */
function liveMuxCommand(
    workDir: string,
    options: ExportVideoOptions,
    paths: SlideFramePaths,
    slide: PresoSlide,
    index: int,
    ffmpeg: string,
    ffprobe: string,
    fps: int,
    minSlideSeconds: int,
    hasAudio: boolean,
): string {
    const plan = livePlanFor(slide.fragmentCount, options)
    const recordedSeconds = plan.frames.toFloat() / fps.toFloat()
    const framesPattern = `${framesDirFor(workDir, index)}/${frameSequencePattern(plan.frames)}`
    if (hasAudio) {
        const probe = Process.exec(buildProbeDurationCommand(ffprobe, paths.mp3))
        const parsed = parseFloat(probe.stdout.trim())
        // An unparseable probe falls back to zero hold — the segment keeps the
        // recorded length rather than failing the export.
        const hold = isNaN(parsed) ? 0.0f : (parsed - recordedSeconds.toDouble()).toFloat()
        return buildSequenceMuxCommand(ffmpeg, paths.segment, framesPattern, paths.mp3, fps, hold > 0.0f ? hold : 0.0f, true)
    }
    const targetSeconds = recordedSeconds > minSlideSeconds.toFloat() ? recordedSeconds : minSlideSeconds.toFloat()
    return buildSequenceMuxCommand(ffmpeg, paths.segment, framesPattern, paths.mp3, fps, targetSeconds - recordedSeconds, false)
}

