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

import { CoroutineExtras } from "arkruntime/debug";

async function main(): Promise<void> {
    const mainId = CoroutineExtras.getWorkerId();
    const visits = new AtomicInt(0);
    const thread = new Thread(() => {
        const id = CoroutineExtras.getWorkerId();
        arktest.assertNE(id, mainId);
        visits.store(1);
        waitForCompletion(async () => {
            const shared = await launch(() => CoroutineExtras.getWorkerId());
            arktest.assertNE(shared, id);
            const owner = await postToMain(() => CoroutineExtras.getWorkerId());
            arktest.assertEQ(owner, mainId);
            arktest.assertEQ(CoroutineExtras.getWorkerId(), id);
            await new Promise<void>(resolve => { setTimeout(() => resolve(undefined), 1); });
            arktest.assertEQ(CoroutineExtras.getWorkerId(), id);
            visits.store(2);
        });
    });
    arktest.expectError(() => { thread.join(); }, new IllegalStateError("Thread has not started"));
    thread.start();
    arktest.expectError(() => thread.start(), new IllegalStateError("Thread already started"));
    const joined = thread.join();
    arktest.assertTrue(joined === thread.join());
    await joined;
    arktest.assertEQ(visits.load(), 2);
    await thread.join();
    arktest.expectError(() => thread.start(), new IllegalStateError("Thread already started"));

    const failure = new Error("thread failed");
    const failing = new Thread((): void => { throw failure; });
    failing.start();
    for (let i = 0; i < 2; ++i) {
        let seen: Throwable | undefined;
        try {
            await failing.join();
        } catch (e) {
            seen = e;
        }
        arktest.assertTrue(seen === failure);
    }

    let self: Thread | undefined;
    const checks = new AtomicInt(0);
    const checkJoin = (): void => {
        arktest.expectError(() => { self!.join(); }, new IllegalStateError("A thread cannot join itself"));
        checks.fetchAdd(1);
    };
    self = new Thread(() => {
        checkJoin();
        setTimeout(checkJoin, 0);
    });
    self.start();
    await self.join();
    arktest.assertEQ(checks.load(), 2);

    const pending: Promise<int> = launch(async () => 23);
    arktest.assertEQ(await pending, 23);
    const nested: Promise<int> = postToMain(() => Promise.resolve(7));
    arktest.assertEQ(await nested, 7);
}
