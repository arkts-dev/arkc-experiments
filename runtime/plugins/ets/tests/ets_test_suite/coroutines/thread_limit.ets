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

import { CoroutineExtras } from "arkruntime/debug";

async function main(): Promise<void> {
    const gate = new PromiseWithResolvers<void>();
    const threads: Thread[] = [];
    const ids = new containers.LinkedBlockingQueue<int>(128);
    let atLimit = false;
    try {
        for (let i = 0; i < 128; i++) {
            const thread = new Thread(() => {
                ids.push(CoroutineExtras.getWorkerId());
                gate.promise.awaitSync();
            });
            thread.start();
            threads.push(thread);
        }
    } catch (e) {
        if (!(e instanceof CoroutinesLimitExceedError)) throw e;
        atLimit = true;
    } finally {
        gate.resolve(undefined);
        for (const thread of threads) await thread.join();
    }
    arktest.assertTrue(atLimit);
    arktest.assertTrue(threads.length >= 3);
    const distinct = new Set<int>();
    for (const thread of threads) distinct.add(ids.pop());
    arktest.assertEQ(distinct.size, threads.length);
    arktest.assertFalse(distinct.has(CoroutineExtras.getWorkerId()));
}
