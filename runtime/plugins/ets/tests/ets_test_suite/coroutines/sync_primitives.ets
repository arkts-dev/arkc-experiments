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

let event = new PromiseWithResolvers<void>();

async function runConcurrently(callback: (id: int) => void, count: int): Promise<void> {
    let jobs = new Array<Promise<void>>();
    for (let i = 0; i < count; ++i) {
        const id = i;
        jobs.push(launch(() => callback(id)));
    }
    await Promise.all(jobs);
}

// The test checks exclusive access to the critical section
async function exclusiveLockTest(locker: Lock): Promise<void> {
    const coroutines = 10;
    const workload = 1000;

    let count = 0;
    await runConcurrently((id: int) => {
        for (let i = 0; i < workload; ++i) {
            locker.lock();
            count++;
            locker.unlock();
        }
    }, coroutines);
    arktest.assertEQ(count, coroutines * workload);
}

// The test checks that there is no deadlock with the ReadLock
async function sharedLockTest(): Promise<void> {
    const lock = new RWLock().readLock();
    const ready = new PromiseWithResolvers<void>();
    const release = new PromiseWithResolvers<void>();
    lock.lock();
    const reader = launch(() => {
        lock.lock();
        ready.resolve(undefined);
        release.promise.awaitSync();
        lock.unlock();
    });
    await ready.promise;
    lock.unlock();
    release.resolve(undefined);
    await reader;
}

// The test checks whether the correct error was thrown
function illegalLockStateTest() {
    let arrError = new Array<Object>();
    let rwLock = new RWLock();
    try {
        rwLock.readLock().lock();
        rwLock.writeLock().unlock();
    } catch (e) {
        rwLock.readLock().unlock();
        arrError.push(e);
    }

    try {
        rwLock.writeLock().lock();
        rwLock.readLock().unlock();
    } catch (e) {
        rwLock.writeLock().unlock();
        arrError.push(e);
    }

    try {
        rwLock.readLock().unlock();
    } catch (e) {
        arrError.push(e);
    }

    try {
        rwLock.writeLock().unlock();
    } catch (e) {
        arrError.push(e);
    }

    try {
        new Mutex().unlock();
    } catch (e) {
        arrError.push(e);
    }

    arktest.assertEQ(arrError.length, 5);
    for (let error of arrError) {
        arktest.assertTrue(error instanceof IllegalLockStateError);
    }
}

// The test checks whether read-write locks are mutually exclusive
async function readWriteMutualExclusionTest(): Promise<void> {
    let rwLock = new RWLock();
    let readLock = rwLock.readLock();
    let writeLock = rwLock.writeLock();

    let writeAcquired = false;
    let writeLockAttempted = false;

    readLock.lock();

    let job = launch() {
        writeLockAttempted = true;
        event.resolve(undefined);
        writeLock.lock();
        writeAcquired = true;
        writeLock.unlock();
    };
    await event.promise;

    arktest.assertTrue(writeLockAttempted);
    arktest.assertFalse(writeAcquired);

    readLock.unlock();
    await job;
    arktest.assertTrue(writeAcquired);
}

async function exclusiveMutexLockTest(): Promise<void> {
    await exclusiveLockTest(new Mutex());
}

async function exclusiveRWLockTest(): Promise<void> {
    await exclusiveLockTest(new RWLock().writeLock());
}

async function main(): Promise<int> {
    let testSuite = new arktest.ArkTestsuite('coroutines.sync_primitives');
    testSuite.addAsyncTest('exclusiveMutexLockTest', exclusiveMutexLockTest);
    testSuite.addAsyncTest('exclusiveRWLockTest', exclusiveRWLockTest);
    testSuite.addAsyncTest('sharedLockTest', sharedLockTest);
    testSuite.addTest('illegalLockStateTest', illegalLockStateTest);
    testSuite.addAsyncTest('readWriteMutualExclusionTest', async () => { await readWriteMutualExclusionTest(); });

    let res = await testSuite.runAsync();
    return res;
}
