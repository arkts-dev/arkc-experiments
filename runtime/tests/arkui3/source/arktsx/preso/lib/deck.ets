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

import { memo } from "arkui.incremental.runtime.annotations"
import { Theme } from "arktsx.ui"

/**
 * Deck model: an ordered set of slides rendered by [DeckPlayer].
 *
 * A slide's content is a `@memo` function authored in the deck's design
 * coordinate space (see [SlideDesign]) — it never sees the real window size.
 * Reveal steps are declared per slide via `fragmentCount` and consumed by
 * `Reveal(at)` from `fragment.ets`.
 */

export interface SlideDesign {
    width: int
    height: int
}

/** 1280x720 design space — the default 16:9 slide. */
export const SLIDE_WIDE: SlideDesign = { width: 1280, height: 720 }

/**
 * Corporate footer repeated on every slide — the Huawei convention: a hairline
 * rule above a left brand mark and a right page number (optionally a document
 * or section label). Declared once on the deck so the player renders it
 * uniformly; slide content never draws its own footer.
 */
export interface PresoFooter {
    /** Left mark — brand / company name (e.g. "Huawei Investment & Holding Co., Ltd."). */
    brand: string
    /** Right label — document or section title (e.g. "2023 Annual Report"). */
    // @SuppressWarnings("optional-interface-property")
    label?: string
    /** Show the "n / total" page number on the right. Default: true. */
    // @SuppressWarnings("optional-interface-property")
    showNumber?: boolean
    /** Theme the footer band renders in; absent → the deck's presentation theme. */
    // @SuppressWarnings("optional-interface-property")
    theme?: Theme
}

export class PresoSlide {
    /** Stable identity for overview/jump-to navigation. */
    readonly id: string
    /** Human-readable title for the overview grid and exported outlines. */
    readonly title: string
    /**
     * Number of reveal steps. 0 = single-state slide; N = the slide has
     * `Reveal(1)`..`Reveal(N)` groups, each shown on one advance action.
     */
    readonly fragmentCount: int
    /** Speaker notes — rendered by the future presenter console (default language). */
    readonly notes: string
    /**
     * Localized speaker notes, keyed by language code (e.g. "zh", "en", "ru").
     * Voice-over synthesis and video export pick the entry for the requested
     * language, falling back to [notes] when the language has no entry.
     */
    readonly notesByLanguage?: Record<string, string>
    readonly content: @memo()() => void
    /**
     * Billboard dwell override in ms — how long the slide stays on screen in
     * kiosk mode before auto-advancing. `undefined` → the deck-wide billboard
     * default (see BillboardOptions). Talk playback ignores this.
     */
    readonly dwellMs?: int
    /**
     * Whether the slide supplies its own chrome and wants none of the deck's.
     *
     * A slide whose whole body is one full-bleed picture already carries
     * whatever furniture its source drew — including, when that picture is a
     * page of an exported deck, that deck's own footer. Drawing the corporate
     * footer over it stacks two footers in the same band and two page numbers
     * in the same corner. Such a slide sets this, and the player leaves it
     * bare.
     */
    readonly bare: boolean

    constructor(
        id: string,
        title: string,
        fragmentCount: int,
        notes: string,
        content: @memo()() => void,
        notesByLanguage?: Record<string, string>,
        dwellMs?: int,
        bare: boolean = false,
    ) {
        this.id = id
        this.title = title
        this.fragmentCount = fragmentCount
        this.notes = notes
        this.content = content
        this.notesByLanguage = notesByLanguage
        this.dwellMs = dwellMs
        this.bare = bare
    }
}

/**
 * Declares one slide. `content` must be a `@memo` function (referenced by
 * name, not an inline lambda) so the memo plugin tracks its callsites:
 *
 * ```ets
 * @memo
 * function WelcomeSlide(): void { ... }
 * const slide = slideOf("welcome", "Welcome", WelcomeSlide)
 * ```
 */
export function slideOf(
    id: string,
    title: string,
    content: @memo()() => void,
    fragmentCount: int = 0,
    notes: string = "",
    notesByLanguage?: Record<string, string>,
    dwellMs?: int,
    bare: boolean = false,
): PresoSlide {
    return new PresoSlide(id, title, fragmentCount, notes, content, notesByLanguage, dwellMs, bare)
}

/**
 * Declares a slide that supplies its own chrome — see [PresoSlide.bare].
 *
 * Spelled as its own function rather than a trailing `true` on [slideOf]: the
 * flag would otherwise sit past the fragment count, the Chinese notes and the
 * notes record, where a bare `true` reads as nothing at all.
 */
export function bareSlideOf(
    id: string,
    title: string,
    content: @memo()() => void,
    fragmentCount: int = 0,
    notes: string = "",
    notesByLanguage?: Record<string, string>,
): PresoSlide {
    return new PresoSlide(id, title, fragmentCount, notes, content, notesByLanguage, undefined, true)
}

export class PresoDeck {
    readonly title: string
    readonly design: SlideDesign
    readonly slides: Array<PresoSlide>
    /** Corporate footer shown on every slide; `undefined` → the player's bare page number. */
    readonly footer: PresoFooter | undefined

    constructor(
        title: string,
        slides: Array<PresoSlide>,
        design: SlideDesign = SLIDE_WIDE,
        footer: PresoFooter | undefined = undefined,
    ) {
        this.title = title
        this.slides = slides
        this.design = design
        this.footer = footer
    }

    get slideCount(): int {
        return this.slides.length
    }

    slideAt(index: int): PresoSlide {
        return this.slides[index]
    }
}

export function deckOf(
    title: string,
    slides: Array<PresoSlide>,
    design: SlideDesign = SLIDE_WIDE,
    footer: PresoFooter | undefined = undefined,
): PresoDeck {
    return new PresoDeck(title, slides, design, footer)
}

/** Zero-padded two-digit slide name (slide 0 → "01"), stable up to 99 slides. */
export function slideIndexName(index: int): string {
    return index < 9 ? `0${index + 1}` : `${index + 1}`
}
