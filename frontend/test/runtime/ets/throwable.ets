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

class Failure extends Exception {
    constructor() { super("failed"); }
}

function rethrow<T extends Throwable>(value: T): never {
    try {
        throw value;
    } catch (e) {
        const original: Throwable = e;
        throw original;
    } finally {
        arktest.assertTrue(value.stack !== undefined);
    }
}

async function fail(value: Throwable): Promise<int> {
    await Promise.resolve();
    throw value;
}

async function main(): Promise<void> {
    const failure = new Failure();
    const wrapped = new Throwable("wrapped", failure);
    arktest.assertEQ(wrapped.cause, failure);
    arktest.assertEQ(new Throwable(failure).message, failure.toString());
    arktest.assertEQ(new Error().message, "");
    arktest.expectThrow(() => { rethrow(wrapped); }, e => e === wrapped);
    arktest.expectThrow(() => { rethrow(new Error()); }, e => e instanceof Error && !(e instanceof Exception));
    arktest.expectThrow(() => { rethrow(failure); }, e => e instanceof Failure && !(e instanceof Error));
    arktest.expectThrow(() => { rethrow(new NullPointerError()); },
        e => e instanceof Exception && !(e instanceof Error));
    const text = "abc";
    arktest.expectThrow(() => { text.charAt(3); }, e => {
        arktest.assertTrue(e instanceof StringIndexOutOfBoundsError);
        arktest.assertTrue(e instanceof IndexOutOfBoundsError);
        arktest.assertTrue(e instanceof RangeError);
        arktest.assertTrue(e instanceof RuntimeError);
        return e instanceof Exception;
    });
    const recovered = await fail(failure).finally(() => {}).catch((e) => {
        arktest.assertEQ(e, failure);
        return 17;
    });
    arktest.assertEQ(recovered, 17);
    await arktest.expectThrowAsync(async () => {
        await Promise.reject<int>(wrapped);
    }, e => e === wrapped);
    await arktest.expectThrowAsync(async () => {
        await Promise.any<int>([Promise.reject<int>(failure), Promise.reject<int>(wrapped)]);
    }, e => e instanceof AggregateError && e.errors[0] === failure && e.errors[1] === wrapped);
    const settled = await Promise.allSettled<int>([Promise.reject<int>(failure)]);
    const result = settled[0];
    arktest.assertTrue(result instanceof PromiseRejectedResult && result.reason === failure);
    await arktest.expectThrowAsync(async () => {
        await Promise.reject<int>({message: "failed", code: 500});
    }, e => e.code === 500 && e.message === "failed" && !(e instanceof Error) && !(e instanceof Exception));
    const thread = new Thread((): void => { throw failure; });
    thread.start();
    await arktest.expectThrowAsync(async () => { await thread.join(); }, e => e === failure);
}
