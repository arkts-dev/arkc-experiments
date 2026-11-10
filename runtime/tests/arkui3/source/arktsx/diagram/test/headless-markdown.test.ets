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
import { remember, RepeatByArray } from 'arkui.incremental.runtime'
import { Assert, Async } from "@koalaui/harness"
import {
    ApplicationContext,
    ApplicationControl,
    Column,
    HeadlessTestStep,
    getHeadlessTestExitCode,
    runHeadlessTest,
    ScrollableColumn,
    SizePolicy,
    Text,
} from "arktsx.ui"
import { readFileSync } from "arktsx.io"
import { Mermaid, extractMermaidBlocks } from "arktsx.diagram"
import { useGoldenFonts } from "./helpers"

// Mirrors the demo's Markdown tab: read a .md file, extract every ```mermaid
// block, render each. Reproduces the tab-switch crash path headlessly.
@memo
function MarkdownTabApp(context: ApplicationContext) {
    const markdown = remember(() => readMarkdown("demo/sample.md"))
    ScrollableColumn({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        if (markdown.length === 0) {
            Text("No markdown found")
        } else {
            const blocks = remember(() => extractMermaidBlocks(markdown))
            if (blocks.length === 0) {
                Text("No mermaid blocks found")
            } else {
                RepeatByArray(blocks,
                    (block: string, index: int) => index,
                    (block: string, index: int) => {
                        Mermaid(block)
                    })
            }
        }
    }
}

@memo
function SingleDiagramApp(context: ApplicationContext) {
    Column({}) {
        Mermaid("flowchart LR\nA[Foo] --> B[Bar]")
    }
}

function readMarkdown(path: string): string {
    try {
        return readFileSync(path).toString()
    } catch (e) {
        console.log("[headless] failed to read " + path + ": " + e)
        return ""
    }
}

export async function main(): Promise<void> {
    useGoldenFonts()

    await Async.test("single diagram renders a frame", async () => {
        const steps: HeadlessTestStep[] = [
            { name: "initial", captureFrame: true },
        ]
        await runHeadlessTest(SingleDiagramApp, steps, {
            testName: "diagram-single",
            fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
            frameWidth: 400,
            frameHeight: 300,
        })
        // runHeadlessTest records golden/app failures in a global exit code
        // instead of throwing; surface them as this test's result.
        Assert.equal(getHeadlessTestExitCode(), 0, "diagram-single headless run failed")
    })

    await Async.test("markdown tab renders all blocks", async () => {
        const steps: HeadlessTestStep[] = [
            { name: "initial", captureFrame: true },
        ]
        await runHeadlessTest(MarkdownTabApp, steps, {
            testName: "diagram-markdown",
            fontFiles: ["../framework/resources/fonts/HarmonyOS_Sans.ttf"],
            frameWidth: 1024,
            frameHeight: 768,
        })
        Assert.equal(getHeadlessTestExitCode(), 0, "diagram-markdown headless run failed")
    })
}
