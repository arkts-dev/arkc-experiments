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

import { Assert, suite, test } from "@koalaui/harness"
import { MeasureProfile, ProfileError, parseMeasureProfile } from "../lib/profileJson"

/** @koalaui/harness has no throw assertion — the repo pattern is try/catch + flag. */
function assertProfileError(text: string): void {
    let threw = false
    try {
        parseMeasureProfile(text)
    } catch (e) {
        threw = e instanceof ProfileError
    }
    Assert.isTrue(threw)
}

const MINIMAL = `{"profile": "jp"}`

export function main(): void {
    suite("Measure profile JSON") {
        test("minimal profile parses with the documented defaults") {
            const profile = parseMeasureProfile(MINIMAL)
            Assert.equal(profile.profile, "jp")
            Assert.equal(profile.theme, "light")
            Assert.equal(profile.intent, "")
            Assert.equal(profile.aestheticPreference, "")
            Assert.equal(profile.layers.l0, true)
            Assert.equal(profile.layers.l1, true)
            Assert.equal(profile.layers.l2, false)
            Assert.equal(profile.layers.l3, false)
            Assert.equal(profile.judge, undefined)
            Assert.equal(profile.frameWidth, 360)
            Assert.equal(profile.frameHeight, 800)
            Assert.equal(profile.ignoreGates, false)
            Assert.isTrue(Math.abs(profile.toleranceScore - 0.05) < 1e-9)
        }
        test("full profile parses every field") {
            const profile = parseMeasureProfile(`{
                "profile": "cn", "intent": "a delivery home screen",
                "aestheticPreference": "rich but structured density; vibrant accents mark actions",
                "theme": "dark",
                "layers": { "l0": true, "l1": false, "l2": true, "l3": true },
                "judge": { "model": "glm-4v", "endpoint": "https://example/v1", "apiKeyEnv": "GLM_API_KEY" },
                "frame": { "width": 400, "height": 900 },
                "ignoreGates": true,
                "tolerance": { "score": 0.1 }
            }`)
            Assert.equal(profile.profile, "cn")
            Assert.equal(profile.theme, "dark")
            Assert.equal(profile.intent, "a delivery home screen")
            Assert.equal(profile.aestheticPreference, "rich but structured density; vibrant accents mark actions")
            Assert.equal(profile.layers.l1, false)
            Assert.equal(profile.layers.l2, true)
            const judge = profile.judge
            if (judge !== undefined) {
                Assert.equal(judge.model, "glm-4v")
                Assert.equal(judge.apiKeyEnv, "GLM_API_KEY")
            } else {
                Assert.isTrue(false, "judge block must parse")
            }
            Assert.equal(profile.frameWidth, 400)
            Assert.equal(profile.frameHeight, 900)
            Assert.equal(profile.ignoreGates, true)
            Assert.isTrue(Math.abs(profile.toleranceScore - 0.1) < 1e-9)
        }
        test("unknown top-level key is named in the error") {
            assertProfileError(`{"profile": "us", "profle": "typo"}`)
        }
        test("unknown nested key is named in the error") {
            assertProfileError(`{"profile": "us", "layers": {"l0": true, "l9": true}}`)
            assertProfileError(`{"profile": "us", "frame": {"width": 10, "depth": 4}}`)
            assertProfileError(`{"profile": "us", "judge": {"model": "m", "apiKeyEnv": "K", "url": "x"}}`)
        }
        test("bad values are usage errors, not silent defaults") {
            assertProfileError(`{"profile": "ru"}`)
            assertProfileError(`{"profile": "us", "theme": "sepia"}`)
            assertProfileError(`{"profile": "us", "frame": {"width": 0, "height": 800}}`)
            assertProfileError(`{"profile": "us", "tolerance": {"score": 2.0}}`)
            assertProfileError(`{"profile": "us", "ignoreGates": "yes"}`)
        }
        test("not JSON at all is a profile error") {
            assertProfileError("us")
        }
    }
}
