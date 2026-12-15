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

type Pair = [int, int];
let order: int = 0;
function pair(...values: Pair): int {
    let result = values[1];
    values[0] = 99;
    return result;
}
class Holder {
    readonly pair: Pair;
    constructor(...values: Pair) { this.pair = values; }
}
function applyPair(value: (...values: Pair) => int, values: Pair): int { return value(...values); }
function empty(...values: []): int { return 42; }
function applyEmpty(value: (...values: []) => int, values: []): int { return value(...values); }
function optional(head?: int, ...values: []): int { return head === undefined ? 42 : head; }
function applyOptional(value: (head?: int, ...values: []) => int, values: []): int {
    return value(undefined, ...values);
}
function select(value: (...values: Pair) => int): (...values: Pair) => int {
    order = order * 10 + 1;
    return value;
}
function argumentsTuple(): Pair {
    order = order * 10 + 2;
    return [1, 2];
}
function applyWithEffects(value: (...values: Pair) => int): int { return select(value)(...argumentsTuple()); }
function main(): void {
    let values: Pair = [1, 2];
    arktest.assertEQ(pair(...values), 2);
    arktest.assertEQ(values[0], 1);
    const holder = new Holder(...values);
    holder.pair[0] = 77;
    arktest.assertEQ(values[0], 1);
    arktest.assertEQ(applyPair(pair, values), 2);
    arktest.assertEQ(values[0], 1);
    arktest.assertEQ(applyEmpty(empty, []), 42);
    arktest.assertEQ(applyOptional(optional, []), 42);
    arktest.assertEQ(applyWithEffects(pair), 2);
    arktest.assertEQ(order, 12);
}
