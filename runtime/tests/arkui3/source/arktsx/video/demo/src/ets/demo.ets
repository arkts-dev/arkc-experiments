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

import {
    FileVideoSource,
    PlaybackState,
    VideoError,
    VideoPlayer,
    playbackStateToString,
} from "arktsx.video"

// The core video package is backend-free by design: it demuxes IVF/MP4
// containers and drives a decoder registry, but ships no codec. This demo
// exercises that gate — loading a real AV1 file without a registered backend
// fails cleanly with NO_DECODER_BACKEND (naming the import to add), never a
// crash or hang. The decode-backed end-to-end path lives in the demo app,
// which registers the gav1 backend at entry and renders frames via VideoView.

const FIXTURE_IVF = "test/fixtures/av1-320x180.ivf"

export function main(): void {
    console.log("=== Video Module Demo (core, backend-free) ===")

    const player = new VideoPlayer()
    let sawError = false
    player.onStateChanged = (from: PlaybackState, to: PlaybackState): void => {
        console.log(`  state: ${playbackStateToString(from)} -> ${playbackStateToString(to)}`)
    }
    player.onError = (code: VideoError, text: string): void => {
        sawError = true
        console.log(`  error ${code}: ${text}`)
    }

    player.load(new FileVideoSource(FIXTURE_IVF)).then((ok: boolean): void => {
        if (ok) {
            console.error("  UNEXPECTED: load succeeded without a backend")
        } else {
            console.log(`  load failed cleanly: state=${playbackStateToString(player.playbackState())}`)
            console.log(`  errorCode=${player.errorCode()}, text=${player.errorText()}`)
        }
        const gateOk = sawError && player.errorCode() === VideoError.NO_DECODER_BACKEND
        console.log(gateOk
            ? "=== Video Module Demo Complete (backend gate verified) ==="
            : "=== Video Module Demo FAILED: expected NO_DECODER_BACKEND ===")
        player.close()
        // Dispatcher workers outlive shutdown (io precedent); exit explicitly
        // so the demo process does not deadlock once the async load resolves.
        new StdProcess.ProcessManager().exit(gateOk ? 0 : 1)
    }).catch((e: Error): void => {
        console.error("  unexpected throw: " + e.message)
        player.close()
        new StdProcess.ProcessManager().exit(1)
    })
}
