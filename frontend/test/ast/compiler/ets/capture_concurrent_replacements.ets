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

class Item { value: int = 7; }

function directRead(): Promise<int> {
    let value: Item | undefined = new Item();
    const observe = (): int => {
        if (value === undefined) { return 0; }
        return /* @@ direct */value.value;
    };
    const pending = launch(observe);
    value = undefined;
    return pending;
}

function lateCopy(): Promise<int> {
    let value: Item | undefined = new Item();
    const observe = (): int => {
        if (value === undefined) { return 0; }
        const current = value;
        return /* @@ copy */current.value;
    };
    const pending = launch(observe);
    value = undefined;
    return pending;
}

function castThenRead(): Promise<int> {
    let value: Item | undefined = new Item();
    const observe = (): int => {
        value as Item;
        return /* @@ cast */value.value;
    };
    const pending = launch(observe);
    value = undefined;
    return pending;
}

function assertThenRead(): Promise<int> {
    let value: Item | undefined = new Item();
    const observe = (): int => {
        value!;
        return /* @@ asserted */value.value;
    };
    const pending = launch(observe);
    value = undefined;
    return pending;
}

/* @@@ direct Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ copy Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ cast Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ asserted Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
