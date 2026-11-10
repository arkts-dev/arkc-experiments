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

import { Assert, suite, test } from "@koalaui/harness"
import { memo } from "arkui.incremental.runtime.annotations"
import {
    buildConcatCommand,
    buildEdgeTtsCommand,
    buildProbeDurationCommand,
    buildSequenceMuxCommand,
    buildSlideMuxCommand,
    ExportMode,
    fragmentAt,
    frameFileName,
    frameSequencePattern,
    framesDirFor,
    livePlanFor,
    NarrationSource,
    narrationTextFor,
    parseExportMode,
    parseNarrationSource,
    segmentFileName,
    shellQuote,
    slideFramePaths,
    slideIndexName,
    slideOf,
    workDirFor,
} from "../lib/index"

// edge-tts and ffmpeg are external binaries — the unit tests cover only the
// pure command/path builders so they run without network or a codec install.
// The mux/orchestration paths are exercised end-to-end via `demo:video`.

@memo
function EmptySlideContent(): void {
}

export function main(): void {
    suite("preso narration + video export helpers", () => {
        test("parseNarrationSource maps the --narrate values and rejects unknown ones", () => {
            Assert.equal(parseNarrationSource("notes"), NarrationSource.Notes)
            Assert.equal(parseNarrationSource("title"), NarrationSource.Title)
            Assert.equal(parseNarrationSource("none"), NarrationSource.None)
            let threw = false
            try {
                parseNarrationSource("bogus")
            } catch (e) {
                threw = true
            }
            Assert.isTrue(threw)
        })

        test("narrationTextFor picks notes with a title fallback", () => {
            const withNotes = slideOf("a", "Title A", EmptySlideContent, 0, "Speaker notes here")
            const withoutNotes = slideOf("b", "Title B", EmptySlideContent, 0, "")
            Assert.equal(narrationTextFor(withNotes, NarrationSource.Notes), "Speaker notes here")
            Assert.equal(narrationTextFor(withoutNotes, NarrationSource.Notes), "Title B")
            Assert.equal(narrationTextFor(withNotes, NarrationSource.Title), "Title A")
            Assert.equal(narrationTextFor(withNotes, NarrationSource.None), "")
        })

        test("slideIndexName zero-pads to two digits", () => {
            Assert.equal(slideIndexName(0), "01")
            Assert.equal(slideIndexName(8), "09")
            Assert.equal(slideIndexName(9), "10")
        })

        test("shellQuote single-quotes paths and escapes embedded quotes", () => {
            Assert.equal(shellQuote("a/b c.jpg"), "'a/b c.jpg'")
            // A value carrying a single quote must not break out of the quoting.
            Assert.equal(shellQuote("it's"), "'it'\\''s'")
            Assert.equal(shellQuote("a'; rm -rf /; '"), "'a'\\''; rm -rf /; '\\'''")
        })

        test("buildEdgeTtsCommand renders the file-based invocation", () => {
            const cmd = buildEdgeTtsCommand("edge-tts", "en-US-AvaNeural", "/tmp/slide-01.txt", "/tmp/slide-01.mp3")
            Assert.equal(cmd, "'edge-tts' --voice 'en-US-AvaNeural' --file '/tmp/slide-01.txt' --write-media '/tmp/slide-01.mp3'")
        })

        test("workDirFor stages intermediates beside the output", () => {
            Assert.equal(workDirFor("build/deck.mp4"), "build/deck.mp4.frames")
            Assert.equal(workDirFor("deck.mp4"), "deck.mp4.frames")
        })

        test("slideFramePaths and segmentFileName name the intermediates", () => {
            const p = slideFramePaths("/tmp/f", 0)
            Assert.equal(p.jpeg, "/tmp/f/slide-01.jpg")
            Assert.equal(p.text, "/tmp/f/slide-01.txt")
            Assert.equal(p.mp3, "/tmp/f/slide-01.mp3")
            Assert.equal(p.segment, "/tmp/f/segment-01.mp4")
            Assert.equal(segmentFileName(0), "segment-01.mp4")
        })

        test("buildSlideMuxCommand encodes narrated vs silent slides", () => {
            const withAudio = buildSlideMuxCommand("ffmpeg", "/tmp/f/segment-01.mp4", "/tmp/f/slide-01.jpg", "/tmp/f/slide-01.mp3", 30, 3, true)
            Assert.isTrue(withAudio.indexOf("-shortest") >= 0)
            Assert.isTrue(withAudio.indexOf("-i '/tmp/f/slide-01.mp3'") >= 0)
            const silent = buildSlideMuxCommand("ffmpeg", "/tmp/f/segment-01.mp4", "/tmp/f/slide-01.jpg", "/tmp/f/slide-01.mp3", 30, 3, false)
            Assert.isTrue(silent.indexOf("-shortest") < 0)
            Assert.isTrue(silent.indexOf("anullsrc") >= 0)
            Assert.isTrue(silent.indexOf("-t 3") >= 0)
        })

        test("buildConcatCommand renders the lossless concat invocation", () => {
            const cmd = buildConcatCommand("ffmpeg", "/tmp/f/concat.txt", "deck.mp4")
            Assert.equal(cmd, "'ffmpeg' -y -hide_banner -loglevel error -f concat -safe 0 -i '/tmp/f/concat.txt' -c copy -movflags +faststart 'deck.mp4'")
        })

        test("parseExportMode maps the --mode values and rejects unknown ones", () => {
            Assert.equal(parseExportMode("live") == ExportMode.Live, true)
            Assert.equal(parseExportMode("stills") == ExportMode.Stills, true)
            let threw = false
            try {
                parseExportMode("bogus")
            } catch (e) {
                threw = true
            }
            Assert.isTrue(threw)
        })

        test("livePlanFor schedules entry, per-fragment advances, and a tail", () => {
            const plan = livePlanFor(5, {})
            Assert.equal(plan.entryMs, 450)
            Assert.equal(plan.perFragmentMs, 1000)
            Assert.equal(plan.tailMs, 600)
            Assert.equal(plan.totalMs, 6050)
            Assert.equal(plan.frames, 182)
        })

        test("fragmentAt advances after the entry and clamps at the last fragment", () => {
            const plan = livePlanFor(5, {})
            Assert.equal(fragmentAt(plan, 0.0f), 0)
            Assert.equal(fragmentAt(plan, 450.0f), 0)
            Assert.equal(fragmentAt(plan, 450.5f), 1)
            Assert.equal(fragmentAt(plan, 1449.0f), 1)
            Assert.equal(fragmentAt(plan, 1450.0f), 2)
            Assert.equal(fragmentAt(plan, 60000.0f), 5)
        })

        test("framesDirFor and frameFileName name the live intermediates", () => {
            Assert.equal(framesDirFor("/tmp/f", 0), "/tmp/f/frames-01")
            Assert.equal(frameFileName(182, 1), "f182-0001.jpg")
            Assert.equal(frameFileName(182, 12), "f182-0012.jpg")
            Assert.equal(frameFileName(182, 345), "f182-0345.jpg")
            Assert.equal(frameFileName(182, 6789), "f182-6789.jpg")
            Assert.equal(frameSequencePattern(182), "f182-%04d.jpg")
        })

        test("buildProbeDurationCommand prints only the duration", () => {
            const cmd = buildProbeDurationCommand("ffprobe", "/tmp/f/slide-01.mp3")
            Assert.equal(cmd, "'ffprobe' -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 '/tmp/f/slide-01.mp3'")
        })

        test("buildSequenceMuxCommand clones the last frame and normalizes audio", () => {
            const narrated = buildSequenceMuxCommand("ffmpeg", "/tmp/f/segment-01.mp4", "/tmp/f/frames-01/f182-%04d.jpg", "/tmp/f/slide-01.mp3", 30, 1.5f, true)
            Assert.isTrue(narrated.indexOf("-framerate 30 -i '/tmp/f/frames-01/f182-%04d.jpg'") >= 0)
            Assert.isTrue(narrated.indexOf("tpad=stop_mode=clone:stop_duration=1.5") >= 0)
            Assert.isTrue(narrated.indexOf("-i '/tmp/f/slide-01.mp3'") >= 0)
            Assert.isTrue(narrated.indexOf("-shortest") >= 0)
            Assert.isTrue(narrated.indexOf("-ar 44100 -ac 2") >= 0)
            const silent = buildSequenceMuxCommand("ffmpeg", "/tmp/f/segment-01.mp4", "/tmp/f/frames-01/f182-%04d.jpg", "/tmp/f/slide-01.mp3", 30, 0.0f, false)
            Assert.isTrue(silent.indexOf("-vf") < 0)
            Assert.isTrue(silent.indexOf("anullsrc") >= 0)
            Assert.isTrue(silent.indexOf("-shortest") >= 0)
        })
    })
}
