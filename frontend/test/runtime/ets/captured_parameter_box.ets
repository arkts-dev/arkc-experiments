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

import { Box, IntBox } from "arkruntime";

function snapshot(n: int): int {
    const increment = () => { n += 1; };
    increment();
    return new IntBox(n).get();
}

function snapshot(s: string): string {
    const change = () => { s = "new"; };
    change();
    return new Box<string>(s).get();
}

enum Count { TWO = 2 }

function numericAssignment(initial: int): long {
    let n: long = initial;
    const update = (value: int): long => (n = value);
    const assigned = update(17);
    return n * 100 + assigned;
}

function enumAssignment(): int {
    let n: int = Count.TWO;
    const update = (value: Count): int => (n = value);
    return update(Count.TWO) + n;
}

function delayed<T>(value: T): T {
    let x: T;
    x = value;
    const set = (next: T): T => (x = next);
    set(value);
    return x;
}

function nullDefault(): null {
    let x: null;
    const read = (): null => x;
    x = read();
    return x;
}

function main() {
    arktest.assertEQ(delayed<string>("ok"), "ok");
    arktest.assertTrue(delayed<string | null>(null) === null);
    arktest.assertTrue(delayed<undefined>(undefined) === undefined);
    arktest.assertTrue(nullDefault() === null);
    const box = new Box<string | null>(null);
    arktest.assertTrue(box.get() === null);
    arktest.assertEQ(box.set("value"), "value");
    arktest.assertEQ(box.get(), "value");
    arktest.assertEQ(snapshot(42), 43);
    arktest.assertEQ(snapshot("old"), "new");
    arktest.assertEQ(numericAssignment(5), 1717);
    arktest.assertEQ(enumAssignment(), 4);
}
