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

import { Assert, Async, suite, test } from "@koalaui/harness"
import { Libc } from "arktsx.libc"
import {
    DumpHandle,
    QA_VERSION,
    byRole,
    byTestId,
    byText,
    nodeRef,
    parseJson,
    qaCliMain,
    tryParseJson,
    readBool,
    readInt,
    readString,
    optString,
    jsonOf,
} from "arktsx.qa"
import { registerQaTestApps } from "./apps"

const FIXTURE: string = `{
  "id": "n_1",
  "type": "Component",
  "visible": false,
  "clickable": false,
  "focusable": false,
  "bounds": { "x": 0, "y": 0, "width": 0, "height": 0 },
  "schemaVersion": 1,
  "children": [
    {
      "id": "n_2",
      "type": "button",
      "visible": true,
      "clickable": true,
      "focusable": true,
      "bounds": { "x": 10, "y": 10, "width": 100, "height": 50 },
      "text": "Inc",
      "testId": "inc-button"
    },
    {
      "id": "n_3",
      "type": "text",
      "visible": true,
      "clickable": false,
      "focusable": false,
      "bounds": { "x": 10, "y": 70, "width": 80, "height": 20 },
      "text": "Count: 0",
      "testId": "counter-label"
    }
  ]
}`

interface WireSample {
    kind: string
    value: string
}

function throws(fn: () => void): boolean {
    try {
        fn()
        return false
    } catch (_) {
        return true
    }
}

function testSkeleton(): void {
    suite("qa package", () => {
        test("package is wired into the workspace", () => {
            Assert.isTrue(QA_VERSION.length > 0)
        })
    })
}

export async function main(): Promise<void> {
    // First entry in discovery order. Loading the Libc native module registers
    // it as InteropNativeModule; later suites build DirectBuffers before any
    // Libc call, and without this the runtime tries to load the nonexistent
    // libInteropNativeModule.so.
    Libc.initCrashHandlers()
    registerQaTestApps()
    // QA_MODE=spec runs a spec and exits on its own; anything else falls
    // through to the regular test suites below.
    if (qaCliMain()) {
        return
    }
    testSkeleton()
    await Async.suite("qa dump handle", async () => {
        await Async.test("parse, query and count over a schema-v1 dump", async () => {
            const dump = DumpHandle.parse(FIXTURE)
            Assert.equal(dump.nodeCount(), 3)
            Assert.equal(dump.count(byTestId("inc-button")), 1)
            Assert.equal(dump.count(byRole("button")), 1)
            Assert.equal(dump.count(byText("Count")), 1)

            const button = dump.first(byTestId("inc-button"))
            Assert.isTrue(button !== undefined)
            if (button !== undefined) {
                Assert.equal(button!.text, "Inc")
                Assert.isTrue(button!.clickable)
            }
            Assert.isTrue(dump.first(byTestId("nope")) === undefined)
        })

        await Async.test("dumps without a supported schema version are refused", async () => {
            Assert.isTrue(throws(() => { DumpHandle.parse(`{"id":"n_1","type":"Component"}`) }),
                "dump without schemaVersion must be refused")
            Assert.isTrue(throws(() => { DumpHandle.parse(FIXTURE.replace(`"schemaVersion": 1`, `"schemaVersion": 99`)) }),
                "future schema version must be refused")
        })

        await Async.test("nodeRef fingerprints a node without unstable ids", async () => {
            const dump = DumpHandle.parse(FIXTURE)
            const button = dump.first(byTestId("inc-button"))!
            Assert.equal(nodeRef(button), "inc-button|button|Inc|10,10,100,50")
        })

        await Async.test("jsonx helpers follow the member-name rules", async () => {
            const el = parseJson(`{"s":"x","i":7,"b":true,"missing":"nope"}`)
            Assert.equal(readString(el, "s"), "x")
            Assert.equal(readString(el, "absent"), "")
            Assert.isTrue(optString(el, "absent") === undefined)
            Assert.equal(readInt(el, "i"), 7)
            Assert.equal(readInt(el, "absent"), 0)
            Assert.isTrue(readBool(el, "b"))
            Assert.isTrue(!readBool(el, "absent"))

            const malformed = tryParseJson(`{"unterminated`)
            Assert.isTrue(malformed === undefined, "malformed JSON parses to undefined")

            const sample: WireSample = { kind: "testId", value: "k" }
            const asJson = jsonOf(sample)
            Assert.equal(readString(asJson, "kind"), "testId")
        })
    })
}
