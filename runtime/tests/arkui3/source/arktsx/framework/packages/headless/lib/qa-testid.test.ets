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
import {
    ApplicationContext,
    ApplicationControl,
    Button,
    Column,
    Text,
    UseTestId,
    indents,
} from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"
import { Assert } from "@koalaui/harness"

/**
 * End-to-end coverage for UseTestId: the id must survive all the way into
 * the screen semantics dump (schema v1), and be usable to drive the UI —
 * the click step resolves the button's bounds from the dump itself.
 */
@memo
function QaTestIdApp(context: ApplicationContext) {
    const count = rememberMutableState(0)

    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        contentGap: 8,
        padding: indents(20, 20),
    }) {
        Text(`Count: ${count.value}`, undefined, () => {
            UseTestId("counter-label")
        })
        Button({ text: "Inc", onClick: () => { count.value = count.value + 1 } }, () => {
            UseTestId("inc-button")
        })
        Text("no id here")
    }
}

function findNodeByTestId(el: jsonx.JsonElement, testId: string): jsonx.JsonElement | undefined {
    const tid = el.tryGetElement("testId")
    if (tid !== undefined && tid.asString() === testId) {
        return el
    }
    const children = el.tryGetElement("children")
    if (children !== undefined && children.jsonType === jsonx.JsonType.JsonArray) {
        const arr = children.asArray()
        for (let i = 0; i < arr.length; i++) {
            const found = findNodeByTestId(arr[i], testId)
            if (found !== undefined) {
                return found
            }
        }
    }
    return undefined
}

function requireDump(control: ApplicationControl): jsonx.JsonElement {
    const dump = control.getScreenSemantics()
    Assert.isTrue(dump !== undefined, "screen semantics dump should be available")
    return JSON.parseJsonElement(dump!)
}

function assertDumpNode(control: ApplicationControl, testId: string, expectedText: string): void {
    const root = requireDump(control)
    const version = root.tryGetElement("schemaVersion")
    Assert.isTrue(version !== undefined, "dump root should carry schemaVersion")
    const node = findNodeByTestId(root, testId)
    Assert.isTrue(node !== undefined, `dump should contain a node with testId '${testId}'`)
    if (node !== undefined) {
        // @SuppressWarnings("redundant-non-null-assertion")
        const textElem = node!.tryGetElement("text")
        Assert.isTrue(textElem !== undefined, `node '${testId}' should carry text`)
        if (textElem !== undefined) {
            // @SuppressWarnings("redundant-non-null-assertion")
            Assert.equal(textElem!.asString(), expectedText, `node '${testId}' text`)
        }
    }
}

export function testQaTestId(): void {
    // Actions run before their step's frame is rendered, and reading the
    // semantics dump requires a rendered (validated) memo tree — so every
    // assertion step follows a capture step that guarantees a frame.
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
        {
            name: "assert-and-click",
            action: (control: ApplicationControl) => {
                assertDumpNode(control, "counter-label", "Count: 0")
                assertDumpNode(control, "inc-button", "Inc")
                // Resolve the button's center from the dump — the qa module's
                // core interaction pattern, before qa itself exists.
                const node = findNodeByTestId(requireDump(control), "inc-button")
                Assert.isTrue(node !== undefined, "inc-button should be in the dump")
                if (node !== undefined) {
                    // @SuppressWarnings("redundant-non-null-assertion")
                    const bounds = node!.tryGetElement("bounds")
                    Assert.isTrue(bounds !== undefined, "inc-button should carry bounds")
                    if (bounds !== undefined) {
                        // @SuppressWarnings("redundant-non-null-assertion")
                        const x = Double.toInt(bounds!.tryGetElement("x")!.asDouble())
                        // @SuppressWarnings("redundant-non-null-assertion")
                        const y = Double.toInt(bounds!.tryGetElement("y")!.asDouble())
                        // @SuppressWarnings("redundant-non-null-assertion")
                        const w = Double.toInt(bounds!.tryGetElement("width")!.asDouble())
                        // @SuppressWarnings("redundant-non-null-assertion")
                        const h = Double.toInt(bounds!.tryGetElement("height")!.asDouble())
                        control.injectClick(x + w / 2, y + h / 2)
                    }
                }
            },
        },
        {
            name: "after-click",
            action: undefined,
        },
        {
            name: "assert-after-click",
            action: (control: ApplicationControl) => {
                assertDumpNode(control, "counter-label", "Count: 1")
            },
        },
    ]
    runHeadlessTest(QaTestIdApp, steps, {
        testName: "qa-testid",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 300,
        frameHeight: 200,
        captureSemantics: true,
    })
}
