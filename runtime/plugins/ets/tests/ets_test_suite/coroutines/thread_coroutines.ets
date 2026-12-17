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

async function checkNestedWork(): Promise<void> {
    const id = CoroutineExtras.getWorkerId();
    const nested = new Thread(() => {
        arktest.assertNE(CoroutineExtras.getWorkerId(), id);
        arktest.assertFalse(CoroutineExtras.isMainWorker());
        const answer = waitForCompletion(() => launch(async () => await launch(() => 42)));
        arktest.assertEQ(answer, 42);
    });
    nested.start();
    await nested.join();
    arktest.assertEQ(id, CoroutineExtras.getWorkerId());

    const error = new Error("failed work");
    try {
        await launch(async (): Promise<void> => {
            await Promise.resolve();
            throw error;
        });
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e === error);
    }
}

async function main(): Promise<void> {
    const thread = new Thread(() => waitForCompletion(checkNestedWork));
    thread.start();
    await thread.join();
}
