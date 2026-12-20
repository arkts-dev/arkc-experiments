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

module call_argument_registers

let trace: int = 0;

function mark(value: int): int {
    trace = trace * 10 + value;
    return value;
}

function two(a: int, b?: int): int {
    return a * 10 + (b ?? 0);
}

function four(a: int, b: int, c?: int, d?: int): int {
    return two(a, b) * 100 + two(c ?? 0, d);
}

function five(a: int, b: int, c: int, d: int, e?: int): int {
    return four(a, b, c, d) * 10 + (e ?? 0);
}

class Base {
    readonly total: int;

    constructor(a: int, b: int, c?: int, d?: int, e?: int) {
        this.total = five(a, b, c ?? 0, d ?? 0, e);
    }

    private addToTotal(value: int): int {
        return this.total + value;
    }

    score(a: int, b: int, c?: int, d?: int): int {
        return this.addToTotal(four(a, b, c, d));
    }
}

class Derived extends Base {
    constructor(a: int, b: int, c?: int, d?: int) {
        super(a, b, c, d);
    }

    override score(a: int, b: int, c?: int, d?: int): int {
        return 100000 + super.score(a, b, c, d);
    }
}

function markReceiver(value: Base): Base {
    mark(4);
    return value;
}

function pack(prefix: int, optional?: int, ...rest: int[]): string {
    return prefix + ":" + (optional ?? 0) + ":" + rest.join(",");
}

function collect(...items: FixedArray<int>): FixedArray<int> {
    return items;
}

function choose<T>(fallback: T, value?: T): T {
    return value ?? fallback;
}

function main(): void {
    arktest.assertEQ(five(mark(1), two(mark(2), mark(3)), four(mark(4), mark(5)), mark(6)), 483060);
    arktest.assertEQ(trace, 123456);

    trace = 0;
    arktest.assertEQ(new Base(mark(1), mark(2), mark(3), mark(4)).total, 12340);
    arktest.assertEQ(trace, 1234);

    trace = 0;
    const score = markReceiver(new Derived(mark(1), mark(2), mark(3))).score(mark(5), two(mark(6)), mark(7));
    arktest.assertEQ(score, 123370);
    arktest.assertEQ(trace, 1234567);

    trace = 0;
    arktest.assertEQ(pack(mark(1)), "1:0:");
    arktest.assertEQ(pack(mark(2), undefined, mark(3), two(mark(4), mark(5))), "2:0:3,45");
    arktest.assertEQ(pack(mark(6), mark(7), ...[8, 9]), "6:7:8,9");
    arktest.assertEQ(trace, 1234567);

    trace = 0;
    const items = collect(mark(1), two(mark(2), mark(3)), mark(4));
    arktest.assertEQ(trace, 1234);
    arktest.assertEQ(items[1], 23);
    const copy = collect(...items);
    copy[1] = 0;
    arktest.assertEQ(items[1], 23);
    arktest.assertFalse(collect() === collect());

    arktest.assertEQ(choose<string>("fallback", "given"), "given");
    arktest.assertEQ(choose<string>("fallback", undefined), "fallback");
    arktest.assertEQ(choose(42), 42);
}
