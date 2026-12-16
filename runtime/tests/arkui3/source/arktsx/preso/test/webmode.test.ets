/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

// Web mode: the shape preso-web (the browser playground) drives a deck with.
//
// A web host does not just "run" a deck — it runs it under a contract: headless,
// streamed over STF, with no navigator rail (so a frame is exactly the design
// space) and no console (a browser viewer cannot dismiss one). The host also
// calls the deck a second time with CLI_ARGS set to run an export from the very
// same build.
//
// Each of those is a way this can break silently: a dropped option shows up as a
// black preview in a browser rather than a failure anywhere near the change, and
// a renamed export flag breaks the download button with the server still
// reporting success. So the contract is pinned here, where CI runs it.

import { Assert, suite, test } from "@koalaui/harness"
import { initCurrentStateManager } from "arkui.incremental.runtime"
import { memo } from "arkui.incremental.runtime.annotations"
import { Key, KeyboardEvent, KeyboardEventType, KeyboardModifiers } from "arktsx.graphics"
import { LocalizedStrings, Locale, UrlProvider, WindowMonitor } from "arktsx.ui"
import { PresoDeck, PresoSlide, SLIDE_WIDE, SlideDesign, deckOf, slideOf } from "../lib/deck"
import { FullscreenMode } from "../lib/fullscreen"
import { NAVIGATOR_WIDTH } from "../lib/navigator"
import { handlePresoKey, PresoPlayerState } from "../lib/player"
import { liveOptions, presoCli } from "../lib/cli"
import { PresentationOptions } from "../lib/run"
import { deckWithFragments } from "./navigation.test"
import {
    PRESO_CONTRACT_VERSION,
    PRESO_ENTRY_METHOD,
    PRESO_FORMAT_VERSION,
    PRESO_OPTIONS_METHOD,
} from "../lib/preso"

function keyDown(key: Key): KeyboardEvent {
    return new KeyboardEvent(key, KeyboardModifiers.Empty, KeyboardEventType.Down, 0)
}

@memo
function WebSlideContent(): void {
}

function webDeck(): PresoDeck {
    return deckOf("web mode deck", [
        slideOf("cover", "Cover", WebSlideContent),
        slideOf("detail", "Detail", WebSlideContent, 2),
    ])
}

/** A stand-in for a deck's localized strings — identity is what the tests check. */
class WebTestStrings extends LocalizedStrings {
    getLocale(): Locale {
        return Locale.of("en")
    }

    lookup(key: string): string | undefined {
        return key
    }
}

/**
 * The options the preso-web sandbox template sets before handing the deck to
 * `runDeckCli` (see `preso-web/template/lib/main.ets`). If this stops matching
 * that file, one of the two has drifted.
 */
function webOptions(stfUrl: UrlProvider, strings: LocalizedStrings): PresentationOptions {
    return {
        headless: true,
        showNavigator: false,
        showConsole: false,
        exitProcess: false,
        stfUrl: stfUrl,
        strings: strings,
        transition: undefined,
    }
}

const STF_PROXY: string = "deck@127.0.0.1:3100"

export function testWebModeOptions(): void {
    suite("preso web mode: streaming options survive the CLI path", () => {
        test("liveOptions keeps every field a streaming host depends on", () => {
            const strings = new WebTestStrings()
            const base = webOptions(STF_PROXY, strings)
            const live = liveOptions(base, undefined, undefined, undefined, undefined)

            // The frame channel: without it the browser preview goes black.
            Assert.equal(live.stfUrl, STF_PROXY, "stfUrl must survive the CLI option copy")
            // The frame geometry: showNavigator false is what makes a streamed
            // frame the deck's design space exactly, rather than 300px wider.
            Assert.equal(live.showNavigator, false, "showNavigator must survive the CLI option copy")
            // A browser viewer cannot dismiss the `~` console.
            Assert.equal(live.showConsole, false, "showConsole must survive the CLI option copy")
            Assert.equal(live.headless, true, "headless must survive the CLI option copy")
            // The deck must not outlive its window: the host relaunches it on
            // every rebuild.
            Assert.equal(live.exitProcess, false, "exitProcess must survive the CLI option copy")
            Assert.equal(live.strings, strings, "strings must survive the CLI option copy")
        })

        test("liveOptions is a copy — it never writes through to the caller", () => {
            const base = webOptions(STF_PROXY, new WebTestStrings())
            const live = liveOptions(base, undefined, undefined, undefined, undefined)
            live.headless = false
            live.showNavigator = true
            live.stfUrl = "changed@elsewhere:1"

            // A deck may reuse its PresentationOptions across runs, so a CLI
            // pass must not leave the caller's object mutated.
            Assert.equal(base.headless, true, "the caller's headless was written through")
            Assert.equal(base.showNavigator, false, "the caller's showNavigator was written through")
            Assert.equal(base.stfUrl, STF_PROXY, "the caller's stfUrl was written through")
        })

        test("a live CLI flag keeps the streaming options intact", () => {
            // `--screen primary` is a live run, not an export: it goes through
            // liveOptions, and that is precisely the path that used to drop the
            // web fields.
            const base = webOptions(STF_PROXY, new WebTestStrings())
            const live = liveOptions(base, undefined, undefined, undefined, 0)
            Assert.equal(live.screen, 0, "the CLI screen should win")
            Assert.equal(live.stfUrl, STF_PROXY, "stfUrl dropped by a live CLI flag")
            Assert.equal(live.showNavigator, false, "showNavigator dropped by a live CLI flag")
            Assert.equal(live.showConsole, false, "showConsole dropped by a live CLI flag")
            Assert.equal(live.exitProcess, false, "exitProcess dropped by a live CLI flag")
        })

        test("CLI narration flags override, and unset flags do not clobber", () => {
            const base = webOptions(STF_PROXY, new WebTestStrings())
            base.language = "zh"
            base.narrationCommand = "edge-tts-custom"

            const overridden = liveOptions(base, "notes", "en-US-AvaNeural", "ru", undefined)
            Assert.equal(overridden.voice, "en-US-AvaNeural", "the CLI voice should win")
            Assert.equal(overridden.language, "ru", "the CLI language should win")
            Assert.equal(overridden.narrationCommand, "edge-tts-custom", "the deck's command should be kept")

            // With no CLI narration the deck's own settings are untouched.
            const untouched = liveOptions(base, undefined, undefined, undefined, undefined)
            Assert.equal(untouched.language, "zh", "the deck's language should be kept")
            Assert.equal(untouched.narrate, undefined, "no narration should be invented")
        })
    })
}

export function testWebModeFullscreen(): void {
    suite("preso web mode: the deck does not fight the host for the window", () => {
        test("a windowed deck ignores F and F5", () => {
            // A host streaming a fixed-size frame owns the window: if the deck
            // went fullscreen the capture would resize under the viewer, and the
            // frame would stop being `deck.design` — which is exactly the size
            // the host sized its surface to.
            const deck = deckWithFragments([0, 0])
            // PresoPlayerState allocates mutable states (the pattern the
            // key-binding suite uses).
            initCurrentStateManager(true)
            const state = new PresoPlayerState(
                false, 2, undefined, undefined, WindowMonitor.Auto.valueOf(), FullscreenMode.Windowed)

            const fEvent = keyDown(Key.F)
            handlePresoKey(fEvent, deck, state)
            Assert.isFalse(state.fullscreen.requested.value, "F must not enter fullscreen")
            Assert.isFalse(fEvent.consumed, "an ignored key is left for the host to use")

            const f5Event = keyDown(Key.F5)
            handlePresoKey(f5Event, deck, state)
            Assert.isFalse(state.fullscreen.requested.value, "F5 must not enter fullscreen")
            Assert.isFalse(f5Event.consumed, "an ignored key is left for the host to use")
        })

        test("a toggleable deck still honours F", () => {
            // The default must not regress: everywhere the deck owns its own
            // window (a desktop presentation), F still toggles.
            const deck = deckWithFragments([0])
            initCurrentStateManager(true)
            const state = new PresoPlayerState(
                false, 1, undefined, undefined, WindowMonitor.Auto.valueOf(), FullscreenMode.Toggleable)

            const event = keyDown(Key.F)
            handlePresoKey(event, deck, state)
            Assert.isTrue(state.fullscreen.requested.value, "F should still toggle")
            Assert.isTrue(event.consumed)
        })
    })
}

export function testWebModeExportCli(): void {
    suite("preso web mode: the export CLI contract", () => {
        // The host runs an export as a second invocation of the same deck with
        // CLI_ARGS="--export-pdf <path>" (see preso-web/server-rs/src/export.rs).
        // getArgv() tokenizes that with no program name, so these argv shapes
        // are the real ones.

        test("--export-pdf takes the output path as its value", () => {
            const result = presoCli().parse(["--export-pdf", "/tmp/deck.pdf"])
            Assert.isTrue(result.error === undefined, `unexpected error: ${result.error ?? ""}`)
            Assert.equal(result.args.getString("export-pdf"), "/tmp/deck.pdf")
        })

        test("--export-pptx takes the output path as its value", () => {
            const result = presoCli().parse(["--export-pptx", "/tmp/deck.pptx"])
            Assert.isTrue(result.error === undefined, `unexpected error: ${result.error ?? ""}`)
            Assert.equal(result.args.getString("export-pptx"), "/tmp/deck.pptx")
        })

        test("the equals form carries the path too", () => {
            const result = presoCli().parse(["--export-pdf=/tmp/eq.pdf"])
            Assert.isTrue(result.error === undefined, `unexpected error: ${result.error ?? ""}`)
            Assert.equal(result.args.getString("export-pdf"), "/tmp/eq.pdf")
        })

        test("either export flag is absent unless asked for", () => {
            // dispatchDeck branches on these being empty, so a default that
            // turns into a real path would start exporting on a live run.
            const result = presoCli().parse(["--screen", "primary"])
            Assert.isTrue(result.error === undefined, `unexpected error: ${result.error ?? ""}`)
            const pdf = result.args.getString("export-pdf")
            // @SuppressWarnings("redundant-non-null-assertion")
            Assert.isTrue(pdf === undefined || pdf!.length === 0, "export-pdf should be unset")
            const pptx = result.args.getString("export-pptx")
            // @SuppressWarnings("redundant-non-null-assertion")
            Assert.isTrue(pptx === undefined || pptx!.length === 0, "export-pptx should be unset")
        })

        test("a path with spaces survives tokenization and parsing", () => {
            // The host builds CLI_ARGS by naive interpolation, quoting only
            // prevents the split — the deck must still receive one path.
            const cliArgs = "--export-pdf '/tmp/my deck.pdf'"
            const result = presoCli().parse(tokenizeForTest(cliArgs))
            Assert.isTrue(result.error === undefined, `unexpected error: ${result.error ?? ""}`)
            Assert.equal(result.args.getString("export-pdf"), "/tmp/my deck.pdf")
        })

        test("an unknown flag is rejected rather than silently ignored", () => {
            // Silently ignoring it would export nothing while the host reports
            // a successful build — the worst possible failure mode.
            const result = presoCli().parse(["--export-pdff", "/tmp/deck.pdf"])
            Assert.isTrue(result.error !== undefined, "a typo'd export flag must be an error")
        })
    })
}

/** The same tokenization `getArgv()` applies to CLI_ARGS (quotes group, no program name). */
function tokenizeForTest(input: string): string[] {
    const result: string[] = []
    let current: string = ""
    let quote: string = ""
    for (let i: int = 0; i < input.length; i++) {
        const ch: string = input[i]
        if (quote.length > 0) {
            if (ch === quote) {
                quote = ""
            } else {
                current += ch
            }
            continue
        }
        if (ch === "'" || ch === "\"") {
            quote = ch
            continue
        }
        if (ch === " " || ch === "\t") {
            if (current.length > 0) {
                result.push(current)
                current = ""
            }
            continue
        }
        current += ch
    }
    if (current.length > 0) {
        result.push(current)
    }
    return result
}

export function testWebModeFrameGeometry(): void {
    suite("preso web mode: a streamed frame is the design space", () => {
        test("the design space is the 16:9 1280x720 the host captures", () => {
            Assert.equal(SLIDE_WIDE.width, 1280)
            Assert.equal(SLIDE_WIDE.height, 720)
        })

        test("the navigator rail is the 300px a chrome-free deck must not add", () => {
            // run.ets widens the window by NAVIGATOR_WIDTH only when the rail is
            // shown. A web run passes showNavigator: false, so the frame stays
            // exactly deck.design — this constant is the width that would be
            // added if that option were dropped.
            Assert.equal(NAVIGATOR_WIDTH, 300)
        })

        test("a deck keeps the design space it was declared with", () => {
            const deck = webDeck()
            Assert.equal(deck.design.width, SLIDE_WIDE.width)
            Assert.equal(deck.design.height, SLIDE_WIDE.height)
            Assert.equal(deck.slideCount, 2)
        })

        test("a custom design space is preserved, not coerced to the default", () => {
            const square: SlideDesign = { width: 1080, height: 1080 }
            const slides: Array<PresoSlide> = [slideOf("only", "Only", WebSlideContent)]
            const deck = deckOf("square deck", slides, square)
            Assert.equal(deck.design.width, 1080)
            Assert.equal(deck.design.height, 1080)
        })
    })
}

export function testWebModeContainerContract(): void {
    suite("preso web mode: the container contract the server mirrors", () => {
        // preso-web packs `.preso` bundles itself (export.rs, write_preso_bundle)
        // and mirrors these numbers and names. A bump on the preso side without
        // one on the server side makes every packed bundle unloadable in the
        // player, so the values are pinned here to make that a deliberate act.

        test("format and contract versions match what the server writes", () => {
            Assert.equal(PRESO_FORMAT_VERSION, 1, "the web server writes format 1")
            Assert.equal(PRESO_CONTRACT_VERSION, 1, "the web server writes contract 1")
        })

        test("the entry method names are the ones the server invokes", () => {
            Assert.equal(PRESO_ENTRY_METHOD, "getPresentation")
            Assert.equal(PRESO_OPTIONS_METHOD, "getPresentationOptions")
        })
    })
}

export function main(): void {
    testWebModeOptions()
    testWebModeExportCli()
    testWebModeFrameGeometry()
    testWebModeFullscreen()
    testWebModeContainerContract()
}
