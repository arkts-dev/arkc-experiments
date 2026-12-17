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

async function main(): Promise<void> {
    const map = new containers.ConcurrentHashMap<int, int>();
    const jobs: Promise<void>[] = [];
    const go = new PromiseWithResolvers<void>();
    for (let i = 0; i < 6; i++) {
        const owner = i;
        jobs.push(launch(() => {
            // @SuppressWarnings("await-sync")
            go.promise.awaitSync();
            // The keys are disjoint. Removing one entry must not lose a
            // concurrent insertion, even when both share a bucket.
            for (let pass = 0; pass < 256; pass++) {
                const key = (owner + 6 * pass) * 64;
                map.set(key, owner);
                arktest.assertEQ(map.get(key), owner);
                arktest.assertEQ(map.remove(key), owner);
            }
        }));
    }
    go.resolve(undefined);
    for (const job of jobs) await job;
    arktest.assertTrue(map.isEmpty());

    map.set(1, 2).set(2, 3);
    map.forEach((value: int, key: int) => {
        arktest.assertEQ(map.remove(key), value);
    });
    arktest.assertTrue(map.isEmpty());
}
