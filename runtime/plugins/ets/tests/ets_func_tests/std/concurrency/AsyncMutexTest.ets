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

async function asyncMutexStressTest() {
    let mutex = new AsyncMutex()
    const tasks_counter = 5;
    const workload = 5;

    let count: int = 0;
    let jobs = Array.create<Promise<Promise<void>> | undefined>(tasks_counter, undefined);
    for (let i = 0; i < tasks_counter; ++i) {
        const id = i.toInt();
        jobs[id] = launch(async () => {
            for (let i = 0; i < workload; ++i) {
                await mutex.lock();
                let temp = count;
                ++count;
                Coroutine.Schedule();
                arktest.assertEQ(temp + 1, count);
                mutex.unlock();
            }
        });
    }
    for (let job of jobs) {
        await job!;
    }
    arktest.assertEQ(count, tasks_counter * workload);
}

async function asyncMutexSimpleUnlockTest() {
    let mutex = new AsyncMutex();
    let err = new Object();
    arktest.expectError(() => { mutex.unlock(); }, new IllegalLockStateError());
}

async function asyncMutexHardUnlockTest() {
    let mutex = new AsyncMutex()
    const tasks_counter = 10;

    let jobs = Array.create<Promise<Promise<void>> | undefined>(tasks_counter, undefined);
    for (let i = 0; i < tasks_counter; ++i) {
        const id = i.toInt();
        jobs[id] = launch(async () => {
            await mutex.lock();
            mutex.unlock();
        });
    }

    for (let job of jobs) {
        await job!;
    }

    arktest.expectError(() => { mutex.unlock(); }, new IllegalLockStateError());
}

async function asyncMutexExclusiveAcquireTest() {
    let mutex = new AsyncMutex();

    let flag = false;

    const tasks_counter = 5;
    let jobs = Array.create<Promise<Promise<void>> | undefined>(tasks_counter, undefined);
    for (let i = 0; i < tasks_counter; ++i) {
        const id = i.toInt();
        jobs[id] = launch(async () => {
            await mutex.lock();
            Coroutine.Schedule();
            arktest.assertEQ(flag, false);
            flag = true;
            Coroutine.Schedule();
            arktest.assertEQ(flag, true);
            flag = false;
            mutex.unlock();
        });
    }
    for (let job of jobs) {
        await job!;
    }
}

async function releaseAfterFailure(): Promise<void> {
    const mutex = new AsyncMutex();
    const error = new Error("failed");
    const entered = new PromiseWithResolvers<void>();
    const resume = new PromiseWithResolvers<void>();
    const first = mutex.withLock(async (): Promise<void> => {
        entered.resolve(undefined);
        await resume.promise;
        throw error;
    });
    await entered.promise;
    const order: int[] = [];
    const second = mutex.withLock((): int => order.push(2));
    const third = mutex.withLock((): int => order.push(3));
    arktest.assertEQ(order.length, 0);
    resume.resolve(undefined);
    let caught: Error | undefined;
    try {
        await first;
    } catch (e) {
        caught = e;
    }
    arktest.assertTrue(caught === error);
    arktest.assertEQ(await second, 1);
    arktest.assertEQ(await third, 2);
    arktest.assertEQ(order[0], 2);
    arktest.assertEQ(order[1], 3);
    arktest.expectError(() => { mutex.unlock(); }, new IllegalLockStateError());
}

async function main(): Promise<int> {
    let asyncMutexTestsuite = new arktest.ArkTestsuite("asyncMutexTestsuite");

    asyncMutexTestsuite.addAsyncTest('asyncMutexStressTest', asyncMutexStressTest);
    asyncMutexTestsuite.addAsyncTest('asyncMutexSimpleUnlockTest', asyncMutexSimpleUnlockTest);
    asyncMutexTestsuite.addAsyncTest('asyncMutexHardUnlockTest', asyncMutexHardUnlockTest);
    asyncMutexTestsuite.addAsyncTest('asyncMutexExclusiveAcquireTest', asyncMutexExclusiveAcquireTest);
    asyncMutexTestsuite.addAsyncTest('releaseAfterFailure', releaseAfterFailure);
    return await asyncMutexTestsuite.runAsync();
}
