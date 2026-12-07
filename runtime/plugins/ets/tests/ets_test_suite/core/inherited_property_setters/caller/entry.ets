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

import { Base, OptionalStorageSetting, write } from "@dep/base";

interface RequiredStorageSetting extends OptionalStorageSetting {
    enabled: boolean;
}

function makeSetting(): RequiredStorageSetting {
    return { enabled: true };
}

function checkStorage(): void {
    let setting = makeSetting();
    arktest.assertTrue(setting.enabled);
    setting.enabled = false;
    arktest.assertFalse(setting.enabled);

    arktest.assertEQ(JSON.stringify(setting), '{"enabled":false}');
}

class Item {
    code: int;
    constructor(code: int) { this.code = code; }
}
interface Derived<T> extends Base<T> { item: T; }
class Holder<T> implements Derived<T> {
    private stored: T;
    constructor(value: T) { this.stored = value; }
    get item(): T { return this.stored; }
    set item(value: T | undefined) {
        if (value === undefined) { throw new Error("cannot clear"); }
        this.stored = value;
    }
}
function read(receiver: Derived<Item>): int { return receiver.item.code; }
function create(): Derived<Item> { return new Holder<Item>(new Item(1)); }
function main(): void {
    checkStorage();
    const receiver = create();
    arktest.assertEQ(read(receiver), 1);
    write(receiver, new Item(2));
    arktest.assertEQ(read(receiver), 2);
    let rejected = false;
    try { write(receiver, undefined); } catch (_) { rejected = true; }
    arktest.assertTrue(rejected);
    arktest.assertEQ(read(receiver), 2);
    const empty: Derived<undefined> = new Holder<undefined>(undefined);
    arktest.assertTrue(empty.item === undefined);
}
