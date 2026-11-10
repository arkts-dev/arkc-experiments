/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import { Assert, Async } from "@koalaui/harness"
import {
    ApplicationContext,
    Column,
    HeadlessTestStep,
    getHeadlessTestExitCode,
    runHeadlessTest,
} from "arktsx.ui"
import { Mermaid } from "arktsx.diagram"
import { useGoldenFonts } from "./helpers"

const SEQUENCE = `sequenceDiagram
    participant U as User
    participant S as Server
    U->>S: request
    S-->>U: response`

const SEQUENCE_PLAIN = `sequenceDiagram
    participant U as User
    participant S as Server
    U->>S: request`

const DOTTED = `flowchart LR
    A -.-> B`

@memo
function SequenceApp(context: ApplicationContext) {
    Column({}) { Mermaid(SEQUENCE) }
}

@memo
function SequencePlainApp(context: ApplicationContext) {
    Column({}) { Mermaid(SEQUENCE_PLAIN) }
}

@memo
function DottedApp(context: ApplicationContext) {
    Column({}) { Mermaid(DOTTED) }
}

function expectHeadlessPassed(testName: string): void {
    Assert.equal(getHeadlessTestExitCode(), 0, `${testName} headless run failed`)
}

export async function main(): Promise<void> {
    useGoldenFonts()

    await Async.test("dotted edge", async () => {
        await runHeadlessTest(DottedApp, [
            { name: "initial", captureFrame: false },
        ], {
            testName: "diagram-bisect-dotted",
            fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
            frameWidth: 400,
            frameHeight: 300,
        })
        expectHeadlessPassed("diagram-bisect-dotted")
    })

    await Async.test("sequence plain arrow", async () => {
        await runHeadlessTest(SequencePlainApp, [
            { name: "initial", captureFrame: false },
        ], {
            testName: "diagram-bisect-sequenceplain",
            fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
            frameWidth: 400,
            frameHeight: 300,
        })
        expectHeadlessPassed("diagram-bisect-sequenceplain")
    })

    await Async.test("sequence with dotted reply", async () => {
        await runHeadlessTest(SequenceApp, [
            { name: "initial", captureFrame: false },
        ], {
            testName: "diagram-bisect-sequence",
            fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
            frameWidth: 400,
            frameHeight: 300,
        })
        expectHeadlessPassed("diagram-bisect-sequence")
    })
}
