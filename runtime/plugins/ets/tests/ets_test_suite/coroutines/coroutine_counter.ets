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

import { Coroutine } from "arkruntime";
import { CoroutineExtras } from "arkruntime/debug";

async function suspend(event: Promise<int>): Promise<int> {
    return await event;
}

function testCoroCount(): void {
    const event = new PromiseWithResolvers<int>();
    const pending = new Array<Promise<int>>();
    const initial = CoroutineExtras.getCoroutineCount();
    for (let i = 0; i < 100; ++i) {
        pending.push(suspend(event.promise));
    }
    arktest.assertEQ(CoroutineExtras.getCoroutineCount(), initial + pending.length);
    event.resolve(1);
    Coroutine.Schedule();
    arktest.assertEQ(CoroutineExtras.getCoroutineCount(), initial);
    for (const result of pending) {
        // @SuppressWarnings("await-sync")
        arktest.assertEQ(result.awaitSync(), 1);
    }
}

function main(): int {
    const suite = new arktest.ArkTestsuite("CoroCount");
    suite.addTest("testCoroCount", testCoroCount);
    return suite.run();
}
