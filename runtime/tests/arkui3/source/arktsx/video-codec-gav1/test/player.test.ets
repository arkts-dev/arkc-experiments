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

import { Assert } from "@koalaui/harness"
import { Dispatcher, PipeWaiter } from "arktsx.io"
import {
    DecodedVideoFrame,
    FileVideoSource,
    ManualPlaybackClock,
    PlaybackState,
    VideoPlayer,
    VideoPlayerOptions,
} from "arktsx.video"
import { registerGav1Backend } from "arktsx.video-codec-gav1"

// Decode-backed VideoPlayer engine tests. The whole point is determinism: the
// player, its pump loop, the ManualPlaybackClock, and this test body all run
// on ONE injected dispatcher, so advancing the clock plus one settle hop fully
// drains every pump iteration without real time passing.
const FIXTURE_SMALL = "../video/test/fixtures/av1-64x48.ivf" // 24 frames, GOP 12
const EXPECTED_FRAMES: int = 24

class FrameLog {
    readonly ptsUs: long[] = []

    count(): int {
        return this.ptsUs.length
    }

    lastPtsUs(): long {
        return this.ptsUs[this.ptsUs.length - 1]
    }
}

/** One timer hop runs all microtasks queued on the dispatcher. */
async function settle(dispatcher: Dispatcher): Promise<void> {
    await dispatcher.delay(0)
    await dispatcher.delay(0)
}

function makePlayer(dispatcher: Dispatcher, clock: ManualPlaybackClock, loop: boolean, log: FrameLog): VideoPlayer {
    const options = new VideoPlayerOptions()
    options.dispatcher = dispatcher
    options.clock = clock
    options.loop = loop
    const player = new VideoPlayer(options)
    player.onFrame = (frame: DecodedVideoFrame): void => {
        log.ptsUs.push(frame.ptsUs)
    }
    return player
}

async function loadFixture(player: VideoPlayer, log: FrameLog): Promise<void> {
    const ok = await player.load(new FileVideoSource(FIXTURE_SMALL))
    Assert.isTrue(ok, `load must succeed: ${player.errorText()}`)
    Assert.equal(player.playbackState(), PlaybackState.PREPARED, "state must be PREPARED after load")
    Assert.equal(player.width(), 64, "frame width")
    Assert.equal(player.height(), 48, "frame height")
    Assert.isTrue(player.durationUs() > 0, "duration must be positive")
    // load() decodes and presents frame 0 so sinks can show it immediately.
    Assert.equal(log.count(), 1, "exactly the first frame is presented during load")
    Assert.equal(log.lastPtsUs(), 0, "first frame pts is 0")
}

/** Step the clock in quarter-frame slices until the state leaves PLAYING. */
async function driveUntilNotPlaying(
    dispatcher: Dispatcher,
    clock: ManualPlaybackClock,
    player: VideoPlayer,
    stepUs: long,
    maxSteps: int
): Promise<void> {
    for (let step: int = 0; step < maxSteps; step++) {
        clock.advanceUs(stepUs)
        await settle(dispatcher)
        if (player.playbackState() !== PlaybackState.PLAYING) {
            return
        }
    }
    Assert.isTrue(false, `playback did not finish within ${maxSteps} steps`)
}

async function testPlayerLoadAndComplete(dispatcher: Dispatcher): Promise<void> {
    const clock = new ManualPlaybackClock()
    const log = new FrameLog()
    const player = makePlayer(dispatcher, clock, false, log)
    let completions = 0
    player.onCompleted = (): void => {
        completions++
    }
    try {
        await loadFixture(player, log)

        player.play()
        await settle(dispatcher)
        Assert.equal(player.playbackState(), PlaybackState.PLAYING, "play() must set PLAYING")

        // Discover the frame interval from the second presented frame, then
        // drive in quarter-frame steps (never late enough to trigger drops).
        const step: long = 5000 // 5 ms probe steps until frame 1 presents
        for (let i: int = 0; i < 200 && log.count() < 2; i++) {
            clock.advanceUs(step)
            await settle(dispatcher)
        }
        Assert.isTrue(log.count() >= 2, "second frame must present while playing")
        const frameInterval = log.ptsUs[1] - log.ptsUs[0]
        Assert.isTrue(frameInterval > 0, "frame interval must be positive")

        await driveUntilNotPlaying(dispatcher, clock, player, frameInterval / 4, 400)

        Assert.equal(player.playbackState(), PlaybackState.COMPLETED, "state must be COMPLETED")
        Assert.equal(completions, 1, "onCompleted must fire exactly once")
        Assert.equal(log.count(), EXPECTED_FRAMES, `all ${EXPECTED_FRAMES} frames must present`)
        for (let i: int = 1; i < log.count(); i++) {
            Assert.isTrue(log.ptsUs[i] > log.ptsUs[i - 1], "presented pts must be strictly increasing")
        }
        Assert.equal(player.positionUs(), player.durationUs(), "position clamps to duration at completion")

        // Replaying from COMPLETED restarts from zero.
        player.play()
        await settle(dispatcher)
        Assert.equal(player.playbackState(), PlaybackState.PLAYING, "play from COMPLETED restarts")
        Assert.equal(player.positionUs(), 0, "replay restarts at position 0")
    } finally {
        player.close()
    }
    console.log("player load-and-complete test passed")
}

async function testPlayerPauseSeekResume(dispatcher: Dispatcher): Promise<void> {
    const clock = new ManualPlaybackClock()
    const log = new FrameLog()
    const player = makePlayer(dispatcher, clock, false, log)
    try {
        await loadFixture(player, log)
        const duration = player.durationUs()

        player.play()
        await settle(dispatcher)
        player.pause()
        await settle(dispatcher)
        Assert.equal(player.playbackState(), PlaybackState.PAUSED, "pause() must set PAUSED")
        const pausedCount = log.count()

        // No clock advance => no further frames while paused.
        await settle(dispatcher)
        Assert.equal(log.count(), pausedCount, "paused player must not present frames")

        // Seek to the middle: demuxer lands on the keyframe at/below the
        // target, decodes forward, and presents the frame at/after it.
        const target = duration / 2
        player.seekTo(target)
        // Seeking may yield between decodes. Wait for the landed frame without advancing playback.
        for (let i = 0; i < EXPECTED_FRAMES && log.count() === pausedCount; i++) {
            await dispatcher.delay(0)
        }
        Assert.equal(player.playbackState(), PlaybackState.PAUSED, "seek while paused keeps PAUSED")
        Assert.equal(player.positionUs(), target, "seek anchors position at the requested target")
        Assert.isTrue(log.count() > pausedCount, "seek must present the landed frame")
        Assert.isTrue(log.lastPtsUs() >= target, "presented seek frame must be at/after the target")
        const afterSeekCount = log.count()

        // Resume: presentation continues forward from the seek point.
        player.play()
        await settle(dispatcher)
        Assert.equal(player.playbackState(), PlaybackState.PLAYING, "resume after seek")
        for (let i: int = 0; i < 200 && log.count() < afterSeekCount + 2; i++) {
            clock.advanceUs(5000)
            await settle(dispatcher)
        }
        Assert.isTrue(log.count() >= afterSeekCount + 2, "frames must continue after resume")
        Assert.isTrue(log.lastPtsUs() > target, "resumed playback moves past the seek target")
    } finally {
        player.close()
    }
    console.log("player pause-seek-resume test passed")
}

async function testPlayerLoopRestarts(dispatcher: Dispatcher): Promise<void> {
    const clock = new ManualPlaybackClock()
    const log = new FrameLog()
    const player = makePlayer(dispatcher, clock, true, log)
    try {
        await loadFixture(player, log)
        const duration = player.durationUs()

        player.play()
        await settle(dispatcher)

        // Quarter-frame steps; with GOP 12 the whole clip is ~24 intervals.
        const step: long = 8000
        let wrapped = false
        for (let i: int = 0; i < 600; i++) {
            clock.advanceUs(step)
            await settle(dispatcher)
            if (log.count() > EXPECTED_FRAMES && log.lastPtsUs() < duration / 2) {
                wrapped = true
                break
            }
        }
        Assert.isTrue(wrapped, "looping player must restart from the beginning after the last frame")
        Assert.equal(player.playbackState(), PlaybackState.PLAYING, "looping player stays PLAYING at the wrap")
    } finally {
        player.close()
    }
    console.log("player loop-restart test passed")
}

/** The deck clips for the in-deck playback probe: copy files to these fixed names — the compiled bundle references the paths, not the bytes. */
const DECK_CLIPS: string[] = [
    "../preso/demo/media/card1-av1.ivf",
    "../preso/demo/media/skyflow-av1.ivf",
]

/**
 * Probe: the deck's actual clip must load and present frames end to end —
 * load presents frame 0, play advances strictly increasing pts through the
 * gav1 backend. Dimensions are logged, not asserted, so any candidate works.
 */
async function testDeckClipPlayback(dispatcher: Dispatcher, path: string): Promise<void> {
    const clock = new ManualPlaybackClock()
    const log = new FrameLog()
    const player = makePlayer(dispatcher, clock, false, log)
    try {
        const ok = await player.load(new FileVideoSource(path))
        if (!ok) {
            // The clip is gitignored demo media — skip when the deck's media
            // is not staged rather than failing a colleague's test run.
            console.log(`PROBE SKIPPED: deck clip absent (gitignored demo media): ${path}`)
            return
        }
        Assert.equal(player.playbackState(), PlaybackState.PREPARED, "deck clip must reach PREPARED")
        console.log(`PROBE clip ${player.width()}x${player.height()}, frames after load: ${log.count()}`)

        player.play()
        await settle(dispatcher)
        Assert.equal(player.playbackState(), PlaybackState.PLAYING, "deck clip play() must set PLAYING")

        // Discover the frame interval from the second presented frame (the
        // engine tests' proven pattern), then drive in quarter-frame steps.
        for (let i: int = 0; i < 2000 && log.count() < 2; i++) {
            clock.advanceUs(5000)
            await settle(dispatcher)
        }
        Assert.isTrue(log.count() >= 2, "second frame must present while playing")
        const frameInterval = log.ptsUs[1] - log.ptsUs[0]
        Assert.isTrue(frameInterval > 0, "frame interval must be positive")
        for (let i: int = 0; i < 4000 && log.count() < 90; i++) {
            clock.advanceUs(frameInterval / 4)
            await settle(dispatcher)
        }
        Assert.isTrue(log.count() >= 90, `deck clip must sustain playback (presented ${log.count()} frames)`)
        for (let i: int = 1; i < log.count(); i++) {
            Assert.isTrue(log.ptsUs[i] > log.ptsUs[i - 1], "deck pts must be strictly increasing")
        }
        console.log(`PROBE PASSED: ${path}: ${log.count()} frames presented`)
    } finally {
        player.close()
    }
}

// A backend can accept the audio format without ever consuming samples.
// Loading alone presents the first frame, so check that playback advances.
async function testVideoWithAudio(dispatcher: Dispatcher): Promise<void> {
    const options = new VideoPlayerOptions()
    options.dispatcher = dispatcher
    const player = new VideoPlayer(options)
    const log = new FrameLog()
    player.onFrame = (frame: DecodedVideoFrame): void => { log.ptsUs.push(frame.ptsUs) }
    try {
        const ok = await player.load(new FileVideoSource("../video/test/fixtures/bigbuckbunny-av1-mp3.mp4"))
        Assert.isTrue(ok, player.errorText())
        player.play()
        for (let i = 0; i < 60 && log.count() < 2; i++) {
            await dispatcher.delay(50)
        }
        Assert.isTrue(log.count() >= 2 && log.lastPtsUs() > log.ptsUs[0], "Video must advance past the poster frame")
        player.pause()
        await settle(dispatcher)
    } finally {
        player.close()
        await settle(dispatcher)
    }
}

export async function main(): Promise<void> {
    registerGav1Backend() // idempotent

    const pipeWaiter = PipeWaiter.create()
    Assert.isNotNull(pipeWaiter, "PipeWaiter.create() must succeed")
    const dispatcher = new Dispatcher(pipeWaiter!, undefined, undefined)
    try {
        const done = new Promise<void>((resolve: (value: undefined) => void, reject: (e: Error) => void): void => {
            dispatcher.setTimeout((): void => {
                testPlayerLoadAndComplete(dispatcher)
                    .then((): Promise<void> => testPlayerPauseSeekResume(dispatcher))
                    .then((): Promise<void> => testPlayerLoopRestarts(dispatcher))
                    .then((): Promise<void> => testVideoWithAudio(dispatcher))
                    .then((): Promise<void> => {
                        // Sequenced, not parallel: one player and clock per clip.
                        let chain: Promise<void> = Promise.resolve()
                        for (const clip of DECK_CLIPS) {
                            const path = clip
                            chain = chain.then((): Promise<void> => testDeckClipPlayback(dispatcher, path))
                        }
                        return chain
                    })
                    .then((): void => resolve(undefined))
                    .catch((e: Error): void => reject(e))
            }, 0)
        })
        await done
    } finally {
        dispatcher.shutdown()
    }
    console.log("player engine tests passed")
}
