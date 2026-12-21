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

module typed_static_field

let order = 0;
function mark(digit: int): int {
    order = 10 * order + digit;
    return digit;
}

namespace Values {
    export enum Mode { Fixed = 1, Stretched = 2 }
    export class Storage<T> {
        static value: long = mark(1);
        static pending: Storage<int> | undefined;
    }
}

type Alias = Values.Storage<int>;

function write(): void { Alias.value = mark(2); }
function read(): long { return Values.Storage.value; }
function mode(): Values.Mode { return Values.Mode.Stretched; }
function readPending(): Values.Storage<int> | undefined { return Values.Storage.pending; }
function publish(value: Values.Storage<int>): void { Values.Storage.pending = value; }

class Reentrant {
    static readonly value: string = Reentrant.initialize();
    static initialize(): string {
        arktest.expectThrow(() => { discardUninitialized(); }, error => error instanceof NullPointerError);
        return "ready";
    }
}

function discardUninitialized(): void { Reentrant.value; }
function readReady(): string { return Reentrant.value; }

function main(): void {
    arktest.assertEQ(order, 0);
    write();
    arktest.assertEQ(order, 21);
    arktest.assertEQ(read(), 2 as long);
    arktest.assertTrue(mode() === Values.Mode.Stretched);
    arktest.assertTrue(readPending() === undefined);
    const stored = new Values.Storage<int>();
    publish(stored);
    arktest.assertTrue(readPending() === stored);
    arktest.assertEQ(readReady(), "ready");
}
