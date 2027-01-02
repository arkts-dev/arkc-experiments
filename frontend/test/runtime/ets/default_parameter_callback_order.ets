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

module default_parameter_callback_order;

let order = 0;

function record(digit: int, value: int): int {
    order = order * 10 + digit;
    return value;
}

function callWithDefaults(
    base: int = record(1, 3),
    callback: (value: int) => int = (value: int): int => record(4, base + value),
    value: int = record(2, base + 2)
): int {
    record(3, 0);
    return callback(value);
}

const outer: int = 6;

function fromScope(first: int = outer, second: int = first + 1): int {
    let outer: int = 20;
    return second + outer;
}

function main(): void {
    arktest.assertEQ(fromScope(), 27);
    arktest.assertEQ(fromScope(10), 31);
    arktest.assertEQ(fromScope(undefined, 2), 22);
    arktest.assertEQ(callWithDefaults(), 8);
    arktest.assertEQ(order, 1234);

    order = 0;
    arktest.assertEQ(callWithDefaults(undefined, undefined, record(9, 20)), 23);
    arktest.assertEQ(order, 9134);

    order = 0;
    arktest.assertEQ(callWithDefaults(record(8, 10), (value: int): int => record(5, value + 100)), 112);
    arktest.assertEQ(order, 8235);
}
