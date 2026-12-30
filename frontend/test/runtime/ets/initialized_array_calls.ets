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

module initialized_array_calls

let events = "";
function size(n: int): int { events += "s"; return n; }
function fill(): int { events += "f"; return 7; }
function element(i: int): int { events += i.toString(); return i + 1; }
type Callback = (i: int) => int
function repeat<T>(x: T): T[] { return new T[2](x); }

namespace Local {
    export class Array<T> {
        mark: int;
        constructor(n: int, f: (i: int) => T) { this.mark = n + 1; }
        static create<V>(n: int, v: V): int { return n + 10; }
    }

    export function filled(): int { return Array.create<int>(4, 1); }
    export function generated(): int { return new Array<int>(4, (i: int) => i).mark; }
    export function repeated(): int[] { return new int[4](1); }
    export function indexed(): int[] { return new int[4]((i: int) => i); }
}

function main(): void {
    const data = new int[size(3)](fill());
    arktest.assertEQ(events, "sf");
    arktest.assertEQ(data.length, 3);
    arktest.assertEQ(data[2], 7);
    data.push(9);
    arktest.assertEQ(data[3], 9);

    events = "";
    const sequence = new int[size(3)]((i: int) => element(i));
    arktest.assertEQ(events, "s012");
    arktest.assertEQ(sequence[2], 3);

    events = "";
    arktest.assertEQ(new int[size(0)](fill()).length, 0);
    arktest.assertEQ(new int[size(0)]((i: int) => element(i)).length, 0);
    arktest.assertEQ(events, "sfs");

    const cb: Callback = (x: int) => x + 5;
    const calls = new Callback[2](cb);
    arktest.assertEQ(calls[1](6), 11);
    arktest.assertEQ(repeat<string>("test")[0], "test");

    events = "";
    let caught = false;
    try {
        const failed = new int[size(4)]((i: int): int => {
            if (i == 2) { throw new Error("stop"); }
            return element(i);
        });
    } catch (e) {
        caught = true;
    }
    arktest.assertTrue(caught);
    arktest.assertEQ(events, "s01");
    arktest.assertEQ(Local.filled(), 14);
    arktest.assertEQ(Local.generated(), 5);
    arktest.assertEQ(Local.repeated()[3], 1);
    arktest.assertEQ(Local.indexed()[3], 3);
}
