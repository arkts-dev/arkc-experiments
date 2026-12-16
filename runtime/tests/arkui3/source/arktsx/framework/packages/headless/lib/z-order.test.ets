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
import {
    ApplicationContext,
    ApplicationControl,
    Color,
    Component,
    Container,
    SizePolicy,
    Text,
    UseTestId,
} from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"
import { Assert } from "@koalaui/harness"

/**
 * Two overlapping, clickable boxes whose z-order (zOrder alias) decides which
 * one paints on top and receives a click at their shared overlap region. The
 * bottom box only is reachable outside that region, proving the ordering is
 * a real sort rather than "everything routes to one box".
 */
@memo
function ZOrderTestApp(context: ApplicationContext) {
    const lastClick = rememberMutableState<string>("none")

    Component({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
        Container({
            x: 20,
            y: 20,
            width: 120,
            height: 120,
            backgroundColor: Color.Red,
            zOrder: 1,
            onClick: () => { lastClick.value = "bottom" },
        }) {
            Text("Bottom", { color: Color.White })
        }
        Container({
            x: 80,
            y: 80,
            width: 120,
            height: 120,
            backgroundColor: Color.Blue,
            zOrder: 2,
            onClick: () => { lastClick.value = "top" },
        }) {
            Text("Top", { color: Color.White })
        }
        Text(`last: ${lastClick.value}`, { x: 20, y: 220, fontSize: 14 }, () => {
            UseTestId("last-click-label")
        })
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

function assertLastClick(control: ApplicationControl, expected: string): void {
    const dump = control.getScreenSemantics()
    Assert.isTrue(dump !== undefined, "screen semantics dump should be available")
    const root = JSON.parseJsonElement(dump!)
    const node = findNodeByTestId(root, "last-click-label")
    Assert.isTrue(node !== undefined, "dump should contain last-click-label")
    if (node !== undefined) {
        // @SuppressWarnings("redundant-non-null-assertion")
        const textElem = node!.tryGetElement("text")
        Assert.isTrue(textElem !== undefined, "last-click-label should carry text")
        if (textElem !== undefined) {
            // @SuppressWarnings("redundant-non-null-assertion")
            Assert.equal(textElem!.asString(), expected, "last-click-label text")
        }
    }
}

export function testZOrder(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
        {
            name: "click-bottom-only",
            action: (control) => {
                control.injectClick(40, 40)
            },
        },
        {
            name: "assert-bottom",
            action: (control) => {
                assertLastClick(control, "last: bottom")
            },
        },
        {
            name: "click-overlap",
            action: (control) => {
                control.injectClick(110, 110)
            },
        },
        {
            name: "assert-top",
            action: (control) => {
                assertLastClick(control, "last: top")
            },
        },
    ]
    runHeadlessTest(ZOrderTestApp, steps, {
        testName: "z-order",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 260,
        frameHeight: 260,
        captureSemantics: true,
    })
}
