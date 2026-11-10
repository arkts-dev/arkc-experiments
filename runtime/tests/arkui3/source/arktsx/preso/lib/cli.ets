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

import { Args, Cli, getArgv } from "arktsx.cli"
import { FontFamily, LocalizedStrings, Theme } from "arktsx.ui"
import { HttpClient } from "arktsx.http-client"
import { PresoDeck } from "./deck"
import { exportDeckToPdf } from "./export"
import { exportDeckToPptx } from "./exportPptx"
import { exportDeckToAesthetics } from "./exportAesthetics"
import { scoreDeckAesthetics } from "./scoreAesthetics"
import { ExportMode, ExportVideoOptions, exportDeckToVideo, parseExportMode } from "./exportVideo"
import { parseWindowMonitor } from "./fullscreen"
import { NarrationSource, parseNarrationSource } from "./narration"
import { parseSlideNumber } from "./console"
import { registerPresoFonts } from "./slides"
import { PresentationOptions, RunPresentation } from "./run"
import { DEFAULT_SLIDE_THEME, registerHuaweiFonts, themeWithFont, usesHuaweiFont } from "./theme"

/** Turnkey CLI entry: run the deck interactively, or export to PDF / narrated MP4 and exit. */
export function runPresentationCli(deck: PresoDeck, options?: PresentationOptions): void {
    runDeckCli(deck, options, getArgv())
}

/**
 * CLI dispatch over a deck, given explicit argv. The `.preso` player passes a
 * copy of the process argv with its `--preso`/`.preso` token already stripped,
 * so the export/live flags parse exactly as a baked deck's would.
 */
export function runDeckCli(deck: PresoDeck, options: PresentationOptions | undefined, argv: string[]): void {
    // Bundled faces must be registered before the app loop starts — a face
    // registered mid-render attaches to the node but never reaches the
    // already-built paragraph (code blocks would render proportional).
    registerPresoFonts()
    if (argv.length === 0) {
        RunPresentation(deck, options)
        return
    }
    const result = presoCli().parse(argv)
    if (result.error !== undefined) {
        return
    }
    dispatchDeck(deck, options, result.args)
}

export function presoCli(): Cli {
    return new Cli("arktsx.preso")
        .description("Run a presentation, or export it to PDF (--export-pdf) / PowerPoint (--export-pptx) / video (--export-video) / aesthetics cases (--export-aesthetics)")
        // Default "" keeps the options optional — a string option without a
        // default is marked required and would reject a plain interactive run.
        .stringOption("export-pdf", "", "Export the deck to a multi-page PDF and exit", "")
        .stringOption("export-pptx", "", "Export the deck to a .pptx file and exit", "")
        .stringOption("export-video", "", "Export the deck to a narrated MP4 and exit", "")
        .stringOption("export-aesthetics", "", "Export each slide to slide-NN.png + slide-NN.json under this dir and exit", "")
        .flag("score-aesthetics", "", "Score each slide and show the aesthetic report in a window")
        .stringOption("narrate", "", "Narration source (notes, title, or none)", "")
        .stringOption("voice", "", "edge-tts voice name (default en-US-AvaNeural)", "")
        .stringOption("language", "", "Narration language (e.g. zh, en, ru) — picks localized notes and a default voice", "")
        .stringOption("subtitles", "", "Burn the slides' notes in this language in as a caption during video export (independent of --language)", "")
        .stringOption("mode", "", "Video export mode: stills (final states) or live (transitions + reveals recorded)", "")
        .stringOption("billboard", "", "Kiosk mode: auto-advance each slide and loop forever (optional dwell seconds, default 8)", "")
        .stringOption("screen", "", "Screen fullscreen targets: secondary (default when a second display is attached), primary, auto, or a monitor index", "")
        .intOption("scale", "", "Video/PPTX pixel multiplier (0 = per-export default: video 1, pptx 2 — a 1280x720 deck at 2 exports sharp 2560x1440)", 0)
        .intOption("settle", "", "Milliseconds each slide is given to settle before an export captures it (0 = per-export default; raise it when a slide's images load asynchronously)", 0)
        .stringOption("font", "", "Font URL/path for all slide text (local or deck-embedded, e.g. a CJK face; remote URLs are fetched at run time)", "")
}

function dispatchDeck(deck: PresoDeck, options: PresentationOptions | undefined, args: Args): void {
    const pdfPath = args.getString("export-pdf")
    const pptxPath = args.getString("export-pptx")
    const videoPath = args.getString("export-video")
    const aestheticsDir = args.getString("export-aesthetics")
    const narrateValue = args.getString("narrate")
    const voice = args.getString("voice")
    const language = args.getString("language")
    const subtitles = args.getString("subtitles")
    const modeValue = args.getString("mode")
    // 0 (the option default) means "not given": each export resolves its own
    // (video 1x, pptx 2x); an explicit --scale always wins.
    const scaleValue = args.getInt("scale")
    const scale = scaleValue !== undefined && scaleValue! > 0 ? scaleValue : undefined
    // Same convention as --scale: 0 means "not given", so each export keeps its
    // own default.
    const settleValue = args.getInt("settle")
    const settleMs = settleValue !== undefined && settleValue! > 0 ? settleValue : undefined
    const fontValue = args.getString("font")
    const fontFamily = fontValue !== undefined && fontValue.length > 0 ? FontFamily.fromUrl(fontValue) : undefined
    if (videoPath !== undefined && videoPath.length > 0) {
        // Exports render text without going through [RunPresentation], so the
        // HarmonyOS Sans gate (17 MB of eager font I/O) has to fire here too.
        const deckTheme = exportTheme(options, fontFamily)
        if (deckTheme !== undefined && usesHuaweiFont(deckTheme)) {
            registerHuaweiFonts()
        }
        const videoOptions = videoExportOptions(deckTheme, options?.strings, narrateValue, voice, language, modeValue, scale)
        if (subtitles !== undefined && subtitles.length > 0) {
            videoOptions.subtitleLanguage = subtitles
        }
        exportDeckToVideo(deck, videoPath, videoOptions)
        return
    }
    if (pdfPath !== undefined && pdfPath.length > 0) {
        exportDeckToPdf(deck, pdfPath, { theme: exportTheme(options, fontFamily), strings: options?.strings, settleMs: settleMs })
        return
    }
    if (pptxPath !== undefined && pptxPath.length > 0) {
        exportDeckToPptx(deck, pptxPath, { transition: options?.transition, theme: options?.theme, strings: options?.strings, scale: scale, settleMs: settleMs })
        return
    }
    if (aestheticsDir !== undefined && aestheticsDir.length > 0) {
        exportDeckToAesthetics(deck, aestheticsDir, { theme: exportTheme(options, fontFamily), settleMs: settleMs })
        return
    }
    if (args.flag("score-aesthetics")) {
        // Inject the HTTP client (dependency injection — the score overlay never
        // self-instantiates it). L3 activates only when a funded vision key is
        // in the environment; with no key it stays "skipped: no judge config".
        scoreDeckAesthetics(deck, { theme: exportTheme(options, fontFamily), httpClient: new HttpClient() })
        return
    }
    const screenValue = args.getString("screen")
    const screen = screenValue !== undefined && screenValue.length > 0 ? parseWindowMonitor(screenValue) : undefined
    const live = liveOptions(options, narrateValue, voice, language, screen)
    const billboardValue = args.getString("billboard")
    if (billboardValue !== undefined && billboardValue.length > 0) {
        const seconds = parseSlideNumber(billboardValue)
        if (seconds < 0) return
        live.billboard = seconds > 0 ? { dwellMs: seconds * 1000 } : {}
    }
    if (fontFamily !== undefined) {
        live.fontFamily = fontFamily
    }
    RunPresentation(deck, live)
}

/** The theme exports render with: the deck's theme (or the default), re-faced when `--font` was given. */
function exportTheme(options: PresentationOptions | undefined, fontFamily: FontFamily | undefined): Theme | undefined {
    if (fontFamily === undefined) {
        return options?.theme
    }
    return themeWithFont(options?.theme ?? DEFAULT_SLIDE_THEME, fontFamily)
}

function narrationFrom(value: string | undefined): NarrationSource | undefined {
    if (value === undefined || value === "") return undefined
    return parseNarrationSource(value)
}

function videoExportOptions(theme: Theme | undefined, strings: LocalizedStrings | undefined, narrateValue: string | undefined, voice: string | undefined, language: string | undefined, modeValue: string | undefined, scale: int | undefined): ExportVideoOptions {
    const result: ExportVideoOptions = {}
    if (theme !== undefined) result.theme = theme
    if (strings !== undefined) result.strings = strings
    const narrate = narrationFrom(narrateValue)
    if (narrate !== undefined) result.narrate = narrate
    if (voice !== undefined && voice.length > 0) result.voice = voice
    if (language !== undefined && language.length > 0) result.language = language
    if (modeValue !== undefined && modeValue.length > 0) result.mode = parseExportMode(modeValue)
    if (scale !== undefined) result.scale = scale
    return result
}

// Copy the deck's options so CLI flags never write through into the caller's
// object — a deck may reuse its PresentationOptions across runs. Every field
// must be listed: a deck that streams to a browser (preso-web) declares
// showNavigator/showConsole/stfUrl, and dropping them here would silently turn
// a live preview into a railed, console-bearing, grasping-only window.
export function liveOptions(
    base: PresentationOptions | undefined,
    narrateValue: string | undefined,
    voice: string | undefined,
    language: string | undefined,
    screen: int | undefined,
): PresentationOptions {
    const result: PresentationOptions = {
        billboard: base?.billboard,
        fullscreen: base?.fullscreen,
        screen: screen ?? base?.screen,
        transition: base?.transition,
        transitionDurationMs: base?.transitionDurationMs,
        graspUrl: base?.graspUrl,
        stfUrl: base?.stfUrl,
        tapToAdvance: base?.tapToAdvance,
        showSlideNumber: base?.showSlideNumber,
        showNavigator: base?.showNavigator,
        showConsole: base?.showConsole,
        backgroundColor: base?.backgroundColor,
        theme: base?.theme,
        strings: base?.strings,
        fontFamily: base?.fontFamily,
        language: base?.language,
        narrate: base?.narrate,
        voice: base?.voice,
        narrationCommand: base?.narrationCommand,
        narrationWorkDir: base?.narrationWorkDir,
        headless: base?.headless,
        undecorated: base?.undecorated,
        onInitApp: base?.onInitApp,
        onDeinitApp: base?.onDeinitApp,
        exitProcess: base?.exitProcess,
    }
    const narrate = narrationFrom(narrateValue)
    if (narrate !== undefined) result.narrate = narrate
    if (voice !== undefined && voice.length > 0) result.voice = voice
    if (language !== undefined && language.length > 0) result.language = language
    return result
}
