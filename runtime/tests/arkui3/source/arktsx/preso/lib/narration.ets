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
import { MutableState, rememberDisposable, RunEffect, scheduleCallback } from "arkui.incremental.runtime"
import { AudioClient } from "arktsx.audio-client"
import { Process, Dispatcher, ensureDirSync, existsSync, writeFileSync } from "arktsx.io"
import { PresoDeck, PresoSlide, slideIndexName } from "./deck"
import { SlideCursor } from "./presentation"

/**
 * Voice-over narration: edge-tts (an external cloud TTS process) turns a
 * slide's speaker notes into an MP3. [exportDeckToVideo] uses it as the video
 * audio track; [Narrator] plays it live while the deck runs. Both share the
 * source/command helpers below, so "narrate the notes" means the same thing in
 * an exported MP4 and an interactive presentation.
 */

/** Where a slide's voice-over text comes from. */
export enum NarrationSource {
    Notes = 0,
    Title = 1,
    None = 2,
}

/** Maps a `--narrate` value to a [NarrationSource]; throws on an unknown value. */
export function parseNarrationSource(value: string): NarrationSource {
    if (value === "title") return NarrationSource.Title
    if (value === "none") return NarrationSource.None
    if (value === "notes") return NarrationSource.Notes
    throw new Error(`unknown narration source "${value}" (expected notes, title, or none)`)
}

/** Narration text for a slide under the given source; Notes falls back to the title. */
export function narrationTextFor(slide: PresoSlide, source: NarrationSource, language?: string): string {
    if (source === NarrationSource.None) return ""
    if (source === NarrationSource.Title) return slide.title
    if (language !== undefined && language !== "") {
        const localized = slide.notesByLanguage?.get(language)
        if (localized !== undefined && localized !== "") return localized
    }
    return slide.notes != "" ? slide.notes : slide.title
}

/**
 * Wraps a value in single quotes so `/bin/sh -c` passes it verbatim. POSIX sh
 * cannot nest single quotes, so any embedded `'` is closed-escaped-reopened
 * (`'\''`) — without that, a value containing a quote breaks out of the
 * quoting and everything after it is executed as shell syntax.
 */
export function shellQuote(value: string): string {
    return `'${value.split("'").join("'\\''")}'`
}

export function buildEdgeTtsCommand(executable: string, voice: string, textFile: string, mp3Path: string): string {
    return `${shellQuote(executable)} --voice ${shellQuote(voice)} --file ${shellQuote(textFile)} --write-media ${shellQuote(mp3Path)}`
}

/**
 * Maps a slide's [language] code to a default edge-tts voice for that language;
 * unknown or absent languages fall back to [fallback]. Lets one deck narrate
 * slides in several languages (per-slide voice selection).
 */
export function voiceForLanguage(language: string | undefined, fallback: string): string {
    if (language === undefined || language === "") return fallback
    const l = language.toLowerCase()
    if (l.startsWith("zh")) return "zh-CN-XiaoxiaoNeural"
    if (l.startsWith("en")) return "en-US-AvaNeural"
    if (l.startsWith("ru")) return "ru-RU-SvetlanaNeural"
    if (l.startsWith("fr")) return "fr-FR-DeniseNeural"
    if (l.startsWith("ja")) return "ja-JP-NanamiNeural"
    if (l.startsWith("de")) return "de-DE-KatjaNeural"
    if (l.startsWith("es")) return "es-ES-ElviraNeural"
    if (l.startsWith("it")) return "it-IT-ElsaNeural"
    if (l.startsWith("pt")) return "pt-BR-FranciscaNeural"
    if (l.startsWith("ko")) return "ko-KR-SunHiNeural"
    return fallback
}

/** Synthesizes every slide's narration to an MP3 under `workDir`; empty strings mark silent slides. */
export function narrateDeckToMp3s(
    deck: PresoDeck,
    workDir: string,
    voice: string,
    source: NarrationSource,
    edgeTtsCommand: string,
    language?: string,
): Array<string> {
    ensureDirSync(workDir)
    const clips = new Array<string>()
    for (let i: int = 0; i < deck.slideCount; i++) {
        const slide = deck.slideAt(i)
        const text = narrationTextFor(slide, source, language)
        if (text === "") {
            clips.push("")
            continue
        }
        const name = slideIndexName(i)
        const textFile = `${workDir}/slide-${name}.txt`
        const mp3 = `${workDir}/slide-${name}.mp3`
        writeFileSync(textFile, text)
        const slideVoice = voiceForLanguage(language, voice)
        const result = Process.exec(buildEdgeTtsCommand(edgeTtsCommand, slideVoice, textFile, mp3))
        if (result.exitCode !== 0) {
            console.error(`[preso-narration] edge-tts failed on slide ${i + 1} ("${slide.title}") — slide left silent`)
            clips.push("")
        } else {
            clips.push(mp3)
        }
    }
    return clips
}

/**
 * Live narration with synthesis off the UI thread. edge-tts is a blocking cloud
 * round-trip (~1–2 s per clip, `Process.exec` has no async form), so running it
 * in the constructor or on slide change would freeze the frame. Instead the
 * constructor kicks off eager synthesis of the whole deck on a dispatcher
 * thread; results are posted back through `scheduleCallback`. `playSlide` only
 * plays clips that are already ready, so it never blocks — a slide whose clip
 * has not landed yet plays silently and is audible on the next visit.
 */
export class Narrator {
    private readonly deck: PresoDeck
    private readonly workDir: string
    private readonly voice: string
    private readonly source: NarrationSource
    private readonly edgeTtsCommand: string
    private readonly language?: string
    private readonly dispatcher: Dispatcher
    /** undefined = not synthesized yet, "" = silent (or failed), else the MP3 path. */
    private readonly clips: Array<string | undefined>
    private readonly client: AudioClient

    constructor(deck: PresoDeck, workDir: string, voice: string, source: NarrationSource, edgeTtsCommand: string, dispatcher: Dispatcher, language?: string) {
        this.deck = deck
        this.workDir = workDir
        this.voice = voice
        this.source = source
        this.edgeTtsCommand = edgeTtsCommand
        this.dispatcher = dispatcher
        this.language = language
        this.clips = []
        for (let i: int = 0; i < deck.slideCount; i++) {
            this.clips.push(undefined)
        }
        this.client = new AudioClient()
        this.startSynthesis()
    }

    playSlide(index: int): void {
        if (index < 0 || index >= this.clips.length) return
        const clip = this.clips[index]
        if (clip !== undefined && clip !== "") {
            this.client.stop()
            this.client.play(clip).catch((e: Error): void => {
                console.error(`[preso-narration] failed to play "${clip}": ${e.message}`)
            })
        }
    }

    close(): void {
        this.client.close()
    }

    /** Synthesizes slides on the dispatcher thread, one clip per callback so
     * the shared dispatcher keeps servicing timers between round-trips. */
    private startSynthesis(): void {
        this.dispatcher.setTimeout((): void => {
            this.synthesizeNext(0)
        }, 0)
    }

    private synthesizeNext(index: int): void {
        if (index >= this.clips.length) return
        const mp3 = this.synthesize(index)
        const done = index
        scheduleCallback((): void => { this.clips[done] = mp3 })
        // Re-arm instead of looping: one blocking edge-tts round-trip per
        // dispatcher turn, so autoplay legs, export capture and media pumps
        // queued on the same dispatcher are not starved for N × seconds.
        this.dispatcher.setTimeout((): void => {
            this.synthesizeNext(done + 1)
        }, 0)
    }

    /** Blocking edge-tts round-trip for one slide; runs on the dispatcher thread. */
    private synthesize(index: int): string {
        const slide = this.deck.slideAt(index)
        const text = narrationTextFor(slide, this.source, this.language)
        if (text === "") {
            return ""
        }
        ensureDirSync(this.workDir)
        const name = slideIndexName(index)
        const textFile = `${this.workDir}/slide-${name}.txt`
        const mp3 = `${this.workDir}/slide-${name}.mp3`
        // A previous run in the same work dir may already hold the clip —
        // skip the round-trip instead of re-synthesizing the whole deck on
        // every process start.
        if (existsSync(mp3)) {
            return mp3
        }
        writeFileSync(textFile, text)
        const result = Process.exec(buildEdgeTtsCommand(this.edgeTtsCommand, voiceForLanguage(this.language, this.voice), textFile, mp3))
        if (result.exitCode !== 0) {
            console.error(`[preso-narration] edge-tts failed on slide ${index + 1} ("${slide.title}") — slide left silent`)
            return ""
        }
        return mp3
    }
}

/**
 * Reactive hook: (re)plays the current slide's narration when the cursor's
 * slide changes — including the first slide on startup — and releases the
 * audio client when the deck unmounts.
 */
@memo
export function SlideNarration(cursor: MutableState<SlideCursor>, narrator: Narrator): void {
    rememberDisposable(
        (): Narrator => narrator,
        (n?: Narrator): void => {
            if (n !== undefined) n.close()
        })
    RunEffect(cursor.value.slideIndex, (index: int): void => {
        narrator.playSlide(index)
    })
}
