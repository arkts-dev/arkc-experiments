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

import { Assert } from "@koalaui/harness"
import { HttpClient } from "arktsx.http-client"
import { Base64, DirectBuffer } from "arktsx.io"
import { Image } from "arktsx.graphics"
import {
    AestheticProfileId,
    getAestheticProfile,
    JudgedScreen,
    VisionJudge,
    visionJudgeConfigFromEnv
} from "arktsx.aesthetics"
import { cleanFrame, clutteredFrame, frameJpegBase64 } from "./frames"

/** Small synthetic JPEG: white field, one black-bordered card. */
function syntheticJpegBase64(): string {
    const width: int = 120
    const height: int = 160
    const buffer = new DirectBuffer(width * height * 4)
    for (let y: int = 0; y < height; y++) {
        for (let x: int = 0; x < width; x++) {
            const i = (y * width + x) * 4
            const onFrame = x === 16 || x === 100 || y === 24 || y === 120
            const shade = onFrame ? 0 : 255
            buffer.writeInt8(i, shade)
            buffer.writeInt8(i + 1, shade)
            buffer.writeInt8(i + 2, shade)
            buffer.writeInt8(i + 3, 255)
        }
    }
    const jpeg = Image.encodeRgbaToJpeg(buffer.address(), width, height, 80)
    const wrapper = new DirectBuffer(jpeg.writableData(), jpeg.size, jpeg)
    const base64 = Base64.encodeBuffer(wrapper)
    wrapper.close()
    buffer.close()
    return base64
}

export async function main(): Promise<void> {
    const config = visionJudgeConfigFromEnv()
    if (config === undefined) {
        console.log("[TEST] Skipping vision judge network test: no API key (AESTHETICS_VISION_API_KEY / LITELLM_API_KEY / GLM_API_KEY)")
        return
    }
    const judge = new VisionJudge(new HttpClient(), config)
    try {
        const screen = new JudgedScreen("test-screen", syntheticJpegBase64(), ["card-1"], "a simple card screen")
        const verdict = await judge.judge(screen, getAestheticProfile(AestheticProfileId.US))
        console.log(`[TEST] vision judge: axes=${verdict.axes.size} findings=${verdict.findings.length} discarded=${verdict.discardedFindings}`)
        console.log(`[TEST] vision judge summary: ${verdict.summary}`)
        Assert.isTrue(verdict.axes.size > 0)

        // Known-preference validation: the judge must independently prefer
        // the clean grid over the jittered clutter — in both presentation
        // orders (compareBothOrders ties on disagreement).
        const clean = cleanFrame()
        const cluttered = clutteredFrame()
        const cleanScreen = new JudgedScreen("clean", frameJpegBase64(clean), [], "a three-card grid with a banner")
        const clutteredScreen = new JudgedScreen("cluttered", frameJpegBase64(cluttered), [], "a three-card grid with a banner")
        const preference = await judge.compareBothOrders(cleanScreen, clutteredScreen, getAestheticProfile(AestheticProfileId.US))
        console.log(`[TEST] vision judge pairwise: winner=${preference.winner} — ${preference.reason}`)
        Assert.equal(preference.winner, "a")
        clean.rgba.close()
        cluttered.rgba.close()
    } finally {
        judge.shutdown()
    }
}
