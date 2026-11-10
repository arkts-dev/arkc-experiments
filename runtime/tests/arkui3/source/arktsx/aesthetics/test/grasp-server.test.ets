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

import { Assert, suite, test } from "@koalaui/harness"
import {
    AestheticProfileId,
    AestheticsGraspServer,
    AssessRequest,
    JudgementReport
} from "arktsx.aesthetics"

function pollState(server: AestheticsGraspServer): string {
    const reply = server.handleMessage(JSON.parseJsonElement('{"kind":"aesthetics_poll"}'))
    const state = reply.tryGetElement("state")
    if (state === undefined || state.jsonType !== jsonx.JsonType.JsonString) {
        return "<missing>"
    }
    return state.asString()
}

export function main(): void {
    suite("Aesthetics grasp server") {
        test("accepts an assess request, reports running, then done with report") {
            let started: AssessRequest | undefined = undefined
            const server = new AestheticsGraspServer((request: AssessRequest): void => {
                started = request
            })
            Assert.equal(pollState(server), "idle")
            const reply = server.handleMessage(JSON.parseJsonElement(
                '{"kind":"aesthetics_assess","profile":"jp","layers":{"l0":true,"l3":false},"intent":"a card list"}'))
            const accepted = reply.tryGetElement("accepted")
            if (accepted === undefined) {
                Assert.fail("accepted missing from assess reply")
            } else {
                Assert.isTrue(accepted.jsonType === jsonx.JsonType.JsonTrue)
            }
            const profile = reply.tryGetElement("profile")
            if (profile === undefined) {
                Assert.fail("profile missing from assess reply")
            } else {
                Assert.equal(profile.asString(), "jp")
            }
            Assert.equal(pollState(server), "running")
            Assert.isTrue(started !== undefined)
            Assert.equal(started!.profile, AestheticProfileId.JP)
            Assert.isTrue(started!.runL0)
            Assert.isTrue(started!.runL1)
            Assert.isTrue(started!.runL3 === false)

            // Complete with a minimal report — the state machine does not
            // care where it came from.
            const axes = new Map<string, double>()
            axes.set("alignment", 1.0)
            const layers = new Map<string, string>()
            layers.set("l0", "ran")
            const report = new JudgementReport(
                "grasp-test", "US — bold hierarchy", axes, [], [], "", 0, -1.0, -1.0, -1.0, [], 1.0, layers)
            server.completeRun(report)
            Assert.equal(pollState(server), "done")
            const done = server.handleMessage(JSON.parseJsonElement('{"kind":"aesthetics_poll"}'))
            Assert.isTrue(done.tryGetElement("report") !== undefined)
            Assert.isTrue(done.tryGetElement("repairPrompt") !== undefined)
        }
        test("second assess while running is rejected; unknown kinds error") {
            const server = new AestheticsGraspServer((_request: AssessRequest): void => {})
            const first = server.handleMessage(JSON.parseJsonElement('{"kind":"aesthetics_assess"}'))
            Assert.isTrue(first.tryGetElement("accepted") !== undefined)
            const second = server.handleMessage(JSON.parseJsonElement('{"kind":"aesthetics_assess"}'))
            const accepted = second.tryGetElement("accepted")
            if (accepted === undefined) {
                Assert.fail("accepted missing from second assess reply")
            } else {
                Assert.isTrue(accepted.jsonType === jsonx.JsonType.JsonFalse)
            }
            Assert.isTrue(second.tryGetElement("error") !== undefined)
            const unknown = server.handleMessage(JSON.parseJsonElement('{"kind":"aesthetics_nonsense"}'))
            Assert.isTrue(unknown.tryGetElement("error") !== undefined)
        }
        test("failed runs surface the crash message") {
            const server = new AestheticsGraspServer((_request: AssessRequest): void => {})
            server.handleMessage(JSON.parseJsonElement('{"kind":"aesthetics_assess"}'))
            server.failRun("capture exploded")
            Assert.equal(pollState(server), "failed")
            const failed = server.handleMessage(JSON.parseJsonElement('{"kind":"aesthetics_poll"}'))
            const error = failed.tryGetElement("error")
            if (error === undefined) {
                Assert.fail("error missing from failed poll reply")
            } else {
                Assert.equal(error.asString(), "capture exploded")
            }
        }
    }
}
