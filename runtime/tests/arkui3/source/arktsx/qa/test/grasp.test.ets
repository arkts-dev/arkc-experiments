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

import { Assert, Async } from "@koalaui/harness"
import { QaSpec, QaSpecServer, SpecResult } from "arktsx.qa"

const RUN_MESSAGE: string = `{"kind":"qa_run_spec","spec":{"name":"g",` +
    `"setup":{"kind":"ets-app","app":"x"},` +
    `"steps":[{"expect":"toBeVisible","selector":{"kind":"testId","value":"t"}}]}}`

const POLL_MESSAGE: string = `{"kind":"qa_poll"}`

function passingResult(name: string): SpecResult {
    return { specName: name, passed: true, steps: [], framesTotal: 0, waits: [] }
}

export async function main(): Promise<void> {
    await Async.suite("qa grasp server", async () => {
        await Async.test("run/poll state machine over messages", async () => {
            const started: QaSpec[] = []
            const server = new QaSpecServer((spec: QaSpec): void => {
                started.push(spec)
            })

            // idle before any run
            const idle = server.handleMessage(JSON.parseJsonElement(POLL_MESSAGE))
            Assert.equal(idle.tryGetElement("state")!.asString(), "idle")

            // a valid spec is accepted at once and handed to the starter
            const accepted = server.handleMessage(JSON.parseJsonElement(RUN_MESSAGE))
            Assert.isTrue(accepted.tryGetElement("accepted")!.asBoolean())
            Assert.equal(accepted.tryGetElement("specName")!.asString(), "g")
            Assert.equal(started.length, 1)
            Assert.equal(started[0].name, "g")

            // while running: polls say running, a second run is rejected
            const running = server.handleMessage(JSON.parseJsonElement(POLL_MESSAGE))
            Assert.equal(running.tryGetElement("state")!.asString(), "running")
            const dup = server.handleMessage(JSON.parseJsonElement(RUN_MESSAGE))
            Assert.isFalse(dup.tryGetElement("accepted")!.asBoolean(),
                "a second run while one is in flight must be rejected")

            // completion flips polls to done and carries the SpecResult JSON
            server.completeRun(passingResult("g"))
            const done = server.handleMessage(JSON.parseJsonElement(POLL_MESSAGE))
            Assert.equal(done.tryGetElement("state")!.asString(), "done")
            const resultElem = done.tryGetElement("result")
            Assert.isTrue(resultElem !== undefined, "poll must carry the result")
            Assert.isTrue(resultElem!.tryGetElement("passed")!.asBoolean())

            // after completion a fresh run is accepted again; a crashing
            // run surfaces as failed with the crash message
            const again = server.handleMessage(JSON.parseJsonElement(RUN_MESSAGE))
            Assert.isTrue(again.tryGetElement("accepted")!.asBoolean())
            server.failRun("boom")
            const failed = server.handleMessage(JSON.parseJsonElement(POLL_MESSAGE))
            Assert.equal(failed.tryGetElement("state")!.asString(), "failed")
            Assert.equal(failed.tryGetElement("error")!.asString(), "boom")
        })

        await Async.test("malformed messages are error replies, never throws", async () => {
            const server = new QaSpecServer((spec: QaSpec): void => {
            })
            const notObject = server.handleMessage(JSON.parseJsonElement(`"hi"`))
            Assert.isTrue(notObject.tryGetElement("error") !== undefined)

            const noKind = server.handleMessage(JSON.parseJsonElement(`{}`))
            Assert.isTrue(noKind.tryGetElement("error") !== undefined)

            const unknown = server.handleMessage(JSON.parseJsonElement(`{"kind":"qa_nope"}`))
            Assert.isTrue(unknown.tryGetElement("error")!.asString().indexOf("qa_nope") >= 0)

            const badSpec = server.handleMessage(JSON.parseJsonElement(`{"kind":"qa_run_spec","spec":{"name":"x"}}`))
            Assert.isTrue(badSpec.tryGetElement("error")!.asString().indexOf("parse failed") >= 0)

            const stop = server.handleMessage(JSON.parseJsonElement(`{"kind":"qa_stop"}`))
            Assert.isFalse(stop.tryGetElement("stopped")!.asBoolean(), "stage 1: no mid-run cancel")
        })
    })
}
