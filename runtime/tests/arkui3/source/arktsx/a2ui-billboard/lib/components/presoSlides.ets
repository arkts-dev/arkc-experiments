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
import { memoBind, rememberMutableState } from 'arkui.incremental.runtime'
import {
    ComponentCommonOptions,
    DynamicParser,
    DynamicString,
    renderChild,
} from "arktsx.a2ui"
import {
    AgendaSlide,
    BulletSlide,
    Card as PresoCard,
    Code as PresoCode,
    CodeSlide,
    CoverSlide,
    parseBackgroundKind,
    SlideCursor,
    PresoBackgroundKind,
    ProvidePresoCursor,
    ProvidePresoSlideIndex,
    QuoteSlide,
    SectionDivider,
    SlideFrame,
    SlideHeader,
    SplitSlide,
    Stat,
    StatSlide,
    Step,
    StepsSlide,
} from "arktsx.preso"
import { resolveStringField } from "./dynamicValue"

// Preso's slide scaffolds as A2UI components: cover, section divider, header,
// framed body, bullets, big-number stats, split, quote, agenda, steps, code.
// They are slide-shaped — full-bleed Stretched layouts painting the active
// theme's background — so they read best as direct children of a surface root
// (the billboard renders surfaces in a full-screen Stretched column). Titles,
// kickers, quotes and code text resolve dynamically so a live surface re-words
// itself from updateDataModel pushes; ids, offsets and flags stay static.
//
// Reveal-aware scaffolds (BulletSlide, AgendaSlide, StepsSlide, and StatSlide's
// count-up) read preso's player cursor for their fragment index. A billboard
// surface renders outside any player, so those wrappers provide the
// fully-revealed cursor the preso tests use (preso/test/data.test.ets) — a
// signage slide always shows every fragment.
//
// Theme: these all read `currentSlideTheme()`, i.e. the ambient arkui3 theme —
// the billboard theme BillboardSurfaceRoot installs. No preso deck theme is
// involved for this family.
//
// not wrapped: none — every slide scaffold below takes plain data or A2UI
// children; none needs a PresoSlide/deck object, speaker notes, or a caller-
// supplied fragment index.

/** Fragment count past every scaffold's last reveal — the value preso's own tests use. */
const FULLY_REVEALED_FRAGMENT: int = 99

@memo
function ProvideRevealedSlide(@memo content: () => void): void {
    const cursor = rememberMutableState(new SlideCursor(0, FULLY_REVEALED_FRAGMENT))
    ProvidePresoCursor(cursor) {
        ProvidePresoSlideIndex(0) {
            content()
        }
    }
}

function parseDynamicStringField(jsonElement: jsonx.JsonElement, key: string): DynamicString | undefined {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined) return undefined
    return DynamicParser.parseDynamicString(elem)
}

function parseStringField(jsonElement: jsonx.JsonElement, key: string, fallback: string): string {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonString) return fallback
    return elem.asString()
}

function parseIntField(jsonElement: jsonx.JsonElement, key: string, fallback: int): int {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonNumber) return fallback
    return elem.tryAsLong()?.toInt() ?? fallback
}

function parseBooleanField(jsonElement: jsonx.JsonElement, key: string, fallback: boolean): boolean {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined) return fallback
    if (elem.jsonType === jsonx.JsonType.JsonTrue) return true
    if (elem.jsonType === jsonx.JsonType.JsonFalse) return false
    return fallback
}

function parseStringListField(jsonElement: jsonx.JsonElement, key: string, out: string[]): void {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonArray) return
    const arr = elem.asArray()
    for (let i = 0; i < arr.length; i++) {
        if (arr[i].jsonType === jsonx.JsonType.JsonString) out.push(arr[i].asString())
    }
}

/**
 * Backdrop name → [PresoBackgroundKind]. LLM-generated data must not kill the
 * surface: preso's parser throws on unknown names (degrade to None), and an
 * `image` backdrop with no url would paint an empty frame (also None).
 */
function parseBackdropKind(value: string, image: string): PresoBackgroundKind {
    let kind: PresoBackgroundKind = PresoBackgroundKind.None
    try { kind = parseBackgroundKind(value) } catch (_) {}
    if (kind == PresoBackgroundKind.Image && image.length == 0) return PresoBackgroundKind.None
    return kind
}

/** Hero cover: centered display title, accent bar, optional kicker/subtitle/attribution. */
export class BillboardCoverSlideOptions extends ComponentCommonOptions {
    title?: DynamicString
    subtitle?: DynamicString
    kicker?: DynamicString
    /** Backdrop name: none (default), gradient, aurora, fluid, or image. */
    background: string = "none"
    /** Raster asset url for background: "image" (ignored by other kinds). */
    backgroundImage: string = ""
    /** Brand mark drawn in the cover's top-right corner. */
    logo: string = ""
    /** Attribution line replaces the accent bar (brand covers). */
    attribution?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardCoverSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardCoverSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        options.background = parseStringField(jsonElement, "background", "none")
        options.backgroundImage = parseStringField(jsonElement, "backgroundImage", "")
        options.logo = parseStringField(jsonElement, "logo", "")
        options.attribution = parseDynamicStringField(jsonElement, "attribution")
        return options
    }
}

@memo
export function BillboardCoverSlide(options: BillboardCoverSlideOptions): void {
    const title = resolveStringField(options.title)
    const subtitle = resolveStringField(options.subtitle)
    const kicker = resolveStringField(options.kicker)
    const attribution = resolveStringField(options.attribution)
    const background = parseBackdropKind(options.background, options.backgroundImage)
    CoverSlide(title, subtitle, kicker, background, options.backgroundImage, options.logo, attribution)
}

/** Full-bleed section break: big number, title, accent bar, subtitle. */
export class BillboardSectionDividerOptions extends ComponentCommonOptions {
    slideNumber?: DynamicString
    title?: DynamicString
    subtitle?: DynamicString
    background: string = "none"
    backgroundImage: string = ""
    /** Optional SVG path drawn above the number. */
    icon: string = ""
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardSectionDividerOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardSectionDividerOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.slideNumber = parseDynamicStringField(jsonElement, "number")
        options.title = parseDynamicStringField(jsonElement, "title")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.background = parseStringField(jsonElement, "background", "none")
        options.backgroundImage = parseStringField(jsonElement, "backgroundImage", "")
        options.icon = parseStringField(jsonElement, "icon", "")
        return options
    }
}

@memo
export function BillboardSectionDivider(options: BillboardSectionDividerOptions): void {
    const slideNumber = resolveStringField(options.slideNumber)
    const title = resolveStringField(options.title)
    const subtitle = resolveStringField(options.subtitle)
    const background = parseBackdropKind(options.background, options.backgroundImage)
    SectionDivider(slideNumber, title, subtitle, background, options.backgroundImage, options.icon)
}

/** Kicker + title + subtitle block, for surfaces that compose their own slide body. */
export class BillboardSlideHeaderOptions extends ComponentCommonOptions {
    title?: DynamicString
    kicker?: DynamicString
    subtitle?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardSlideHeaderOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardSlideHeaderOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        return options
    }
}

@memo
export function BillboardSlideHeader(options: BillboardSlideHeaderOptions): void {
    const title = resolveStringField(options.title)
    const kicker = resolveStringField(options.kicker)
    const subtitle = resolveStringField(options.subtitle)
    SlideHeader(title, kicker, subtitle)
}

/** Full slide frame: themed background, header, then the A2UI child content as the body. */
export class BillboardSlideFrameOptions extends ComponentCommonOptions {
    title?: DynamicString
    kicker?: DynamicString
    subtitle?: DynamicString
    background: string = "none"
    backgroundImage: string = ""
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardSlideFrameOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardSlideFrameOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.background = parseStringField(jsonElement, "background", "none")
        options.backgroundImage = parseStringField(jsonElement, "backgroundImage", "")
        return options
    }
}

@memo
export function BillboardSlideFrame(options: BillboardSlideFrameOptions, @memo content?: () => void): void {
    const title = resolveStringField(options.title)
    const kicker = resolveStringField(options.kicker)
    const subtitle = resolveStringField(options.subtitle)
    const background = parseBackdropKind(options.background, options.backgroundImage)
    SlideFrame(title, content ?? @memo () => {}, kicker, subtitle, background, options.backgroundImage)
}

/** Title + staggered bullet list. Every bullet shows at once (fully-revealed cursor). */
export class BillboardBulletSlideOptions extends ComponentCommonOptions {
    title?: DynamicString
    bullets: string[] = []
    kicker?: DynamicString
    subtitle?: DynamicString
    /** Inert under the billboard's fully-revealed cursor, but kept for parity with preso's signature. */
    startAt: int = 1
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardBulletSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardBulletSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        parseStringListField(jsonElement, "bullets", options.bullets)
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        options.subtitle = parseDynamicStringField(jsonElement, "subtitle")
        options.startAt = parseIntField(jsonElement, "startAt", 1)
        return options
    }
}

@memo
export function BillboardBulletSlide(options: BillboardBulletSlideOptions): void {
    const title = resolveStringField(options.title)
    const kicker = resolveStringField(options.kicker)
    const subtitle = resolveStringField(options.subtitle)
    ProvideRevealedSlide(@memo () => {
        BulletSlide(title, options.bullets, kicker, subtitle, options.startAt)
    })
}

/** One big-number stat in the wire schema. */
export class SlideStatSpec {
    value: string = ""
    label: string = ""
}

function parseSlideStatSpec(elem: jsonx.JsonElement): SlideStatSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new SlideStatSpec()
    spec.value = parseStringField(elem, "value", "")
    spec.label = parseStringField(elem, "label", "")
    return spec
}

/** Big-number stats in one row; `animate` counts each value up when the surface mounts. */
export class BillboardStatSlideOptions extends ComponentCommonOptions {
    stats: SlideStatSpec[] = []
    title?: DynamicString
    kicker?: DynamicString
    animate: boolean = false
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardStatSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardStatSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const statsElem = jsonElement.tryGetElement("stats")
        if (statsElem !== undefined && statsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = statsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseSlideStatSpec(arr[i])
                if (spec !== undefined) options.stats.push(spec)
            }
        }
        options.title = parseDynamicStringField(jsonElement, "title")
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        options.animate = parseBooleanField(jsonElement, "animate", false)
        return options
    }
}

@memo
export function BillboardStatSlide(options: BillboardStatSlideOptions): void {
    const title = resolveStringField(options.title)
    const kicker = resolveStringField(options.kicker)
    const stats: Stat[] = []
    for (let i = 0; i < options.stats.length; i++) {
        const spec = options.stats[i]
        stats.push({ value: spec.value, label: spec.label })
    }
    ProvideRevealedSlide(@memo () => {
        StatSlide(stats, title, kicker, options.animate)
    })
}

/**
 * Two-column split. The halves are child ids (like PanelRow's children) — the
 * surface knows them even though the preso call takes two @memo bodies.
 */
export class BillboardSplitSlideOptions extends ComponentCommonOptions {
    /** Child id rendered in the left half. */
    left: string = ""
    /** Child id rendered in the right half. */
    right: string = ""
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardSplitSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardSplitSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.left = parseStringField(jsonElement, "left", "")
        options.right = parseStringField(jsonElement, "right", "")
        return options
    }
}

@memo
export function BillboardSplitSlide(options: BillboardSplitSlideOptions): void {
    // Neither half named — nothing to split, and an empty row would still take
    // the slide's height.
    if (options.left.length == 0 && options.right.length == 0) return
    SplitSlide(memoBind(renderChild, options.left), memoBind(renderChild, options.right))
}

/** Centered pull-quote with a decorative mark and optional attribution. */
export class BillboardQuoteSlideOptions extends ComponentCommonOptions {
    quote?: DynamicString
    attribution?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardQuoteSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardQuoteSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.quote = parseDynamicStringField(jsonElement, "quote")
        options.attribution = parseDynamicStringField(jsonElement, "attribution")
        return options
    }
}

@memo
export function BillboardQuoteSlide(options: BillboardQuoteSlideOptions): void {
    const quote = resolveStringField(options.quote)
    const attribution = resolveStringField(options.attribution)
    QuoteSlide(quote, attribution)
}

/** Numbered table-of-contents. */
export class BillboardAgendaSlideOptions extends ComponentCommonOptions {
    title?: DynamicString
    items: string[] = []
    kicker?: DynamicString
    /** Inert under the billboard's fully-revealed cursor, but kept for parity with preso's signature. */
    startAt: int = 1
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardAgendaSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardAgendaSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        parseStringListField(jsonElement, "items", options.items)
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        options.startAt = parseIntField(jsonElement, "startAt", 1)
        return options
    }
}

@memo
export function BillboardAgendaSlide(options: BillboardAgendaSlideOptions): void {
    const title = resolveStringField(options.title)
    const kicker = resolveStringField(options.kicker)
    ProvideRevealedSlide(@memo () => {
        AgendaSlide(title, options.items, kicker, options.startAt)
    })
}

/** One numbered step in the wire schema. */
export class SlideStepSpec {
    label: string = ""
    detail: string = ""
    /** Optional SVG path rendered in the number chip. */
    icon: string = ""
}

function parseSlideStepSpec(elem: jsonx.JsonElement): SlideStepSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new SlideStepSpec()
    spec.label = parseStringField(elem, "label", "")
    spec.detail = parseStringField(elem, "detail", "")
    spec.icon = parseStringField(elem, "icon", "")
    return spec
}

/** Horizontal numbered steps. */
export class BillboardStepsSlideOptions extends ComponentCommonOptions {
    steps: SlideStepSpec[] = []
    title?: DynamicString
    kicker?: DynamicString
    /** Inert under the billboard's fully-revealed cursor, but kept for parity with preso's signature. */
    startAt: int = 1
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardStepsSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardStepsSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const stepsElem = jsonElement.tryGetElement("steps")
        if (stepsElem !== undefined && stepsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = stepsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseSlideStepSpec(arr[i])
                if (spec !== undefined) options.steps.push(spec)
            }
        }
        options.title = parseDynamicStringField(jsonElement, "title")
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        options.startAt = parseIntField(jsonElement, "startAt", 1)
        return options
    }
}

@memo
export function BillboardStepsSlide(options: BillboardStepsSlideOptions): void {
    const title = resolveStringField(options.title)
    const kicker = resolveStringField(options.kicker)
    const steps: Step[] = []
    for (let i = 0; i < options.steps.length; i++) {
        const spec = options.steps[i]
        // An empty icon string reads as absent to StepItem, so it always rides along.
        steps.push({ label: spec.label, detail: spec.detail, icon: spec.icon })
    }
    ProvideRevealedSlide(@memo () => {
        StepsSlide(steps, title, kicker, options.startAt)
    })
}

/** Themed surface panel with an optional title — the named [Card] wrapper (see also BillboardPanel). */
export class BillboardCardOptions extends ComponentCommonOptions {
    title?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardCardOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardCardOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        return options
    }
}

@memo
export function BillboardCard(options: BillboardCardOptions, @memo content?: () => void): void {
    const title = resolveStringField(options.title)
    PresoCard(title, content ?? @memo () => {})
}

/** Syntax-highlighted code block on a surface panel (preso's bundled mono face). */
export class BillboardCodeOptions extends ComponentCommonOptions {
    code?: DynamicString
    /** Caption above the block, e.g. "ts" — uppercased by the scaffold. */
    language?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardCodeOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardCodeOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.code = parseDynamicStringField(jsonElement, "code")
        options.language = parseDynamicStringField(jsonElement, "language")
        return options
    }
}

@memo
export function BillboardCode(options: BillboardCodeOptions): void {
    const code = resolveStringField(options.code)
    const language = resolveStringField(options.language)
    PresoCode(code, language)
}

/** Full-slide code scaffold: header + code block. */
export class BillboardCodeSlideOptions extends ComponentCommonOptions {
    title?: DynamicString
    code?: DynamicString
    language?: DynamicString
    kicker?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardCodeSlideOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardCodeSlideOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        options.code = parseDynamicStringField(jsonElement, "code")
        options.language = parseDynamicStringField(jsonElement, "language")
        options.kicker = parseDynamicStringField(jsonElement, "kicker")
        return options
    }
}

@memo
export function BillboardCodeSlide(options: BillboardCodeSlideOptions): void {
    const title = resolveStringField(options.title)
    const code = resolveStringField(options.code)
    const language = resolveStringField(options.language)
    const kicker = resolveStringField(options.kicker)
    CodeSlide(title, code, language, kicker)
}
