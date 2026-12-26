/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { Coroutine } from "arkruntime";

const LIMIT = 7000;

function checkLimit(create: () => void): void {
    for (let i = 0; i < LIMIT; i++) {
        create();
    }
    arktest.expectThrow(create, (e: Throwable) => e instanceof CoroutinesLimitExceedError);
    Coroutine.Schedule();
}

async function suspend(): Promise<void> {
    await Promise.resolve(undefined);
}

function asyncLimitTest(): void {
    // A stackless call only needs a job at its first suspension.
    for (let i = 0; i < LIMIT; i++) {
        suspend();
    }
    arktest.expectThrow(() => { suspend().awaitSync(); }, (e: Throwable) => e instanceof CoroutinesLimitExceedError);
    Coroutine.Schedule();
}

function main(): int {
    const suite = new arktest.ArkTestsuite("coroutine_limits");
    suite.addTest("asyncLimitTest", asyncLimitTest);
    suite.addTest("timerLimitTest", () => checkLimit(() => { setTimeout(() => {}, 0); }));
    suite.addTest("launchLimitTest", () => checkLimit(() => { launch(() => {}); }));
    const settled = Promise.resolve(undefined);
    suite.addTest("promiseLimitTest", () => checkLimit(() => { settled.then(() => {}); }));
    return suite.run();
}
