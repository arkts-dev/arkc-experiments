/**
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

async function checkWorker(id: int): Promise<void> {
    arktest.assertEQ(CoroutineExtras.getWorkerId(), id);
    const timer = new PromiseWithResolvers<int>();
    setTimeout(() => timer.resolve(CoroutineExtras.getWorkerId()), 0);
    Coroutine.Schedule();
    arktest.assertEQ(CoroutineExtras.getWorkerId(), id);
    arktest.assertEQ(await timer.promise, id);
    arktest.assertEQ(CoroutineExtras.getWorkerId(), id);
}

async function main(): Promise<void> {
    // A stackless continuation must resume on the worker that owns its local references.
    const start = (): Thread => {
        const thread = new Thread(() => {
            const id = CoroutineExtras.getWorkerId();
            arktest.assertFalse(CoroutineExtras.isMainWorker());
            waitForCompletion(() => checkWorker(id));
        });
        thread.start();
        return thread;
    };
    const first = start();
    const second = start();
    await first.join();
    await second.join();
    await launch(() => checkWorker(CoroutineExtras.getWorkerId()));
}
