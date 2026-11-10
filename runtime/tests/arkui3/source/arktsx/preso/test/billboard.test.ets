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
import { memo } from "arkui.incremental.runtime.annotations"
import { PresoSlide, slideOf } from "../lib/deck"
import { BILLBOARD_DWELL_MS, nextBillboardSlide } from "../lib/player"

@memo
function EmptySlideContent(): void {
}

export function main(): void {
    suite("preso billboard", () => {
        test("nextBillboardSlide advances and wraps the last slide to the first", () => {
            Assert.equal(nextBillboardSlide(0, 3), 1)
            Assert.equal(nextBillboardSlide(1, 3), 2)
            Assert.equal(nextBillboardSlide(2, 3), 0)
            // A single-slide deck loops onto itself.
            Assert.equal(nextBillboardSlide(0, 1), 0)
        })

        test("slideOf threads an optional per-slide dwell", () => {
            const plain: PresoSlide = slideOf("plain", "Plain", EmptySlideContent)
            Assert.isTrue(plain.dwellMs === undefined)
            const lingering: PresoSlide = slideOf("linger", "Linger", EmptySlideContent, 0, "", undefined, 12000)
            Assert.equal(lingering.dwellMs, 12000)
        })

        test("the default dwell is a sane signage cadence", () => {
            Assert.equal(BILLBOARD_DWELL_MS, 8000)
        })
    })
}
