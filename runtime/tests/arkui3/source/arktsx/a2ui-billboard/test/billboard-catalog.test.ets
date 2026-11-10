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

/**
 * Billboard catalog options-parsing tests: each component's JSON contract
 * parses into the typed options the renderers consume.
 */
import { Assert } from "@koalaui/harness"
import {
    expandScenePreset,
    materialFromName,
    parseScenePreset,
    parseSceneSpecElement,
    ScenePreset,
    ScenePresetOptions,
} from "arktsx.scene"
import { BillboardSlideCanvasOptions } from "../lib/components/canvas"
import { BillboardKickerOptions, BillboardDisplayTextOptions, BillboardTextOptions, parseDisplayTextRole, DisplayTextRole } from "../lib/components/text"
import { BillboardKpiStatOptions, BillboardStatRowOptions } from "../lib/components/stats"
import { BillboardPanelOptions, BillboardPanelRowOptions, BillboardCalloutOptions } from "../lib/components/panels"
import { BillboardBackgroundOptions } from "../lib/components/background"
import { BillboardColumnOptions, BillboardRowOptions } from "../lib/components/containers"
import { BillboardChartOptions } from "../lib/components/chart"
import { BillboardStepsFlowOptions, BillboardQuoteOptions, BillboardSplitLayoutOptions } from "../lib/components/flows"
import { BillboardMarqueeOptions, BillboardClockOptions, BillboardRotatorOptions, parseClockFormat, ClockFormat } from "../lib/components/signage"
import {
    BillboardTimelineOptions,
    BillboardScreenshotWallOptions,
    BillboardFigureColumnsOptions,
    BillboardTakeawayOptions,
    BillboardNumberedPointsOptions,
} from "../lib/components/report"
import { BillboardSceneOptions } from "../lib/components/scene"

function parseElement(json: string): jsonx.JsonElement {
    return JSON.parseJsonElement(json)
}

export function testKickerParsesText(): void {
    const options = BillboardKickerOptions.fromJSON(parseElement(`{"id": "k1", "component": "Kicker", "text": "GITEE · ARKUI3"}`))
    Assert.isDefined(options)
    Assert.equal(options!.text as string, "GITEE · ARKUI3")
}

export function testDisplayTextParsesRoleAndContent(): void {
    const options = BillboardDisplayTextOptions.fromJSON(parseElement(`{"id": "t1", "component": "DisplayText", "content": "Hello board", "role": "display", "align": "center"}`))
    Assert.isDefined(options)
    Assert.equal(options!.role, "display")
    Assert.equal(options!.align, "center")
    Assert.equal(parseDisplayTextRole("caption"), DisplayTextRole.Caption)
}

export function testTextParsesDslTextAndVariant(): void {
    // The DSL's TextContent emits the base-protocol shape — `text` + `variant`,
    // never `content`. The billboard registry must answer to it: the extended
    // protocol's own Text silently skipped every one of these (and a registry
    // disagreement crashed the renderer on the options cast).
    const options = BillboardTextOptions.fromJSON(parseElement(`{"id": "t2", "component": "Text", "text": "Stories: score vs comments", "variant": "h3"}`))
    Assert.isDefined(options)
    Assert.equal(options!.text as string, "Stories: score vs comments")
    Assert.equal(options!.variant, "h3")
    const bare = BillboardTextOptions.fromJSON(parseElement(`{"id": "t3", "component": "Text", "text": "no variant"}`))
    Assert.isDefined(bare)
    Assert.equal(bare!.variant, "body")
}

export function testKpiStatParsesValueAndTrend(): void {
    const options = BillboardKpiStatOptions.fromJSON(parseElement(`{"id": "s1", "component": "KpiStat", "value": "92%", "label": "Uptime", "delta": "+3", "deltaTrend": "up", "size": "large"}`))
    Assert.isDefined(options)
    Assert.equal(options!.value as string, "92%")
    Assert.equal(options!.deltaTrend, "up")
    Assert.equal(options!.size, "large")
}

export function testStatRowParsesInlineStats(): void {
    const options = BillboardStatRowOptions.fromJSON(parseElement(`{"id": "row", "component": "StatRow", "stats": [
        {"value": "12", "label": "open PRs"},
        {"value": "98%", "label": "CI passing", "delta": "2", "deltaTrend": "up"}
    ]}`))
    Assert.isDefined(options)
    Assert.equal(options!.stats.length, 2)
    Assert.equal(options!.stats[1].label, "CI passing")
}

export function testPanelParsesTitleAndChildren(): void {
    const panel = BillboardPanelOptions.fromJSON(parseElement(`{"id": "p1", "component": "Panel", "title": "Chart", "children": ["c1"]}`))
    Assert.isDefined(panel)
    Assert.equal(panel!.title as string, "Chart")
    const row = BillboardPanelRowOptions.fromJSON(parseElement(`{"id": "pr", "component": "PanelRow", "children": ["p1", "p2"]}`))
    Assert.isDefined(row)
    Assert.equal(row!.children.length, 2)
}

export function testContainersParseStringAndNumericSizes(): void {
    // The grid prompts emit band sizes both ways — spec strings ("100%") and
    // bare cell-math numbers (270 = 3 rows). Both must land on the spec fields;
    // a dropped numeric height would silently unwrap the band to content size.
    const col = BillboardColumnOptions.fromJSON(parseElement(`{"id": "c1", "component": "Column", "gap": 0, "padding": 80, "width": "100%", "height": 270, "align": "center"}`))
    Assert.isDefined(col)
    Assert.equal(col!.widthSpec, "100%")
    Assert.equal(col!.heightSpec, "270")
    Assert.equal(col!.align, "center")
    const row = BillboardRowOptions.fromJSON(parseElement(`{"id": "r1", "component": "Row", "width": 1600, "height": "90"}`))
    Assert.isDefined(row)
    Assert.equal(row!.widthSpec, "1600")
    Assert.equal(row!.heightSpec, "90")
    const nested = BillboardColumnOptions.fromJSON(parseElement(`{"id": "c2", "component": "Column", "height": 360}`))
    Assert.isDefined(nested)
    Assert.equal(nested!.heightSpec, "360")
    Assert.equal(nested!.widthSpec, "100%")
}

export function testBackgroundParsesKind(): void {
    const options = BillboardBackgroundOptions.fromJSON(parseElement(`{"id": "bg", "component": "Background", "background": "aurora", "children": ["col"]}`))
    Assert.isDefined(options)
    Assert.equal(options!.background, "aurora")
}

export function testChartParsesSeries(): void {
    const options = BillboardChartOptions.fromJSON(parseElement(`{"id": "ch", "component": "Chart", "type": "bar", "series": [{"name": "Merged", "values": [1, 2, 3, 4]}]}`))
    Assert.isDefined(options)
    Assert.equal(options!.type, "bar")
    Assert.equal(options!.series.length, 1)
    Assert.equal(options!.series[0].values.length, 4)
}

export function testFlowsParseStepsQuoteSplit(): void {
    const steps = BillboardStepsFlowOptions.fromJSON(parseElement(`{"id": "st", "component": "StepsFlow", "steps": [{"label": "#1516", "detail": "open"}, {"label": "#1509"}]}`))
    Assert.isDefined(steps)
    Assert.equal(steps!.steps.length, 2)
    const quote = BillboardQuoteOptions.fromJSON(parseElement(`{"id": "q", "component": "Quote", "quote": "A billboard is just a preso with nowhere to be.", "attribution": "— player"}`))
    Assert.isDefined(quote)
    Assert.equal(quote!.attribution, "— player")
    const split = BillboardSplitLayoutOptions.fromJSON(parseElement(`{"id": "sp", "component": "SplitLayout", "children": ["left", "right"]}`))
    Assert.isDefined(split)
    Assert.equal(split!.children.length, 2)
}

export function testSignageParsesMarqueeClockRotator(): void {
    const marquee = BillboardMarqueeOptions.fromJSON(parseElement(`{"id": "m", "component": "Marquee", "content": "strip text", "speed": 80}`))
    Assert.isDefined(marquee)
    Assert.equal(marquee!.content as string, "strip text")
    Assert.equal(marquee!.speed, 80.0)
    const clock = BillboardClockOptions.fromJSON(parseElement(`{"id": "ck", "component": "Clock", "format": "datetime"}`))
    Assert.isDefined(clock)
    Assert.equal(parseClockFormat(clock!.format), ClockFormat.DateTime)
    const rotator = BillboardRotatorOptions.fromJSON(parseElement(`{"id": "rot", "component": "Rotator", "children": ["a", "b"], "dwellMs": 5000, "crossfadeMs": 400}`))
    Assert.isDefined(rotator)
    Assert.equal(rotator!.children.length, 2)
    Assert.equal(rotator!.dwellMs, 5000)
}

export function testSlideCanvasParsesDesignSize(): void {
    const options = BillboardSlideCanvasOptions.fromJSON(parseElement(`{"id": "cv", "component": "SlideCanvas", "width": 1280, "height": 720, "children": ["col"]}`))
    Assert.isDefined(options)
    Assert.equal(options!.width, 1280.0)
    Assert.equal(options!.height, 720.0)
}

export function testCalloutParsesContent(): void {
    const options = BillboardCalloutOptions.fromJSON(parseElement(`{"id": "co", "component": "Callout", "content": "Release 1.2 is out", "title": "NEWS"}`))
    Assert.isDefined(options)
    Assert.equal(options!.content as string, "Release 1.2 is out")
}

export function testTimelineParsesMilestones(): void {
    const options = BillboardTimelineOptions.fromJSON(parseElement(`{"id": "tl", "component": "Timeline", "milestones": [
        {"date": "7/24", "label": "Kickoff", "status": "done"},
        {"date": "9/10", "label": "Billboard", "status": "current"},
        {"date": "12/01", "label": "GA"}
    ]}`))
    Assert.isDefined(options)
    Assert.equal(options!.milestones.length, 3)
    Assert.equal(options!.milestones[0].status, "done")
    Assert.equal(options!.milestones[2].status, "planned")
}

export function testScreenshotWallParsesUrls(): void {
    const options = BillboardScreenshotWallOptions.fromJSON(parseElement(`{"id": "wall", "component": "ScreenshotWall", "urls": ["https://example.com/a.png", "https://example.com/b.png"], "itemWidth": 300, "itemHeight": 400}`))
    Assert.isDefined(options)
    Assert.equal(options!.urls.length, 2)
    Assert.equal(options!.itemWidth, 300)
}

export function testFigureColumnsParsesColumns(): void {
    const options = BillboardFigureColumnsOptions.fromJSON(parseElement(`{"id": "fc", "component": "FigureColumns", "figure": "https://example.com/evolution.png", "bandHeight": 420, "columns": [
        {"chip": "v1", "title": "2023", "lines": ["kernels"]},
        {"title": "2024", "lines": ["agents"]}
    ]}`))
    Assert.isDefined(options)
    Assert.equal(options!.columns.length, 2)
    Assert.equal(options!.columns[0].chip, "v1")
    Assert.equal(options!.columns[1].chip, "")
}

export function testTakeawayParsesLeadAndLines(): void {
    const options = BillboardTakeawayOptions.fromJSON(parseElement(`{"id": "tk", "component": "Takeaway", "lead": "1. Ready-to-use out of the box", "lines": ["zero setup", "no config"]}`))
    Assert.isDefined(options)
    Assert.equal(options!.lead, "1. Ready-to-use out of the box")
    Assert.equal(options!.lines.length, 2)
}

export function testNumberedPointsParsesPointsAndColumns(): void {
    const options = BillboardNumberedPointsOptions.fromJSON(parseElement(`{"id": "np", "component": "NumberedPoints", "points": [
        {"title": "Faster builds", "body": "2x"},
        {"title": "Fewer warnings"}
    ], "columns": 2}`))
    Assert.isDefined(options)
    Assert.equal(options!.points.length, 2)
    Assert.equal(options!.points[1].body, "")
    Assert.equal(options!.columns, 2)
}

export function testBackgroundParsesImageKind(): void {
    const options = BillboardBackgroundOptions.fromJSON(parseElement(`{"id": "bg", "component": "Background", "background": "image", "image": "https://example.com/cover.png", "imageFit": "cover", "children": ["col"]}`))
    Assert.isDefined(options)
    Assert.equal(options!.background, "image")
    Assert.equal(options!.image, "https://example.com/cover.png")
    Assert.equal(options!.imageFit, "cover")
}

export function testSceneParsesPresetAndSpec(): void {
    const compact = BillboardSceneOptions.fromJSON(parseElement(`{"id": "sc1", "component": "Scene", "preset": "turntable", "model": "Fox.glb", "material": "gold", "autoRotate": false, "width": 1280, "height": 720}`))
    Assert.isDefined(compact)
    Assert.equal(compact!.preset as string, "turntable")
    Assert.equal(compact!.model as string, "Fox.glb")
    Assert.equal(compact!.material as string, "gold")
    Assert.isFalse(compact!.autoRotate)
    Assert.equal(compact!.width, 1280)
    Assert.equal(compact!.height, 720)
    const exact = BillboardSceneOptions.fromJSON(parseElement(`{"id": "sc2", "component": "Scene", "spec": {"nodes": [{"id": "a"}]}}`))
    Assert.isDefined(exact)
    Assert.isDefined(exact!.spec)
}

export function testSceneDslExtensions(): void {
    // Euler rotation in degrees parses to the expected quaternion (yaw 90°).
    const spec = parseSceneSpecElement(parseElement(`{"nodes": [{"id": "a", "rotationDegrees": [0, 90, 0], "material": "copper"}]}`))
    Assert.equal(spec.nodes.length, 1)
    const node = spec.nodes[0]
    Assert.isDefined(node.material)
    Assert.isTrue(Math.abs(node.rotation.y.toDouble() - 0.7071) < 0.001)
    Assert.isTrue(node.material!.roughness.toDouble() > 0.3)

    // Named material palette: known name returns a material, unknown is undefined.
    const gold = materialFromName("gold")
    Assert.isDefined(gold)
    Assert.equal(gold!.metallic.toDouble(), 0.0)
    Assert.isTrue(materialFromName("unknown") === undefined)

    // Preset expansion: hero + three-point light rig + turntable motion.
    const presetOptions = new ScenePresetOptions()
    presetOptions.preset = ScenePreset.TURNTABLE
    presetOptions.model = "Fox.glb"
    const expanded = expandScenePreset(presetOptions)
    Assert.equal(expanded.nodes.length, 1)
    Assert.equal(expanded.nodes[0].model as string, "Fox.glb")
    Assert.equal(expanded.lights.length, 3)
    Assert.equal(expanded.motion.tracks.length, 1)

    Assert.equal(parseScenePreset("orbit"), ScenePreset.ORBIT)
    Assert.isTrue(parseScenePreset("bogus") === undefined)
}

export function testSceneClampsDimensions(): void {
    const oversized = BillboardSceneOptions.fromJSON(parseElement(`{"id": "sc3", "component": "Scene", "preset": "turntable", "width": 999999, "height": -5}`))
    Assert.isDefined(oversized)
    Assert.equal(oversized!.width, 4096)
    Assert.equal(oversized!.height, 540)
}

export function main(): void {
    testKickerParsesText()
    testDisplayTextParsesRoleAndContent()
    testTextParsesDslTextAndVariant()
    testKpiStatParsesValueAndTrend()
    testStatRowParsesInlineStats()
    testPanelParsesTitleAndChildren()
    testContainersParseStringAndNumericSizes()
    testBackgroundParsesKind()
    testChartParsesSeries()
    testFlowsParseStepsQuoteSplit()
    testSignageParsesMarqueeClockRotator()
    testSlideCanvasParsesDesignSize()
    testCalloutParsesContent()
    testTimelineParsesMilestones()
    testScreenshotWallParsesUrls()
    testFigureColumnsParsesColumns()
    testTakeawayParsesLeadAndLines()
    testNumberedPointsParsesPointsAndColumns()
    testBackgroundParsesImageKind()
    testSceneParsesPresetAndSpec()
    testSceneDslExtensions()
    testSceneClampsDimensions()
}
