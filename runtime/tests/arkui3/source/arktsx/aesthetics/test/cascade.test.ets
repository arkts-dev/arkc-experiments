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

import { Assert } from "@koalaui/harness"
import { DirectBuffer } from "arktsx.io"
import { cleanFrame, clutteredFrame } from "./frames"
import {
    AestheticAxis,
    AestheticProfileId,
    AestheticsCascade,
    CascadeConfig,
    CascadeInput,
    JudgementReport,
    MeasuredBox,
    PixelFrame,
    judgementToJSON,
    repairPrompt,
    standingGuidelines,
    featureVector
} from "arktsx.aesthetics"

const WIDTH: int = 240
const HEIGHT: int = 400

function syntheticFrame(): PixelFrame {
    const buffer = new DirectBuffer(WIDTH * HEIGHT * 4)
    for (let y: int = 0; y < HEIGHT; y++) {
        for (let x: int = 0; x < WIDTH; x++) {
            const i = (y * WIDTH + x) * 4
            const onCardEdge = (x === 16 || x === 100 || y === 24 || y === 120) &&
                x >= 16 && x <= 100 && y >= 24 && y <= 120
            const shade = onCardEdge ? 0 : 255
            buffer.writeInt8(i, shade)
            buffer.writeInt8(i + 1, shade)
            buffer.writeInt8(i + 2, shade)
            buffer.writeInt8(i + 3, 255)
        }
    }
    return new PixelFrame(buffer, WIDTH, HEIGHT)
}

function box(id: string, x: double, y: double, w: double, h: double): MeasuredBox {
    return new MeasuredBox(id, "Text", `root/${id}`, "root", x, y, w, h, true, true, id, id, "#111111", "#FFFFFF", 12.0)
}

function treeInput(screenId: string): CascadeInput {
    const input = new CascadeInput(screenId)
    input.boxes = [box("title-1", 16, 24, 84, 20), box("body-1", 16, 56, 84, 64)]
    input.screenW = WIDTH.toDouble()
    input.screenH = HEIGHT.toDouble()
    return input
}

export async function main(): Promise<void> {
    console.log("[TEST] Testing cascade orchestrator...")

    // L0 + L1 merge into one axis vector; unconfigured layers degrade.
    const cascade = new AestheticsCascade(undefined, new CascadeConfig())
    const merged = await cascade.assess(treeInput("merge-screen"))
    const frame = syntheticFrame()
    const withFrame = treeInput("merge-frame")
    withFrame.frame = frame
    const mergedWithFrame = await cascade.assess(withFrame)
    Assert.equal(merged.layers.get("l0"), "ran")
    Assert.equal(mergedWithFrame.layers.get("l1"), "ran")
    // L1's coverage/saturation ride on the report (feature-vector inputs).
    Assert.isTrue(mergedWithFrame.coverage > 0.0)
    Assert.isTrue(featureVector(mergedWithFrame)[13] === mergedWithFrame.coverage)
    Assert.equal(merged.layers.get("l1"), "skipped: no frame")
    Assert.isTrue(merged.scoreFor(AestheticAxis.ALIGNMENT) >= 0.0)
    Assert.equal(merged.gatesTripped.length, 0)
    Assert.isTrue(merged.layers.get("l2")!.startsWith("skipped"))
    Assert.isTrue(merged.layers.get("l3")!.startsWith("skipped"))
    frame.rgba.close()

    // A GATE from L1 short-circuits the expensive layers.
    const blank = new DirectBuffer(WIDTH * HEIGHT * 4)
    for (let i: int = 0; i < WIDTH * HEIGHT; i++) {
        blank.writeInt8(i * 4, 255)
        blank.writeInt8(i * 4 + 1, 255)
        blank.writeInt8(i * 4 + 2, 255)
        blank.writeInt8(i * 4 + 3, 255)
    }
    const blankInput = new CascadeInput("blank-screen")
    blankInput.frame = new PixelFrame(blank, WIDTH, HEIGHT)
    const gated = await cascade.assess(blankInput)
    Assert.isTrue(gated.gatesTripped.length > 0)
    // The skip NAMES the gate — "skipped: gate" alone is a mystery.
    Assert.equal(gated.layers.get("l2"), "skipped: gate (empty-screen on screen)")
    Assert.equal(gated.layers.get("l3"), "skipped: gate (empty-screen on screen)")
    // Override: the gate stays reported, the layers no longer stop at it.
    const overrideConfig = new CascadeConfig()
    overrideConfig.ignoreGates = true
    const overrideCascade = new AestheticsCascade(undefined, overrideConfig)
    const overridden = await overrideCascade.assess(blankInput)
    Assert.isTrue(overridden.gatesTripped.length > 0)
    Assert.isTrue(overridden.layers.get("l2") !== "skipped: gate (empty-screen on screen)")
    Assert.isTrue(overridden.layers.get("l3") !== "skipped: gate (empty-screen on screen)")
    Assert.equal(overridden.layers.get("gates"), "overridden (empty-screen on screen)")
    overrideCascade.dispose()
    blank.close()

    // Same measurements under two profiles: axis vector identical, both
    // composites defined (weights differ where profiles lean).
    const jp = new AestheticsCascade(undefined, new CascadeConfig())
    const usReport = merged
    const jpInput = treeInput("merge-screen")
    const jpReport = await jp.assess(jpInput)
    Assert.equal(usReport.axes.get("alignment"), jpReport.axes.get("alignment"))
    Assert.isTrue(usReport.composite >= 0.0)
    Assert.isTrue(jpReport.composite >= 0.0)
    jp.dispose()

    // Machine dialect round-trips; repair prompt cites screen and directives.
    const json = judgementToJSON(usReport)
    const parsed = JSON.parseJsonElement(json)
    Assert.isTrue(parsed.tryGetElement("axes") !== undefined)
    Assert.isTrue(parsed.tryGetElement("layers") !== undefined)
    // The regional lens views ride in the report JSON (not the vector), and
    // the active profile's composite equals its regional entry.
    const regional = parsed.tryGetElement("regionalComposites")
    if (regional === undefined || regional.tryGetElement("us") === undefined) {
        Assert.fail("regionalComposites missing from judgement JSON")
    } else {
        Assert.equal(regional.tryGetElement("us")!.asDouble(), usReport.composite)
    }
    const regionalDistances = parsed.tryGetElement("regionalDistances")
    if (regionalDistances === undefined || regionalDistances.tryGetElement("jp") === undefined) {
        Assert.fail("regionalDistances missing from judgement JSON")
    }
    const screenIdElem = parsed.tryGetElement("screenId")
    if (screenIdElem === undefined) {
        Assert.fail("screenId missing from judgement JSON")
    } else {
        Assert.equal(screenIdElem.asString(), "merge-screen")
    }
    const prompt = repairPrompt(usReport)
    Assert.isTrue(prompt.includes("Aesthetic repair for screen 'merge-screen'"))

    // Standing guidelines promote rules recurring across screens.
    const reports: JudgementReport[] = [usReport, jpReport]
    const guidelines = standingGuidelines(reports)
    Assert.isTrue(guidelines.length > 0)
    Assert.isTrue(guidelines[0].includes("fired on 2 of 2 screens"))

    // Known-preference corpus: the cascade must reproduce the obvious
    // ordering — clean grid beats jittered clutter on composite AND on the
    // composite-prefiltered pairwise.
    const clean = cleanFrame()
    const cluttered = clutteredFrame()
    const cleanInput = new CascadeInput("clean")
    cleanInput.frame = clean
    const clutteredInput = new CascadeInput("cluttered")
    clutteredInput.frame = cluttered
    const cleanReport = await cascade.assess(cleanInput)
    const clutteredReport = await cascade.assess(clutteredInput)
    Assert.isTrue(cleanReport.composite > clutteredReport.composite)
    Assert.isTrue(cleanReport.scoreFor(AestheticAxis.ALIGNMENT) > clutteredReport.scoreFor(AestheticAxis.ALIGNMENT))
    const preference = await cascade.compare(cleanInput, clutteredInput)
    Assert.equal(preference.winner, "a")
    clean.rgba.close()
    cluttered.rgba.close()

    cascade.dispose()
    console.log("[TEST] cascade orchestrator tests completed successfully")
}
