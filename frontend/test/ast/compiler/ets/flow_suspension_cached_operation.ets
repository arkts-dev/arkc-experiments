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
async function itemAfter(signal: Promise<int>): Promise<Item> {
    await signal;
    return new Item();
}

function cachedOperation(signal: Promise<int>): Promise<int> {
    let value: Item | undefined = new Item();
    let written: Item | undefined = new Item();
    const child = async (): Promise<int> => {
        // This guard prepares the later store before value's guard is checked.
        if (written !== undefined && value !== undefined) {
            written = await itemAfter(signal);
            return /* @@ replay */value.value;
        }
        return 0;
    };
    const pending = child();
    value = undefined;
    return pending;
}

/* @@@ replay Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
