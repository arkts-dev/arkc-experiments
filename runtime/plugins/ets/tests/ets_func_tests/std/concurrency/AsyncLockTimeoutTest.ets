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

async function asyncLockTimeoutTest(){
    let tag = 'asyncLock'
    let count: int = 0
    let lock = AsyncLock.request(tag)
    let releaseFirst: () => void = () => {}
    let firstGate = new Promise<number>((resolve) => {
        releaseFirst = () => { resolve(1) }
    })
    let firstTask = lock.lockAsync(async () => {
        await firstGate
    }).then(() => {
        console.log('first long time task')
        count++;
    }).catch((e: Error) => {
        console.log('first long time task catch fail:' + e)
    })
    let secondTask = lock.lockAsync(async () => {
        console.log('second normal task')
    })
    let options = new AsyncLockOptions()
    options.timeout = 100
    let timeoutTask = lock.lockAsync(async () => {
        arktest.assertTrue(false)
    }, AsyncLockMode.EXCLUSIVE, options).catch((e: Error) => {
        releaseFirst()
        arktest.assertTrue(e.message.includes('Operation timed out'))
        console.log('third timeout task: ' + e)
        count++;
    })

    await Promise.all([firstTask, secondTask, timeoutTask])
    arktest.assertEQ(count, 2)
}

async function main(): Promise<int> {
    let asyncLockTestsuite = new arktest.ArkTestsuite('asyncLockTestsuite');
    asyncLockTestsuite.addAsyncTest('asyncLockTimeoutTest',asyncLockTimeoutTest);
    return await asyncLockTestsuite.runAsync();
}
