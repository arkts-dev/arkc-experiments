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
import { RepeatByArray, toCallsiteID } from 'arkui.incremental.runtime'
import {
    Alignment,
    Column,
    Container,
    HorizontalAlignment,
    indents,
    RoundedCorners,
    Row,
    SizePolicy,
    Text,
    TextAlignment,
    VerticalAlignment,
} from "arktsx.ui"
import { ComponentCommonOptions, renderChild } from "arktsx.a2ui"
import { currentSlideTheme } from "arktsx.preso"

// Content blocks: StepsFlow (numbered process), Quote (testimonial), and
// SplitLayout (two-cell hero split). Visuals follow preso's StepsSlide/
// QuoteSlide/SplitSlide at the billboard scale.

export class StepSpec {
    label: string = ""
    detail: string = ""
}

function parseStepSpec(elem: jsonx.JsonElement): StepSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new StepSpec()
    const labelElem = elem.tryGetElement("label")
    if (labelElem !== undefined && labelElem.jsonType === jsonx.JsonType.JsonString) spec.label = labelElem.asString()
    const detailElem = elem.tryGetElement("detail")
    if (detailElem !== undefined && detailElem.jsonType === jsonx.JsonType.JsonString) spec.detail = detailElem.asString()
    return spec
}

export class BillboardStepsFlowOptions extends ComponentCommonOptions {
    steps: StepSpec[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardStepsFlowOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardStepsFlowOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const stepsElem = jsonElement.tryGetElement("steps")
        if (stepsElem !== undefined && stepsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = stepsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseStepSpec(arr[i])
                if (spec !== undefined) options.steps.push(spec)
            }
        }
        return options
    }
}

/**
 * Preso's StepsSlide StepItem (slides.ets) at billboard scale.
 *
 * The numbered disc takes its hue from the step's *position*, so a process
 * reads as a progression — one hue per stage, cycling through the three accent
 * families. All four discs used to be the same accent, which is what a deck
 * looks like when only one accent role is ever live.
 */
@memo
function StepsFlowItem(index: int, stepNumber: string, spec: StepSpec): void {
    const theme = currentSlideTheme()
    // Each step owns an equal share of the row, so a long label wraps inside
    // its own cell. Wrapped, the cell sizes to its longest line instead, and
    // four model-written labels add up to more than the board is wide — the row
    // then overflows and the last disc is cut off at the edge.
    Column({
        contentGap: 12,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        // Top-pin the cell in its row: a Row places each child by the child's
        // own vertical self-alignment inside the tallest cell's band, and that
        // defaults to Center — so a cell whose detail wraps fewer lines sags
        // below the shared top line. Same knob NumberedPoints' grid cells
        // carry in preso (dense.ets).
        verticalAlignment: VerticalAlignment.Top,
    }) {
        // The disc is sized *from* its numeral rather than beside it: the
        // numeral takes the title role, so the circle grows with it and the two
        // stay in proportion at any density. Previously the disc was a fixed 64
        // and the numeral body-size — a 28 inside a 64, less than half the
        // circle, and a third of the KPI values beside it.
        Container({
            width: theme.titleSize * 3 / 2,
            height: theme.titleSize * 3 / 2,
            backgroundColor: theme.accentAt(index),
            corners: RoundedCorners.Circle,
            alignment: Alignment.Center,
        }) {
            Text(stepNumber, { fontSize: theme.titleSize, color: theme.onAccentAt(index), fontFamily: theme.fontFamily })
        }
        Text(spec.label, {
            fontSize: theme.subtitleSize,
            color: theme.textPrimary,
            textAlign: TextAlignment.Center,
            widthPolicy: SizePolicy.Stretched,
            fontFamily: theme.fontFamily,
            // One line, always: the label is a short token ("149▲"), and a
            // narrow cell must shrink it (below) rather than wrap — the native
            // paragraph breaks between the digits and the arrow, leaving the
            // arrow alone on the line below (a word joiner does not stop it).
            // A one-line box is also what makes the adaptive shrink engage:
            // a wrapped label still fits the cell's height, so without this
            // the shrink never fires.
            maxLines: 1,
            // Adaptive shrink: a step cell in a half-width column is narrow
            // enough that the budgeted label wraps past the cell's remaining
            // height; shrinking to 3/4 size keeps it inside instead of
            // spilling over the band below.
            minFontSize: theme.subtitleSize * 3 / 4,
            maxFontSize: theme.subtitleSize,
        })
        if (spec.detail.length > 0) {
            Text(spec.detail, {
                fontSize: theme.bodySize,
                color: theme.textMuted,
                textAlign: TextAlignment.Center,
                widthPolicy: SizePolicy.Stretched,
                fontFamily: theme.fontFamily,
                minFontSize: theme.bodySize * 3 / 4,
                maxFontSize: theme.bodySize,
            })
        }
    }
}

@memo
export function BillboardStepsFlow(options: BillboardStepsFlowOptions): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: theme.gap * 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
    }) {
        // Four numbered steps fit the content row; more squeeze the last
        // cell into a narrow wrap.
        const shown: StepSpec[] = options.steps.slice(0, 4)
        // Key by content + index: server updateDataModel replaces the
        // array, so index-only keys would keep stale slots on live updates.
        RepeatByArray(shown, (spec: StepSpec, index: int): int => toCallsiteID(`${spec.label}|${spec.detail}|${index}`),
            (spec: StepSpec, index: int): void => {
                StepsFlowItem(index, `${index + 1}`, spec)
            })
    }
}

export class BillboardQuoteOptions extends ComponentCommonOptions {
    quote: string = ""
    attribution: string = ""
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardQuoteOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardQuoteOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const quoteElem = jsonElement.tryGetElement("quote")
        if (quoteElem !== undefined && quoteElem.jsonType === jsonx.JsonType.JsonString) options.quote = quoteElem.asString()
        const attributionElem = jsonElement.tryGetElement("attribution")
        if (attributionElem !== undefined && attributionElem.jsonType === jsonx.JsonType.JsonString) options.attribution = attributionElem.asString()
        return options
    }
}

/**
 * Preso's QuoteSlide body (decorative mark, quote, accent bar, attribution) as a
 * content block.
 *
 * The quote speaks in the *third* accent family: the bar and the mark take the
 * tertiary roles, so a pull-quote is visibly a different voice from the primary
 * accent around it rather than the same blue at a larger size. The mark itself
 * is a tonal fill — tone 90 of that family in light, 30 in dark — which is the
 * reference's answer to a large decorative glyph: present, but not competing
 * with the quote it introduces.
 */
@memo
export function BillboardQuote(options: BillboardQuoteOptions): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        alignment: Alignment.Center,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        padding: indents(theme.gutter, 0, theme.gutter, 0),
    }) {
        Text("“", { fontSize: 180, color: theme.tertiaryContainer, fontFamily: theme.fontFamily })
        Text(options.quote, {
            fontSize: theme.titleSize,
            color: theme.textPrimary,
            textAlign: TextAlignment.Center,
            fontFamily: theme.fontFamily,
        })
        Container({
            width: 120,
            height: 6,
            backgroundColor: theme.tertiary,
            corners: RoundedCorners.dp(3),
        })
        if (options.attribution.length > 0) {
            Text(options.attribution, { fontSize: theme.subtitleSize, color: theme.textMuted, fontFamily: theme.fontFamily })
        }
    }
}

export class BillboardSplitLayoutOptions extends ComponentCommonOptions {
    children: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardSplitLayoutOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardSplitLayoutOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const childrenElem = jsonElement.tryGetElement("children")
        if (childrenElem !== undefined && childrenElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = childrenElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                if (arr[i].jsonType === jsonx.JsonType.JsonString) options.children.push(arr[i].asString())
            }
        }
        return options
    }
}

/** Preso's SplitSlide two-cell body; children[0] → left, children[1] → right. */
@memo
export function BillboardSplitLayout(options: BillboardSplitLayoutOptions, @memo content?: () => void): void {
    if (options.children.length < 2) {
        content?.()
        return
    }
    const leftId = options.children[0]
    const rightId = options.children[1]
    const theme = currentSlideTheme()
    Row({
        contentGap: theme.gap * 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            renderChild(leftId)
        }
        Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
            renderChild(rightId)
        }
    }
}
