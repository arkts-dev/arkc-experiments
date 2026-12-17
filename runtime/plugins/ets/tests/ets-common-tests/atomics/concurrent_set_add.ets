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

let gSet: containers.ConcurrentSet<number> | undefined = undefined;
let gValue: number = 0;
let gGo: AtomicBoolean = new AtomicBoolean(false);
let gReady1: AtomicBoolean = new AtomicBoolean(false);
let gReady2: AtomicBoolean = new AtomicBoolean(false);

function addWorker(id: int): void {
    if (id == 1) {
        gReady1.store(true);
    } else {
        gReady2.store(true);
    }
    while (!gGo.load()) {
        Coroutine.Schedule();
    }
    gSet!.add(gValue);
}

async function twoTaskBarrierAdd(set: containers.ConcurrentSet<number>, v: number): Promise<void> {
    gSet = set;
    gValue = v;
    gGo.store(false);
    gReady1.store(false);
    gReady2.store(false);

    const first = new Thread(() => addWorker(1));
    const second = new Thread(() => addWorker(2));
    first.start();
    second.start();
    while (!(gReady1.load() && gReady2.load())) {
        Coroutine.Schedule();
    }
    gGo.store(true);
    await first.join();
    await second.join();
}

async function concurrentSetSameValueIdempotentAdd(): Promise<void> {
    const rounds: int = 5;
    const v: number = 42;
    for (let i: int = 0; i < rounds; i++) {
        const set: containers.ConcurrentSet<number> = new containers.ConcurrentSet<number>();
        await twoTaskBarrierAdd(set, v);
        arktest.assertEQ(set.size, 1);
        arktest.assertEQ(set.has(v), true);
    }
}

async function main(): Promise<int> {
    const suite = new arktest.ArkTestsuite('ConcurrentSet');
    suite.addAsyncTest('ConcurrentSetSameValueIdempotentAdd', concurrentSetSameValueIdempotentAdd);
    const res = await suite.runAsync();
    return res;
}
