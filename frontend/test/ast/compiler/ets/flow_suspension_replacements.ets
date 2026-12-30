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

class Item { value: int = 1; }
async function trueAfter(signal: Promise<int>): Promise<boolean> {
    await signal;
    return true;
}

async function parent(): Promise<int> {
    let value: Item | undefined = new Item();
    let announce: (value: int) => void = () => {};
    let release: (value: int) => void = () => {};
    const entered = new Promise<int>((resolve) => { announce = resolve; });
    const signal = new Promise<int>((resolve) => { release = resolve; });
    const child = async (): Promise<int> => {
        if (value !== undefined) {
            announce(1);
            await signal;
            return /* @@ parent */value.value;
        }
        return 0;
    };
    const pending = child();
    await entered;
    value = undefined;
    release(1);
    return await pending;
}

function conditionTail(signal: Promise<int>): Promise<int> {
    let value: Item | undefined = new Item();
    const child = async (): Promise<int> => {
        if (value !== undefined && await trueAfter(signal)) {
            return /* @@ condition */value.value;
        }
        return 0;
    };
    const pending = child();
    value = undefined;
    return pending;
}

function catchEntry(signal: Promise<int>): Promise<int> {
    let value: Item | undefined = new Item();
    const child = async (): Promise<int> => {
        if (value !== undefined) {
            try { await signal; throw new Error(); }
            catch (error) { return /* @@ catch */value.value; }
        }
        return 0;
    };
    const pending = child();
    value = undefined;
    return pending;
}

function finallyEntry(signal: Promise<int>): Promise<void> {
    let value: Item | undefined = new Item();
    const child = async (): Promise<void> => {
        if (value !== undefined) {
            try { await signal; }
            finally { /* @@ finally */value.value; }
        }
    };
    const pending = child();
    value = undefined;
    return pending;
}

function noop(): void {}

function repeatedAssignment(signal: Promise<int>): Promise<int> {
    let pending: Promise<int> = Promise.resolve<int>(0);
    let value: Item | undefined;
    for (let index = 0; index < 2; index++) {
        // A later iteration replaces the same captured binding.
        value = index === 0 ? new Item() : undefined;
        const child = async (): Promise<int> => {
            if (value !== undefined) {
                await signal;
                return /* @@ repeated */value.value;
            }
            return 0;
        };
        pending = child();
    }
    return pending;
}

function trailingBlock(signal: Promise<int>): Promise<void> {
    let value: Item | undefined = new Item();
    const child = async (): Promise<void> => {
        if (value !== undefined) {
            let count = 2;
            while (count-- > 0) {
                // A later iteration can observe the parent's replacement.
                /* @@ trailing */value.value;
                noop();
                { await signal; }
            }
        }
    };
    const pending = child();
    value = undefined;
    return pending;
}

/* @@@ parent Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ condition Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ catch Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ finally Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ repeated Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ trailing Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
