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

import { memo } from 'arkui.incremental.runtime.annotations'
import { periodicAnimation, rememberAnimatedState } from 'arkui.incremental.runtime'
import { ApplicationContext, Column, RunApplication, Text } from 'arktsx.ui'
import { Libc } from 'arktsx.libc'

// Test-harness state (like _testExitCode in harness.ets): a per-frame counter
// bumped by the animation's reactive read, plus the pass/fail result.
class AnimationProbe {
    // Plain (non-reactive) field — written on the main loop, read once on the
    // worker. Avoids a MutableState read+write in the content lambda, which
    // would create a self-dependency and re-render loop.
    frames: long = 0
}

let _probe: AnimationProbe | undefined = undefined
let _pacingFailed: boolean = false

@memo
function PacingApp(ctx: ApplicationContext) {
    const anim = rememberAnimatedState<float>(() =>
        periodicAnimation<float>(16, (count: long): float => count.toFloat()), true)
    Column({ widthSpec: "100%", heightSpec: "100%" }) {
        // Reactive read: the Text re-renders (damage) every animation tick — the
        // damage is what keeps the headless loop pacing at 60 Hz instead of
        // idling into the 1000 ms poll. Each re-run of this content lambda is one
        // rendered frame.
        Text(`tick ${anim.value.toInt() % 1000}`, { fontSize: 20 })
        const probe = _probe
        if (probe !== undefined) {
            probe.frames = probe.frames + 1
        }
    }
}

/**
 * Non-test-mode pacing check: a continuous (damage-driven) animation must
 * advance at ~60 Hz in headless mode, not throttle to the idle poll (~1 Hz).
 *
 * Deliberately does NOT use runHeadlessTest — that harness enables test mode,
 * which skips waitIdleIfNeeded, and getFrameDataThen sets needDraw (masking the
 * bug). A one-shot dispatcher timer is the observer: an interval would keep
 * waking the loop and mask the throttle too.
 */
export function testAnimationPacing(): void {
    Libc.initCrashHandlers()
    RunApplication(PacingApp, {
        appTitle: "animation-pacing",
        frameWidth: 300,
        frameHeight: 200,
        headless: true,
        onInitApp: (ctx: ApplicationContext) => {
            _probe = new AnimationProbe()
            ctx.getDispatcher().setTimeout(() => {
                const frames: long = _probe!.frames
                // Paced: ~16–60 Hz (32–120 frames over 2 s, the headless 17 ms
                // interval plus per-frame overhead is not a precise 60 Hz).
                // Throttled: the 1000 ms idle poll yields ~2–3 frames. 15 sits
                // far from both, so a slow CI runner still passes.
                if (frames < 15) {
                    console.error(`[ANIMATION-PACING] FAIL: ${frames} frames in 2s (idle-poll throttling?)`)
                    _pacingFailed = true
                } else {
                    console.log(`[ANIMATION-PACING] PASS: ${frames} frames in 2s`)
                }
                ctx.requestExit()
            }, 2000)
        },
    })
    new StdProcess.ProcessManager().exit(_pacingFailed ? 1 : 0)
}
