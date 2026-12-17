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

async function verifyCombinators(): Promise<void> {
    const values: Promise<int>[] = [];
    const failures: Promise<int>[] = [];
    const reasons: Error[] = [];
    for (let i = 0; i < 128; i++) {
        values.push(Promise.resolve(i));
        const error = new Error(i.toString());
        reasons.push(error);
        failures.push(Promise.reject<int>(error));
    }
    const all = await Promise.all<int>(values);
    const settled = await Promise.allSettled<int>(failures);
    arktest.assertEQ(all.length, values.length);
    arktest.assertEQ(settled.length, failures.length);
    for (let i = 0; i < values.length; i++) {
        arktest.assertEQ(all[i], i);
        const result = settled[i];
        arktest.assertTrue(result instanceof PromiseRejectedResult && result.reason === reasons[i]);
    }
    try {
        await Promise.any<int>(failures);
    } catch (e) {
        if (!(e instanceof AggregateError)) throw e;
        arktest.assertEQ(e.errors.length, reasons.length);
        for (let i = 0; i < reasons.length; i++) {
            arktest.assertTrue(e.errors[i] === reasons[i]);
        }
        return;
    }
    arktest.assertTrue(false);
}

// A thenable is allowed to supply a pending promise. Its later attempts to
// reject or resolve must not take ownership back from that promise.
class Thenable implements PromiseLike<Promise<int>> {
    readonly pending = new PromiseWithResolvers<int>();

    then<U = Promise<int>, E = never>(ok: (value: Promise<int>) => PromiseLike<U> | U,
        fail?: (e: Error) => PromiseLike<E> | E): PromiseLike<Awaited<U | E>> {
        ok(this.pending.promise);
        ok(Promise.resolve(2));
        this.pending.resolve(1);
        throw new Error("after resolve");
    }
}

async function main(): Promise<void> {
    arktest.assertEQ(await Promise.resolve<Promise<int>>(new Thenable()), 1);
    const source = new PromiseWithResolvers<int>();
    const adopted = new PromiseWithResolvers<int>();
    adopted.resolve(source.promise);
    adopted.reject(new Error("after adoption"));
    source.resolve(7);
    arktest.assertEQ(await adopted.promise, 7);
    const cycle = new PromiseWithResolvers<int>();
    cycle.resolve(cycle.promise);
    const recovered = await cycle.promise.catch((error: Error) => {
        arktest.assertTrue(error instanceof TypeError);
        return 9;
    });
    arktest.assertEQ(recovered, 9);

    const thread = new Thread(() => {
        waitForCompletion(verifyCombinators);
    });
    thread.start();
    await thread.join();
}
