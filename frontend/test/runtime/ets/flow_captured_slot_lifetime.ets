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

async function afterConditionalStore(present: boolean): Promise<int> {
    let value: Item | undefined = undefined;
    if (present) { value = new Item(4); }
    const child = async (): Promise<int> => {
        if (value === undefined) { return 0; }
        await Promise.resolve<int>(0);
        return value.value;
    };
    return await child();
}

async function distinctLoopSlots(): Promise<int> {
    const actions: Array<() => Promise<int>> = [];
    for (let i: int = 0; i < 3; i++) {
        let value: Item | undefined = undefined;
        if (i > 0) { value = new Item(i); }
        actions.push(async (): Promise<int> => {
            if (value === undefined) { return 0; }
            await Promise.resolve<int>(0);
            return value.value;
        });
    }
    let total: int = 0;
    for (const action of actions) { total += await action(); }
    return total;
}

async function nested(): Promise<int> {
    let value: Item | undefined = undefined;
    value = new Item(9);
    const outer = (): (() => Promise<int>) => async (): Promise<int> => {
        if (value === undefined) { return 0; }
        await Promise.resolve<int>(0);
        return value.value;
    };
    return await outer()();
}

async function main(): Promise<void> {
    arktest.assertEQ(await afterConditionalStore(true), 4);
    arktest.assertEQ(await afterConditionalStore(false), 0);
    arktest.assertEQ(await distinctLoopSlots(), 3);
    arktest.assertEQ(await nested(), 9);
}
