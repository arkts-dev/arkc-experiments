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
import { PlaybackState, VideoError, VideoPlayer } from "arktsx.video"
import { FileVideoSource } from "arktsx.video"

// VideoPlayer state-machine tests that need no decoder backend (this package
// deliberately does not import arktsx.video-codec-gav1). The decode-backed
// engine tests live in the backend package, where registerGav1Backend() has
// run. Players here own their private worker; control methods only enqueue
// closures there, and each await hops to that worker and back.
const FIXTURE_SMALL = "test/fixtures/av1-64x48.ivf"

/** Drain queued continuations: one timer hop runs all pending microtasks. */
async function settle(dispatcher: Dispatcher): Promise<void> {
    await dispatcher.delay(0)
    await dispatcher.delay(0)
}

async function testPlayerControlsBeforeLoad(dispatcher: Dispatcher): Promise<void> {
    const player = new VideoPlayer()
    try {
        // Every control is a no-op in IDLE; none may throw or change state.
        player.play()
        player.pause()
        player.seekTo(0)
        await settle(dispatcher)
        Assert.equal(player.playbackState(), PlaybackState.IDLE, "controls before load must leave IDLE")

        player.stop()
        await settle(dispatcher)
        Assert.equal(player.playbackState(), PlaybackState.IDLE, "stop before load keeps IDLE")
    } finally {
        player.close()
    }
    await settle(dispatcher)
    Assert.equal(player.playbackState(), PlaybackState.CLOSED, "close() must reach CLOSED")
    player.close() // second close is a safe no-op
    console.log("player controls-before-load test passed")
}

async function testPlayerNoDecoderBackend(dispatcher: Dispatcher): Promise<void> {
    const player = new VideoPlayer()
    const states: PlaybackState[] = []
    player.onStateChanged = (from: PlaybackState, to: PlaybackState): void => {
        states.push(to)
    }
    let sawError = false
    player.onError = (code: VideoError, text: string): void => {
        sawError = true
        Assert.equal(code, VideoError.NO_DECODER_BACKEND, "error code must be NO_DECODER_BACKEND")
        Assert.isTrue(text.includes("registerGav1Backend"),
            `error text must name the backend import to add, got: ${text}`)
    }
    try {
        const ok = await player.load(new FileVideoSource(FIXTURE_SMALL))
        Assert.isFalse(ok, "load must fail without a decoder backend")
        Assert.equal(player.playbackState(), PlaybackState.FAILED, "state must be FAILED")
        Assert.equal(player.errorCode(), VideoError.NO_DECODER_BACKEND, "errorCode must be NO_DECODER_BACKEND")
        Assert.isTrue(sawError, "onError must have fired")
        Assert.equal(states[0], PlaybackState.PREPARING, "state path starts at PREPARING")
        Assert.equal(states[1], PlaybackState.FAILED, "state path ends at FAILED")
    } finally {
        player.close()
    }
    console.log("player no-decoder-backend test passed")
}

async function testPlayerMissingFile(dispatcher: Dispatcher): Promise<void> {
    const player = new VideoPlayer()
    try {
        const ok = await player.load(new FileVideoSource("test/fixtures/definitely-missing.ivf"))
        Assert.isFalse(ok, "load of a missing file must fail")
        Assert.equal(player.playbackState(), PlaybackState.FAILED, "missing file must reach FAILED")
        Assert.isTrue(player.errorText().length > 0, "missing file must set error text")
    } finally {
        player.close()
    }
    console.log("player missing-file test passed")
}

export async function main(): Promise<void> {
    const pipeWaiter = PipeWaiter.create()
    Assert.isNotNull(pipeWaiter, "PipeWaiter.create() must succeed")
    const dispatcher = new Dispatcher(pipeWaiter!, undefined, undefined)
    try {
        const done = new Promise<void>((resolve: (value: undefined) => void, reject: (e: Error) => void) => {
            dispatcher.setTimeout((): void => {
                testPlayerControlsBeforeLoad(dispatcher)
                    .then((): Promise<void> => testPlayerNoDecoderBackend(dispatcher))
                    .then((): Promise<void> => testPlayerMissingFile(dispatcher))
                    .then((): void => resolve(undefined))
                    .catch((e: Error): void => reject(e))
            }, 0)
        })
        await done
    } finally {
        dispatcher.shutdown()
    }
    console.log("player state-machine tests passed")
}
