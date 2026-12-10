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

class Item {
    value: int;
    constructor(value: int) { this.value = value; }
}
class Derived extends Item {
    marker: int = 17;
    constructor(value: int) { super(value); }
}

function consume(first: Item | undefined, second: Item | undefined): Promise<int> {
    return Promise.resolve<int>(0);
}
async function argumentsOnce(other: Item | undefined): Promise<int> {
    let value: Item | undefined;
    // Suspension starts after both stores. Replaying the argument from its
    // post-state would incorrectly copy the cleared other into value again.
    await consume(value = other, other = undefined);
    if (value !== undefined) { return value.value; }
    return 0;
}

async function stableParameter(value: Item | undefined): Promise<int> {
    const child = async (): Promise<int> => {
        if (value !== undefined) {
            await Promise.resolve<int>(0);
            return value.value;
        }
        return 0;
    };
    return await child();
}

async function stableLocal(input: Item | undefined): Promise<int> {
    const value: Item | undefined = input;
    const child = async (): Promise<int> => {
        if (value !== undefined) {
            await Promise.resolve<int>(0);
            return value.value;
        }
        return 0;
    };
    return await child();
}

async function completedBeforeCapture(input: Item | undefined): Promise<int> {
    let value: Item | undefined;
    value = undefined;
    value = input;
    const child = async (): Promise<int> => {
        if (value !== undefined) {
            await Promise.resolve<int>(0);
            return value.value;
        }
        return 0;
    };
    return await child();
}

function unreachableSuspension(signal: Promise<int>): Promise<int> {
    let value: Item | undefined = new Item(13);
    const child = async (): Promise<int> => {
        const current = value;
        if (current !== undefined) {
            try { if (false) { await signal; } }
            finally { return current.value; }
        }
        return 0;
    };
    // The child reads synchronously, before this replacement.
    const pending = child();
    value = undefined;
    return pending;
}

async function localAlias(value: Item | undefined): Promise<int> {
    const present = value !== undefined;
    await Promise.resolve<int>(0);
    if (present) { return value.value; }
    return 0;
}

async function generic<T extends Item>(initial: T): Promise<Awaited<T>> {
    let value: T | undefined = initial;
    const child = async (): Promise<T> => {
        if (value !== undefined) {
            await Promise.resolve<int>(0);
            value = initial;
            return initial;
        }
        return initial;
    };
    return await child();
}

async function freshGuard(): Promise<int> {
    let value: Item | undefined = new Item(1);
    let announce: (value: int) => void = () => {};
    let release: (value: int) => void = () => {};
    const entered = new Promise<int>((resolve) => { announce = resolve; });
    const signal = new Promise<int>((resolve) => { release = resolve; });
    const child = async (): Promise<int> => {
        announce(1);
        await signal;
        const current = value;
        if (current !== undefined) { return current.value; }
        return 0;
    };
    const pending = child();
    await entered;
    value = undefined;
    release(1);
    return await pending;
}

async function loopCaptures(): Promise<int> {
    const reads: Array<() => Promise<int>> = [];
    for (let index = 1; index <= 3; index++) {
        const value: Item | undefined = new Item(index);
        reads.push(async (): Promise<int> => {
            if (value !== undefined) {
                await Promise.resolve<int>(0);
                return value.value;
            }
            return 0;
        });
    }
    let total = 0;
    for (const read of reads) { total += await read(); }
    return total;
}

async function stableSwitchDiscriminant(input: string | undefined): Promise<int> {
    let value: string | undefined = input;
    const run = async (): Promise<int> => {
        const snapshot = value;
        switch (snapshot) {
            case await Promise.resolve<string>("yes"): break;
            default: return 0;
        }
        return snapshot.length;
    };
    const pending = run();
    value = undefined;
    return await pending;
}

async function applyCaptured<T>(value: Promise<T>, callback: ((item: T) => int) | undefined): Promise<int> {
    if (callback === undefined) { return 0; }
    return await value.then((item: T) => callback(item));
}

async function main(): Promise<void> {
    arktest.assertEQ(await applyCaptured<int>(Promise.resolve<int>(3), (item: int): int => item + 4), 7);
    arktest.assertEQ(await applyCaptured<int>(Promise.resolve<int>(3), undefined), 0);
    arktest.assertEQ(await stableSwitchDiscriminant("yes"), 3);
    arktest.assertEQ(await stableSwitchDiscriminant(undefined), 0);
    arktest.assertEQ(await argumentsOnce(new Item(3)), 3);
    arktest.assertEQ(await argumentsOnce(undefined), 0);
    arktest.assertEQ(await stableParameter(new Item(5)), 5);
    arktest.assertEQ(await stableParameter(undefined), 0);
    arktest.assertEQ(await stableLocal(new Item(7)), 7);
    arktest.assertEQ(await completedBeforeCapture(new Item(8)), 8);
    arktest.assertEQ(await completedBeforeCapture(undefined), 0);
    arktest.assertEQ(await unreachableSuspension(Promise.resolve<int>(0)), 13);
    arktest.assertEQ(await localAlias(new Item(9)), 9);
    arktest.assertEQ(await localAlias(undefined), 0);
    const value = new Derived(11);
    const result = await generic<Derived>(value);
    arktest.assertEQ(result, value);
    arktest.assertEQ(result.marker, 17);
    arktest.assertEQ(await freshGuard(), 0);
    arktest.assertEQ(await loopCaptures(), 6);
}
