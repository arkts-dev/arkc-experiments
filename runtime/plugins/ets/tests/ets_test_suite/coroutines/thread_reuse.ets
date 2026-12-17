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

// A successful join must make the only thread slot available to the next start.
async function main(): Promise<void> {
    const gate = new PromiseWithResolvers<void>();
    const first = new Thread(() => {
        waitForCompletion(() => gate.promise);
    });
    const count = new AtomicInt(0);
    const next = new Thread(() => { count.fetchAdd(1); });
    first.start();
    try {
        next.start();
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof CoroutinesLimitExceedError);
    } finally {
        gate.resolve(undefined);
        await first.join();
    }
    next.start();
    await next.join();
    for (let i = 0; i < 64; ++i) {
        const thread = new Thread(() => { count.fetchAdd(1); });
        thread.start();
        await thread.join();
    }
    arktest.assertEQ(count.load(), 65);
}
