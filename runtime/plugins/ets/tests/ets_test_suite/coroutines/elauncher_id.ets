/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

async function testElauncherId(): Promise<void> {
    const worker = new EAWorker();
    worker.start();
    try {
        const id = await worker.run<int>(() => CoroutineExtras.getWorkerId());
        arktest.assertEQ(id, worker.getWorkerId());
        arktest.assertNE(id, CoroutineExtras.getWorkerId());
    } finally {
        await worker.join();
    }
}

async function main(): Promise<int> {
    let testSuite = new arktest.ArkTestsuite('coroutines.elauncher_id');
    testSuite.addAsyncTest('testElauncherId', testElauncherId);
    let res = await testSuite.runAsync();
    return res;
}
