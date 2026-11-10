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
    Color,
    Column,
    HorizontalAlignment,
    Row,
    SizePolicy,
    Text,
    VerticalAlignment,
} from "arktsx.ui"
import {
    ComponentCommonOptions,
    DynamicParser,
    DynamicString,
} from "arktsx.a2ui"
import { CountUp, currentSlideTheme, parseStatValue, formatStatValue, SlideTheme } from "arktsx.preso"
import { resolveStringField } from "./dynamicValue"

// KPI stats: preso's count-up big numbers as A2UI components. KpiStat is a
// single stat; StatRow lays out N inline stats with preso's per-count type
// step-down so a row never overflows.

export enum DeltaTrend {
    Up = 0,
    Down = 1,
    Flat = 2,
}

export function parseDeltaTrend(value: string): DeltaTrend {
    switch (value) {
        case "up": return DeltaTrend.Up
        case "down": return DeltaTrend.Down
        case "flat": return DeltaTrend.Flat
        // LLM-generated data must not kill the surface — unknown trends degrade to flat.
        default: return DeltaTrend.Flat
    }
}

/** Standalone KpiStat sizes; StatRow computes its own per-count sizes. */
export enum KpiSize {
    Hero = 0,
    Large = 1,
    Medium = 2,
}

export function parseKpiSize(value: string): KpiSize {
    switch (value) {
        case "hero": return KpiSize.Hero
        case "large": return KpiSize.Large
        case "medium": return KpiSize.Medium
        // LLM-generated data must not kill the surface — unknown sizes degrade to hero.
        default: return KpiSize.Hero
    }
}

function kpiTypeSizes(size: KpiSize, theme: SlideTheme): Array<int> {
    // The label under a stat is read from the same distance as the stat itself,
    // so it takes the body role rather than the caption one. At caption size
    // (18 against a 120 hero) it was a footnote on a billboard.
    if (size == KpiSize.Large) return [72, theme.bodySize]
    if (size == KpiSize.Medium) return [48, theme.bodySize]
    return [theme.displaySize, theme.bodySize]
}

function trendArrow(trend: DeltaTrend): string {
    if (trend == DeltaTrend.Up) return "▲"
    if (trend == DeltaTrend.Down) return "▼"
    return "■"
}

/**
 * The colour of a delta. Up and down read the theme's direction roles; a flat
 * delta is not a state at all, so it takes the muted text role rather than a
 * third colour of its own.
 *
 * These were three literals — a green, a red and a fixed grey — which meant a
 * delta kept its colour whatever the deck did, and the grey was chosen against
 * no particular background.
 */
function trendColor(theme: SlideTheme, trend: DeltaTrend): Color {
    if (trend == DeltaTrend.Up) return theme.positive
    if (trend == DeltaTrend.Down) return theme.negative
    return theme.textMuted
}

export class BillboardKpiStatOptions extends ComponentCommonOptions {
    value?: DynamicString
    label?: DynamicString
    delta?: DynamicString
    deltaTrend: string = "flat"
    animate: boolean = true
    size: string = "hero"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardKpiStatOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardKpiStatOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const valueElem = jsonElement.tryGetElement("value")
        if (valueElem !== undefined) options.value = DynamicParser.parseDynamicString(valueElem)
        const labelElem = jsonElement.tryGetElement("label")
        if (labelElem !== undefined) options.label = DynamicParser.parseDynamicString(labelElem)
        const deltaElem = jsonElement.tryGetElement("delta")
        if (deltaElem !== undefined) options.delta = DynamicParser.parseDynamicString(deltaElem)
        const trendElem = jsonElement.tryGetElement("deltaTrend")
        if (trendElem !== undefined && trendElem.jsonType === jsonx.JsonType.JsonString) options.deltaTrend = trendElem.asString()
        const animateElem = jsonElement.tryGetElement("animate")
        if (animateElem !== undefined) {
            if (animateElem.jsonType === jsonx.JsonType.JsonTrue) options.animate = true
            else if (animateElem.jsonType === jsonx.JsonType.JsonFalse) options.animate = false
        }
        const sizeElem = jsonElement.tryGetElement("size")
        if (sizeElem !== undefined && sizeElem.jsonType === jsonx.JsonType.JsonString) options.size = sizeElem.asString()
        return options
    }
}

@memo
export function BillboardKpiStat(options: BillboardKpiStatOptions): void {
    const valueText = (() => { const resolved = resolveStringField(options.value); return resolved.length > 0 ? resolved : "0" })()
    const labelText = resolveStringField(options.label)
    const deltaText = resolveStringField(options.delta)
    const trend = parseDeltaTrend(options.deltaTrend)
    const size = parseKpiSize(options.size)
    const parsed = parseStatValue(valueText)
    const theme = currentSlideTheme()
    const sizes = kpiTypeSizes(size, theme)
    const valueSize = sizes[0]
    const labelSize = sizes[1]
    Column({
        contentGap: 8,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
    }) {
        if (options.animate && !Number.isNaN(parsed.value)) {
            CountUp(parsed.value, parsed.decimals, parsed.suffix, true, valueSize, theme.accent)
        } else if (!Number.isNaN(parsed.value)) {
            Text(formatStatValue(parsed.value, parsed.decimals, parsed.suffix), {
                fontSize: valueSize,
                color: theme.accent,
                fontFamily: theme.fontFamily,
            })
        } else {
            // Non-numeric values ("—", "n/a") render verbatim — no count-up.
            Text(valueText, {
                fontSize: valueSize,
                color: theme.accent,
                fontFamily: theme.fontFamily,
            })
        }
        if (deltaText.length > 0) {
            Row({
                contentGap: 6,
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                verticalAlignment: VerticalAlignment.Center,
            }) {
                // The arrow rides at the same size as the number it marks. At
                // caption size it was a speck beside its own value.
                Text(trendArrow(trend), { fontSize: theme.subtitleSize, color: trendColor(theme, trend), fontFamily: theme.fontFamily })
                Text(deltaText, { fontSize: theme.subtitleSize, color: trendColor(theme, trend), fontFamily: theme.fontFamily })
            }
        }
        if (labelText.length > 0) {
            Text(labelText, { fontSize: labelSize, color: theme.textMuted, fontFamily: theme.fontFamily })
        }
    }
}

/** One stat of a StatRow, parsed from the inline `stats` array. */
export class StatSpec {
    value: string = "0"
    label: string = ""
    delta: string = ""
    deltaTrend: DeltaTrend = DeltaTrend.Flat
}

function parseStatSpec(elem: jsonx.JsonElement): StatSpec | undefined {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const spec = new StatSpec()
    const valueElem = elem.tryGetElement("value")
    if (valueElem !== undefined && valueElem.jsonType === jsonx.JsonType.JsonString) spec.value = valueElem.asString()
    const labelElem = elem.tryGetElement("label")
    if (labelElem !== undefined && labelElem.jsonType === jsonx.JsonType.JsonString) spec.label = labelElem.asString()
    const deltaElem = elem.tryGetElement("delta")
    if (deltaElem !== undefined && deltaElem.jsonType === jsonx.JsonType.JsonString) spec.delta = deltaElem.asString()
    const trendElem = elem.tryGetElement("deltaTrend")
    if (trendElem !== undefined && trendElem.jsonType === jsonx.JsonType.JsonString) {
        spec.deltaTrend = parseDeltaTrend(trendElem.asString())
    }
    return spec
}

export class BillboardStatRowOptions extends ComponentCommonOptions {
    stats: StatSpec[] = []
    animate: boolean = true
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardStatRowOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardStatRowOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const statsElem = jsonElement.tryGetElement("stats")
        if (statsElem !== undefined && statsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = statsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                const spec = parseStatSpec(arr[i])
                if (spec !== undefined) options.stats.push(spec)
            }
        }
        const animateElem = jsonElement.tryGetElement("animate")
        if (animateElem !== undefined) {
            if (animateElem.jsonType === jsonx.JsonType.JsonTrue) options.animate = true
            else if (animateElem.jsonType === jsonx.JsonType.JsonFalse) options.animate = false
        }
        return options
    }
}

/** Preso's per-count step-down (slides.ets statTypeSizes), sized to fit a combined screen. */
function statRowTypeSizes(count: int, theme: SlideTheme): Array<int> {
    if (count <= 4) return [72, theme.bodySize]
    if (count <= 6) return [56, theme.bodySize]
    return [48, theme.bodySize]
}

@memo
function StatRowItem(spec: StatSpec, animate: boolean, valueSize: int, labelSize: int, theme: SlideTheme): void {
    const parsed = parseStatValue(spec.value)
    Column({
        contentGap: 8,
        // Stretched children split a Row's main axis into equal shares (flow.ets),
        // so every stat cell gets the same width regardless of label length.
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
    }) {
        if (animate && !Number.isNaN(parsed.value)) {
            CountUp(parsed.value, parsed.decimals, parsed.suffix, true, valueSize, theme.accent)
        } else if (!Number.isNaN(parsed.value)) {
            Text(formatStatValue(parsed.value, parsed.decimals, parsed.suffix), {
                fontSize: valueSize,
                color: theme.accent,
                fontFamily: theme.fontFamily,
            })
        } else {
            // Non-numeric values ("—", "n/a") render verbatim — no count-up.
            Text(spec.value, {
                fontSize: valueSize,
                color: theme.accent,
                fontFamily: theme.fontFamily,
            })
        }
        if (spec.delta.length > 0) {
            Row({
                contentGap: 6,
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                verticalAlignment: VerticalAlignment.Center,
            }) {
                Text(trendArrow(spec.deltaTrend), { fontSize: theme.subtitleSize, color: trendColor(theme, spec.deltaTrend), fontFamily: theme.fontFamily })
                Text(spec.delta, { fontSize: theme.subtitleSize, color: trendColor(theme, spec.deltaTrend), fontFamily: theme.fontFamily })
            }
        }
        if (spec.label.length > 0) {
            Text(spec.label, { fontSize: labelSize, color: theme.textMuted, fontFamily: theme.fontFamily })
        }
    }
}

@memo
export function BillboardStatRow(options: BillboardStatRowOptions): void {
    const theme = currentSlideTheme()
    const sizes = statRowTypeSizes(options.stats.length, theme)
    const valueSize = sizes[0]
    const labelSize = sizes[1]
    Row({
        contentGap: theme.gap * 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Center,
    }) {
        // Key by content + index: server updateDataModel replaces the
        // whole array, so index-only keys would keep stale slots when a
        // KPI value changes; the value itself must be part of the key.
        RepeatByArray(options.stats, (spec: StatSpec, index: int): int => toCallsiteID(`${spec.value}|${spec.label}|${index}`),
            (spec: StatSpec, index: int): void => {
                StatRowItem(spec, options.animate, valueSize, labelSize, theme)
            })
    }
}
