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
import { PresoDeck, PresoSlide, deckOf, slideOf } from "../lib/deck"
import { SlideCursor } from "../lib/presentation"

@memo
function EmptySlideContent(): void {
}

export function deckWithFragments(fragmentCounts: Array<int>): PresoDeck {
    const slides = new Array<PresoSlide>()
    for (let i = 0; i < fragmentCounts.length; i++) {
        const index = i
        slides.push(slideOf(
            `slide-${index.toString()}`,
            `Slide ${(index + 1).toString()}`,
            EmptySlideContent,
            fragmentCounts[index],
        ))
    }
    return deckOf("navigation test deck", slides)
}

export function main(): void {
    suite("preso navigation", () => {
        test("advances through fragments before moving to the next slide", () => {
            const deck = deckWithFragments([2, 0, 0])
            let cursor = new SlideCursor()
            cursor = cursor.advance(deck)
            Assert.equal(cursor.slideIndex, 0)
            Assert.equal(cursor.fragment, 1)
            cursor = cursor.advance(deck)
            Assert.equal(cursor.slideIndex, 0)
            Assert.equal(cursor.fragment, 2)
            cursor = cursor.advance(deck)
            Assert.equal(cursor.slideIndex, 1)
            Assert.equal(cursor.fragment, 0)
        })

        test("back unwinds the fragment, then lands on the previous slide fully shown", () => {
            const deck = deckWithFragments([2, 1, 0])
            let cursor = new SlideCursor(1, 1)
            cursor = cursor.back(deck)
            Assert.equal(cursor.slideIndex, 1)
            Assert.equal(cursor.fragment, 0)
            cursor = cursor.back(deck)
            Assert.equal(cursor.slideIndex, 0)
            Assert.equal(cursor.fragment, 2)
        })

        test("is a no-op at the deck edges", () => {
            const deck = deckWithFragments([0, 0])
            const beforeFirst = new SlideCursor().back(deck)
            Assert.equal(beforeFirst.slideIndex, 0)
            const afterLast = new SlideCursor(1, 0).advance(deck)
            Assert.equal(afterLast.slideIndex, 1)
            Assert.equal(afterLast.fragment, 0)
        })

        test("atSlide clamps out-of-range jumps", () => {
            const deck = deckWithFragments([1, 1, 1])
            const tooFar = new SlideCursor().atSlide(99, deck)
            Assert.equal(tooFar.slideIndex, 2)
            const negative = new SlideCursor().atSlide(-5, deck)
            Assert.equal(negative.slideIndex, 0)
        })

        test("reveals gating is fragment >= at", () => {
            const cursor = new SlideCursor(0, 2)
            Assert.isTrue(cursor.reveals(1))
            Assert.isTrue(cursor.reveals(2))
            Assert.isFalse(cursor.reveals(3))
        })
    })
}
