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

import { Assert, Async } from "@koalaui/harness"
import { AnimatedImagePlayer, FileVideoSource } from "arktsx.video"

export function testAnimatedImagePlayerDefaults(): void {
    const player = new AnimatedImagePlayer()
    Assert.isFalse(player.isPlaying)
    Assert.isFalse(player.isLoaded)
    Assert.isTrue(player.frameCount === 0)
    Assert.isTrue(player.currentFrameIndex === 0)
    player.close()
    console.log("AnimatedImagePlayer defaults test passed")
}

export function testAnimatedImagePlayerLifecycle(): void {
    const player = new AnimatedImagePlayer()
    // play/pause/stop should be safe even when not loaded
    player.play()
    Assert.isFalse(player.isPlaying)
    player.pause()
    player.stop()
    Assert.isTrue(player.currentFrameIndex === 0)
    player.close()
    console.log("AnimatedImagePlayer lifecycle test passed")
}

export function testAnimatedImagePlayerSeekUnloaded(): void {
    const player = new AnimatedImagePlayer()
    player.seekFrame(5)
    Assert.isTrue(player.currentFrameIndex === 0)
    player.close()
    console.log("AnimatedImagePlayer seek unloaded test passed")
}

export async function testAnimatedImagePlayerMissingFile(): Promise<void> {
    const player = new AnimatedImagePlayer()
    const result = await player.load(new FileVideoSource("/nonexistent/path.gif"))
    Assert.isFalse(result)
    Assert.isFalse(player.isLoaded)
    Assert.isTrue(player.error.length > 0)
    player.close()
    console.log("AnimatedImagePlayer missing file test passed")
}

export async function main(): Promise<void> {
    testAnimatedImagePlayerDefaults()
    testAnimatedImagePlayerLifecycle()
    testAnimatedImagePlayerSeekUnloaded()
    await testAnimatedImagePlayerMissingFile()
}
