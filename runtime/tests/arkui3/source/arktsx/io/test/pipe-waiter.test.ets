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

import { Assert, suite, test } from "@koalaui/harness"
import { PipeWaiter, WaitResult } from "arktsx.io"
import { Libc } from "arktsx.libc"

export function main(): void {
    suite("PipeWaiter") {
        test("create returns instance") {
            const waiter = PipeWaiter.create()
            Assert.isTrue(waiter !== undefined, "PipeWaiter.create() should return instance")
            if (waiter) {
                waiter.cleanup()
            }
        }

        test("wait returns TIMEOUT on no data") {
            const waiter = PipeWaiter.create()
            Assert.isTrue(waiter !== undefined, "PipeWaiter.create() should return instance")
            if (waiter) {
                // Wait with 0 timeout (should return immediately, no data)
                const result = waiter.wait(0)
                Assert.isTrue(result === WaitResult.TIMEOUT, "wait(0) should return TIMEOUT")
                waiter.cleanup()
            }
        }

        test("wakeup does not crash") {
            const waiter = PipeWaiter.create()
            Assert.isTrue(waiter !== undefined, "PipeWaiter.create() should return instance")
            if (waiter) {
                // wakeup should not throw
                waiter.wakeup()
                waiter.cleanup()
            }
        }

        test("cleanup can be called multiple times") {
            const waiter = PipeWaiter.create()
            Assert.isTrue(waiter !== undefined, "PipeWaiter.create() should return instance")
            if (waiter) {
                waiter.cleanup()
                waiter.cleanup() // second call should be safe
            }
        }

        test("wait with timeout") {
            const waiter = PipeWaiter.create()
            Assert.isTrue(waiter !== undefined, "PipeWaiter.create() should return instance")
            if (waiter) {
                // Wait for 10ms, should return TIMEOUT (no pipe data)
                const start = Libc.gettimeofday_us()
                const result = waiter.wait(10)
                const end = Libc.gettimeofday_us()
                const elapsedMs = (end - start) / 1000
                Assert.isTrue(result === WaitResult.TIMEOUT, "wait(10) should return TIMEOUT")
                Assert.isTrue(elapsedMs >= 5, `Should wait at least 5ms, waited ${elapsedMs}ms`)
                waiter.cleanup()
            }
        }
    }
}
