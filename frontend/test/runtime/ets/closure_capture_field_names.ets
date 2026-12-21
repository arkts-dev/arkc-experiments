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

module closure_capture_field_names

import { FunctionN } from 'arkruntime';

let defaults = 0;
function chooseReceiver(): boolean {
    defaults++;
    return true;
}
function emptyDefault(value: boolean = chooseReceiver()): void {}

class Box<T> {
    value: T;
    constructor(value: T) { this.value = value; }

    bind(invoke: T, unsafeCall: int, arity: int, $this: int): (receiver?: boolean) => T {
        return (receiver: boolean = chooseReceiver()): T => {
            arktest.assertEQ(unsafeCall + arity + $this, 12);
            return receiver ? this.value : invoke;
        };
    }
}

function packed(arity: int) {
    return (a: int, b: int, c: int, d: int, e: int, f: int, g: int, h: int,
            i: int, j: int, k: int, l: int, m: int, n: int, o: int, p: int): int => arity + a + p;
}

function main(): void {
    const box = new Box<string>("receiver");
    const callback = box.bind("captured", 3, 4, 5);
    arktest.assertEQ(callback(false), "captured");
    arktest.assertTrue(callback.unsafeCall() === "receiver");
    box.value = "updated";
    arktest.assertEQ(callback(), "updated");
    emptyDefault();
    arktest.assertEQ(defaults, 3);

    const many = packed(25);
    arktest.assertEQ((many as FunctionN<int>).arity, 16);
    arktest.assertTrue(many.unsafeCall(1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 16) === 42);
}
