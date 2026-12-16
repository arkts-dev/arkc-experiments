/**
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License")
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

async function main(): Promise<int> {
    let LinkedBlockingQueueTestsuite = new arktest.ArkTestsuite("LinkedBlockingQueueGetEndTest")
    LinkedBlockingQueueTestsuite.addTest("getEndFill", getEndFillTest)
    LinkedBlockingQueueTestsuite.addTest("getEndMoreType", getEndMoreTypeTest)
    LinkedBlockingQueueTestsuite.addTest("getEndEmpty", getEndEmptyTest)
    LinkedBlockingQueueTestsuite.addTest("getEndOne", getEndOneTest)
    LinkedBlockingQueueTestsuite.addTest("getEndCapacity", getEndCapacityTest)
    LinkedBlockingQueueTestsuite.addAsyncTest("getEndConcurrent", getEndConcurrentTest)
    return await LinkedBlockingQueueTestsuite.runAsync()
}

function getEndFillTest() {
    let testBQ = new containers.LinkedBlockingQueue<int>(10)
    for (let i = 0; i < testBQ.capacity; i++) {
        testBQ.add(i)
    }
    arktest.assertEQ(testBQ.size, testBQ.capacity)
    arktest.assertEQ(testBQ.getEnd(), testBQ.capacity - 1)
}

function getEndMoreTypeTest() {
    let testBQ = new containers.LinkedBlockingQueue<int | null | undefined | string>(10)
    testBQ.add(1)
    arktest.assertEQ(testBQ.getEnd(), 1)
    testBQ.add(null)
    arktest.assertEQ(testBQ.getEnd(), null)
    testBQ.add(undefined)
    arktest.assertEQ(testBQ.getEnd(), undefined)
    testBQ.add("\n")
    arktest.assertEQ(testBQ.getEnd(), "\n")
    testBQ.add("\t")
    arktest.assertEQ(testBQ.getEnd(), "\t")
    arktest.assertEQ(testBQ.size, 5)
}

function getEndEmptyTest() {
    let testBQ = new containers.LinkedBlockingQueue<int>(10)
    arktest.assertTrue(testBQ.isEmpty())
    arktest.assertEQ(testBQ.getEnd(), undefined)
}

function getEndOneTest() {
    let testBQ = new containers.LinkedBlockingQueue<int>(1)
    testBQ.add(1)
    arktest.assertEQ(testBQ.size, 1)
    arktest.assertEQ(testBQ.getEnd(), 1)
}

function getEndCapacityTest() {
    let testBQ = new containers.LinkedBlockingQueue<int>(10)
    testBQ.add(0)
    arktest.assertEQ(testBQ.getEnd(), 0)
    arktest.assertEQ(testBQ.size, 1)
    for (let i = 1; i < testBQ.capacity - 1; i++) {
        arktest.assertEQ(testBQ.size, i)
        testBQ.add(i)
        arktest.assertEQ(testBQ.getEnd(), i)
    }
    arktest.assertEQ(testBQ.getEnd(), testBQ.capacity - 2)
    arktest.assertEQ(testBQ.size, testBQ.capacity - 1)
    testBQ.add(testBQ.capacity - 1)
    arktest.assertEQ(testBQ.getEnd(), testBQ.capacity - 1)
    arktest.assertEQ(testBQ.size, testBQ.capacity)
}

const JOB_COUNT = 3
const PUSH_COUNT_PER_JOB = 5
const TOTAL_CALLBACKS = JOB_COUNT * PUSH_COUNT_PER_JOB
async function getEndConcurrentTest() {
    const queue = new containers.LinkedBlockingQueue<int>(TOTAL_CALLBACKS)
    const lock = new Mutex()
    const jobs: Promise<void>[] = []
    for (let i = 0; i < JOB_COUNT; i++) {
        const start = i * PUSH_COUNT_PER_JOB
        jobs.push(launch((): void => {
            for (let j = 0; j < PUSH_COUNT_PER_JOB; j++) {
                const value = start + j
                lock.lockGuard(() => {
                    queue.push(value)
                    arktest.assertEQ(queue.getEnd(), value)
                })
            }
        }))
    }
    for (const job of jobs) {
        await job
    }
    arktest.assertEQ(queue.size, TOTAL_CALLBACKS)
}
