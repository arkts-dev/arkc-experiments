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

import { PresoDeck } from "./deck"

/**
 * Pure navigation state: (slideIndex, fragment) within a deck.
 * Immutable — every navigation returns a new cursor, which is what a
 * `MutableState<SlideCursor>` holds in the player. Fragment semantics:
 * a slide with `fragmentCount == N` is fully shown at `fragment == N`;
 * `Reveal(at)` content appears once `fragment >= at`.
 */
export class SlideCursor {
    readonly slideIndex: int
    readonly fragment: int

    constructor(slideIndex: int = 0, fragment: int = 0) {
        this.slideIndex = slideIndex
        this.fragment = fragment
    }

    advance(deck: PresoDeck): SlideCursor {
        if (this.fragment < deck.slideAt(this.slideIndex).fragmentCount) {
            return new SlideCursor(this.slideIndex, this.fragment + 1)
        }
        if (this.slideIndex < deck.slideCount - 1) {
            return new SlideCursor(this.slideIndex + 1, 0)
        }
        return this
    }

    back(deck: PresoDeck): SlideCursor {
        if (this.fragment > 0) {
            return new SlideCursor(this.slideIndex, this.fragment - 1)
        }
        if (this.slideIndex > 0) {
            const previous = this.slideIndex - 1
            // Going back onto a slide lands on its fully-shown state, so the
            // presenter sees the complete slide, not its first fragment.
            return new SlideCursor(previous, deck.slideAt(previous).fragmentCount)
        }
        return this
    }

    /** Jump to a slide (clamped), reset to its first fragment. */
    atSlide(index: int, deck: PresoDeck): SlideCursor {
        const clamped = Math.max(0, Math.min(index, deck.slideCount - 1)).toInt()
        return new SlideCursor(clamped, 0)
    }

    /** Jump to a slide (clamped), fully shown — the navigator rail and slide
     *  pickers land here so a picked slide never starts mid-reveal. */
    atSlideFull(index: int, deck: PresoDeck): SlideCursor {
        const clamped = Math.max(0, Math.min(index, deck.slideCount - 1)).toInt()
        return new SlideCursor(clamped, deck.slideAt(clamped).fragmentCount)
    }

    /** Next slide, first fragment — slide-level navigation ignores fragments. */
    nextSlide(deck: PresoDeck): SlideCursor {
        return this.atSlide(this.slideIndex + 1, deck)
    }

    /** Previous slide, fully shown (its last fragment). */
    previousSlide(deck: PresoDeck): SlideCursor {
        if (this.slideIndex <= 0) return this
        const previous = this.slideIndex - 1
        return new SlideCursor(previous, deck.slideAt(previous).fragmentCount)
    }

    /** Whether a `Reveal(at)` group is currently visible. */
    reveals(at: int): boolean {
        return this.fragment >= at
    }

    isLastSlide(deck: PresoDeck): boolean {
        return this.slideIndex == deck.slideCount - 1
    }

    /** 1-based slide number for the footer and overview. */
    get slideNumber(): int {
        return this.slideIndex + 1
    }
}
