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
import { DirectBuffer } from "arktsx.io"
import { LocalAestheticScorer, PixelFrame } from "arktsx.aesthetics"

export function main(): void {
    suite("Local aesthetic scorer (L2)") {
        test("missing weights degrade to unavailable, never throw") {
            const scorer = new LocalAestheticScorer("/nonexistent/aesthetic.param", "/nonexistent/aesthetic.bin")
            Assert.isTrue(!scorer.load())
            Assert.isTrue(!scorer.isAvailable())
            const buffer = new DirectBuffer(4 * 4 * 4)
            const frame = new PixelFrame(buffer, 4, 4)
            Assert.isTrue(scorer.score(frame) === undefined)
            scorer.close()
            buffer.close()
        }
        test("empty env paths leave the scorer unavailable") {
            const scorer = LocalAestheticScorer.fromEnv()
            Assert.isTrue(!scorer.isAvailable())
            Assert.isTrue(!scorer.load())
            scorer.close()
        }
    }
}
