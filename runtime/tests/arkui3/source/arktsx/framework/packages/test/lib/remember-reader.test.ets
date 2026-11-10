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
import { rememberMutableState } from "arkui.incremental.runtime"
import { rememberReader } from "arktsx.ui"
import { StringArrayReader } from "arktsx.io"
import { ApplicationContext, ApplicationControl, Text, Column } from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"

// Module-level mutable state for test component
let collectedItemsCount = 0
let completed = false

@memo
function RememberReaderTestApp(context: ApplicationContext) {
    let collectedItems = rememberMutableState("")

    rememberReader(() => new StringArrayReader(["a", "b", "c"]), (item: string | undefined) => {
        if (item === undefined) {
            completed = true
        } else {
            collectedItems.value += item
            collectedItemsCount++
        }
    })

    Column({}) {
        Text(`Test ${collectedItems.value.length}`)
    }
}

export async function testRememberReader(): Promise<void> {
    await Async.suite("rememberReader", async () => {
        await Async.test("StringArrayReader yields items", async () => {
            const reader = new StringArrayReader(["test1", "test2"])

            const item1 = await reader.read()
            Assert.equal(item1, "test1", "First item should be test1")

            const item2 = await reader.read()
            Assert.equal(item2, "test2", "Second item should be test2")

            const item3 = await reader.read()
            Assert.equal(item3, undefined, "Third read should return undefined")
        })

        await Async.test("rememberReader reads items asynchronously", async () => {
            // Reset module state
            collectedItemsCount = 0
            completed = false

            const steps: HeadlessTestStep[] = [
                {
                    name: "initial",
                    action: undefined,
                    captureFrame: false,
                },

                {
                    name: "wait-for-items",
                    action: (control: ApplicationControl) => {
                        Assert.equal(collectedItemsCount, 3, "Should have collected 3 items")
                    },
                    captureFrame: false,
                }
            ]

            await runHeadlessTest(RememberReaderTestApp, steps, {
                testName: "remember-reader-validation",
                frameWidth: 400,
                frameHeight: 300,
            })

            Assert.equal(collectedItemsCount, 3, "Collected items should match expected")
            Assert.isTrue(completed, "Should have completed (received undefined)")
        })
    })
}
