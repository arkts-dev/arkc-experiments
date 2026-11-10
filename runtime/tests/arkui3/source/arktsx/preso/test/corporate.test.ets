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
import { rememberMutableState } from "arkui.incremental.runtime"
import {
    ApplicationContext,
    Color,
    Column,
    Row,
    SizePolicy,
    runHeadlessTest,
    getHeadlessTestExitCode,
    HeadlessTestOptions,
    HeadlessTestStep,
} from "arktsx.ui"
import { Assert, suite, test } from "@koalaui/harness"
import {
    DenseTable,
    DENSE_HUAWEI_THEME,
    FigureColumns,
    LegendRow,
    milestoneStatusToString,
    milestonesFromData,
    MilestoneStatus,
    NodeTile,
    NumberedPoints,
    parseMilestoneStatus,
    SlideCursor,
    ProvidePresoCursor,
    ProvidePresoSlideIndex,
    ProvideSlideTheme,
    registerHuaweiFonts,
    ReportSlide,
    ScreenshotWall,
    StatChip,
    Takeaway,
    TimelineSlide,
    TransformSlide,
} from "../lib/index"

// Corporate-report scaffolds (StatChip, ReportSlide, TimelineSlide,
// NumberedPoints, TransformSlide): the wire grammar is unit-tested, and each
// scaffold renders in its own headless app at the full design space in the
// dense Huawei theme — asserted via PNG + semantics goldens, like slides.test.

const FULLY_REVEALED_CURSOR = 99

@memo
function ReportBody(): void {
    NumberedPoints([
        { title: "Insufficient testing and feedback", body: "Manual cases only, 【no automated】 regression" },
        { title: "Insufficient scenario input", body: "Skills need richer user scenarios" },
    ])
}

@memo
function StatChipApp(context: ApplicationContext): void {
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        StatChip("~10x efficiency improvement")
    }
}

@memo
function ReportSlideApp(context: ApplicationContext): void {
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        ReportSlide(
            "Pilot of controllable migration technology",
            ReportBody,
            "Cangjie AI Coding",
            "02",
            "02",
            Color.rgb(0xDC, 0xE0, 0xD4),
        )
    }
}

@memo
function TimelineApp(context: ApplicationContext): void {
    const cursor = rememberMutableState(new SlideCursor(0, FULLY_REVEALED_CURSOR))
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        ProvidePresoCursor(cursor) {
            ProvidePresoSlideIndex(0) {
                TimelineSlide("Review of the pilot development journey", [
                    { date: "7/24", label: "Requirements goal alignment", status: MilestoneStatus.Done },
                    { date: "7/26", label: "Installation and configuration", status: MilestoneStatus.Done },
                    { date: "8/15", label: "Development and self-verification", status: MilestoneStatus.Current },
                    { date: "9/30", label: "MVP1 requirement development", status: MilestoneStatus.Planned },
                ])
            }
        }
    }
}

@memo
function NumberedPointsApp(context: ApplicationContext): void {
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        NumberedPoints([
            { title: "Low rate of automated testing", body: "All accessibility tests are 【manual cases】" },
            { title: "Insufficient testing and feedback", body: "No multilingual linters allowed" },
            { title: "Insufficient scenario input", body: "Scenarios must be fed into the skill" },
            { title: "Incremental stacking", body: "The module supports 【incremental】 reuse" },
        ])
    }
}

@memo
function TransformApp(context: ApplicationContext): void {
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        TransformSlide(
            "AI migration: Android/iOS to HarmonyOS",
            {
                title: "APP",
                specs: [
                    { label: "Platform", value: "Android/iOS" },
                    { label: "Architecture", value: "Native/RN" },
                    { label: "Language", value: "Java/Kotlin/Swift/OC/TS" },
                ],
                note: "",
            },
            {
                title: "AI Migration Tool",
                specs: [
                    { label: "Intervention", value: "UI alignment, spec calibration" },
                    { label: "Output", value: "Cangjie/ArkTS sources" },
                ],
                note: "【Manual intervention points】 stay reviewable",
            },
            {
                title: "APP",
                specs: [
                    { label: "Platform", value: "HarmonyOS" },
                    { label: "Architecture", value: "Native" },
                    { label: "Language", value: "Cangjie/ArkTS" },
                ],
                note: "",
            },
            "", "", "",
            Color.rgb(0xF2, 0xF2, 0xF2),
            Color.rgb(0x99, 0x99, 0x99),
        )
    }
}


@memo
function TableProbeApp(context: ApplicationContext): void {
    // The reveal cursor, like every other app in this file. `DenseTable` wraps
    // each body row in `RevealFrom`, which reads the player cursor, so without
    // this scope the probe threw `state cursor is not defined` — and the golden
    // it was checked against still held the table from before `RevealFrom`
    // landed, so the test only ever failed on the stack trace's line numbers.
    const cursor = rememberMutableState(new SlideCursor(0, FULLY_REVEALED_CURSOR))
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        ProvidePresoCursor(cursor) {
            ProvidePresoSlideIndex(0) {
                DenseTable("probe", ["A", "B"], [["1", "2"], ["3", "4"]], "", "", 0,
                    Color.rgb(0xDC, 0xDC, 0xDC), Color.rgb(0x00, 0xCD, 0xC8))
            }
        }
    }
}


@memo
function FigureColumnsApp(context: ApplicationContext): void {
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        FigureColumns("demo/cat.jpg", 200, [
            { chip: "~1x", title: "Manual implementation:", lines: ["Hand-written, hand-migrated"] },
            { chip: "3~5x", title: "Prompt-driven:", lines: ["Large model assisted, 【manually controlled】"] },
            { chip: "~10x", title: "Harness & Loop:", lines: ["Controllable migration and generation"] },
        ])
    }
}

@memo
function JourneyKitApp(context: ApplicationContext): void {
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        Column({ contentGap: 12, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            Row({ contentGap: 14, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                Column({ contentGap: 8, width: 200, heightPolicy: SizePolicy.Wrapped }) {
                    Takeaway("1. Ready-to-use out of the box", ["New Requirements", "Existing Projects"])
                    NodeTile("Requirement Description")
                }
                Column({ contentGap: 8, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                    NodeTile("AI Coding")
                }
                Column({ contentGap: 8, width: 200, heightPolicy: SizePolicy.Wrapped }) {
                    Takeaway("2. Full-process visualization", ["Breaking the AI black box"])
                    NodeTile("Signed HAP")
                }
            }
            LegendRow(["Tool", "Skill", "Agent"])
        }
    }
}

@memo
function WallApp(context: ApplicationContext): void {
    ProvideSlideTheme(DENSE_HUAWEI_THEME) {
        ScreenshotWall([
            "demo/cat.jpg",
            "demo/cat.jpg",
            "demo/cat.jpg",
        ], 90, 200)
    }
}


function captureStep(name: string): HeadlessTestStep[] {
    return [
        {
            name: name,
            captureFrame: true,
            captureSemantics: true,
        },
    ]
}

function headlessOptions(testName: string): HeadlessTestOptions {
    return {
        testName: testName,
        frameWidth: 1280,
        frameHeight: 720,
        goldenDir: "test/golden",
        captureSemantics: true,
        fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
    }
}

export function main(): void {
    // The headless runs below render HUAWEI_THEME slides, whose family is
    // "HarmonyOS Sans SC". The harness's fontFiles register a face under the
    // *default* family instead, so the named one has to be registered here —
    // the player and both exporters do the same. Without it the family falls
    // back to the system sans and the goldens miss.
    registerHuaweiFonts()
    suite("preso milestone status grammar", () => {
        test("milestone status round-trips through its wire name", () => {
            const statuses: Array<MilestoneStatus> = [
                MilestoneStatus.Done,
                MilestoneStatus.Current,
                MilestoneStatus.Planned,
            ]
            for (let i: int = 0; i < statuses.length; i++) {
                Assert.equal(parseMilestoneStatus(milestoneStatusToString(statuses[i])), statuses[i])
            }
        })

        test("parseMilestoneStatus throws on an unknown name", () => {
            let threw = false
            try {
                parseMilestoneStatus("shipped")
            } catch (e) {
                threw = true
            }
            Assert.isTrue(threw)
        })

        test("milestonesFromData maps wire milestones and parses statuses", () => {
            const milestones = milestonesFromData([
                { date: "7/24", label: "Kick-off", status: "done" },
                { date: "9/30", label: "MVP1", status: "planned" },
            ])
            Assert.equal(milestones.length, 2)
            Assert.equal(milestones[0].date, "7/24")
            Assert.equal(milestones[0].status, MilestoneStatus.Done)
            Assert.equal(milestones[1].status, MilestoneStatus.Planned)
        })
    })

    runHeadlessTest(FigureColumnsApp, captureStep("figure-columns"), headlessOptions("preso-figure-columns"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-figure-columns headless run failed")
    runHeadlessTest(JourneyKitApp, captureStep("journey-kit"), headlessOptions("preso-journey-kit"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-journey-kit headless run failed")
    runHeadlessTest(WallApp, captureStep("wall"), headlessOptions("preso-wall"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-wall headless run failed")
    runHeadlessTest(TableProbeApp, captureStep("table-probe"), headlessOptions("preso-table-probe"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-table-probe headless run failed")
    runHeadlessTest(StatChipApp, captureStep("statchip"), headlessOptions("preso-statchip"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-statchip headless run failed")
    runHeadlessTest(ReportSlideApp, captureStep("report"), headlessOptions("preso-report"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-report headless run failed")
    runHeadlessTest(TimelineApp, captureStep("timeline"), headlessOptions("preso-timeline"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-timeline headless run failed")
    runHeadlessTest(NumberedPointsApp, captureStep("numbered"), headlessOptions("preso-numbered"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-numbered headless run failed")
    runHeadlessTest(TransformApp, captureStep("transform"), headlessOptions("preso-transform"))
    Assert.equal(getHeadlessTestExitCode(), 0, "preso-transform headless run failed")
}
