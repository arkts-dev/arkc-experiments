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

function guardReleasesOnException(): void {
    let mutex = new Mutex();
    let marker = new Error("guard callback");
    arktest.expectThrow(() => { mutex.lockGuard(() => { throw marker; }); }, (e: Error) => e === marker);
    arktest.expectThrow(() => { mutex.unlock(); }, (e: Error) => e instanceof IllegalLockStateError);

    let calls = 0;
    mutex.lockGuard(() => { ++calls; });
    arktest.assertEQ(calls, 1);
    arktest.expectThrow(() => { mutex.unlock(); }, (e: Error) => e instanceof IllegalLockStateError);
}

async function asyncQueueWakeups(): Promise<void> {
    // Empty queue: pop must release the native mutex while awaiting a producer.
    let arrayQueue = new containers.stackless.ArrayConcurrentQueue<int>(1);
    let arrayPop = arrayQueue.pop();
    await arrayQueue.push(11);
    arktest.assertEQ(await arrayPop, 11);
    arktest.assertTrue(arrayQueue.isEmpty());

    // Full queue: push must release the mutex while awaiting a consumer.
    let linkedQueue = new containers.stackless.LinkedConcurrentQueue<int>(1);
    await linkedQueue.push(21);
    let linkedPush = linkedQueue.push(22);
    arktest.assertEQ(await linkedQueue.pop(), 21);
    await linkedPush;
    arktest.assertEQ(await linkedQueue.pop(), 22);
    arktest.assertTrue(linkedQueue.isEmpty());
}

async function rejectsInvalidMutex(): Promise<void> {
    let cond = new concurrency.stackless.AsyncCondVarBasedMutex();
    await arktest.expectThrowAsync(async () => { await cond.wait(new Object()); },
        (e: Error) => e instanceof ClassCastError);
    // A rejected argument must not leave a phantom waiter for notifyAll to drain.
    let mutex = new Mutex();
    mutex.lock();
    cond.notifyAll();
    let pending = cond.wait(mutex);
    mutex.lockGuard(() => { cond.notifyOne(); });
    await pending;
    mutex.unlock();
}

async function main(): Promise<int> {
    let suite = new arktest.ArkTestsuite("shared synchronization primitives");
    suite.addTest("guard releases on exception", guardReleasesOnException);
    suite.addAsyncTest("async queue wakeups", asyncQueueWakeups);
    suite.addAsyncTest("invalid condition variable mutex", rejectsInvalidMutex);
    return await suite.runAsync();
}
