/**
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

async function main(): Promise<void> {
    const attempts = new AtomicInt(0);
    const failed = new AtomicInt(0);
    const action = new Thread(() => { attempts.fetchAdd(1); });
    const gate = new PromiseWithResolvers<void>();
    const racers: Thread[] = [];
    for (let i = 0; i < 4; ++i) {
        const racer = new Thread(() => {
            gate.promise.awaitSync();
            try {
                action.start();
            } catch (e) {
                if (!(e instanceof IllegalStateError)) throw e;
                failed.fetchAdd(1);
            }
        });
        racers.push(racer);
        racer.start();
    }
    gate.resolve(undefined);
    for (const racer of racers) await racer.join();
    await action.join();
    arktest.assertEQ(attempts.load(), 1);
    arktest.assertEQ(failed.load(), racers.length - 1);
}
