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

class Cleanup implements PromiseLike<int> {
    calls: int = 0;
    failure: Error = new Error("cleanup");

    then<U = int, E = never>(ok: (value: int) => PromiseLike<U> | U,
        fail?: (e: Error) => PromiseLike<E> | E): PromiseLike<Awaited<U | E>> {
        this.calls++;
        return Promise.reject<int>(this.failure).then<U, E>(ok, fail);
    }
}

async function main(): Promise<void> {
    const cleanup = new Cleanup();
    let failure: Error | undefined;
    try {
        await Promise.resolve<int>(7).finally<int>(() => cleanup);
    } catch (error) {
        failure = error;
    }
    arktest.assertEQ(cleanup.calls, 1);
    arktest.assertTrue(failure === cleanup.failure);

    const submitted: Promise<int> = launch(() => cleanup);
    const recoveredCleanup = await submitted.catch((error: Error): int => {
        arktest.assertTrue(error === cleanup.failure);
        return 42;
    });
    arktest.assertEQ(recoveredCleanup, 42);
    arktest.assertEQ(cleanup.calls, 2);

    const original = new Error("original");
    const kept = Promise.reject<int>(original).finally(() => Promise.resolve(42));
    const recovered = kept.catch((e: Error): int => {
        arktest.assertTrue(e === original);
        return 12;
    });
    arktest.assertEQ(await recovered.then().finally(() => 0), 12);
    arktest.assertEQ(await Promise.resolve(3).then(() => Promise.resolve(4)), 4);
    arktest.assertEQ(await Promise.reject<int>(original).catch(() => 5), 5);
}
