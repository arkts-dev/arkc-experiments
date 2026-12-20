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

/*---
files: ['./library.ets']
---*/

module typed_calls

import { keep, select } from "./library";

function forwarded(value: int): int {
    const saved = value;
    return keep<int>(saved);
}

function selected(value: string): string {
    const saved = keep<string>(value);
    return select(saved);
}

function absent(value: undefined): undefined {
    return value;
}

let order = 0;

function record(value: int): int {
    order = order * 10 + value;
    return value;
}

function combine(left: int, right: int): int {
    return left + right;
}

function nested(first: int, second: int): int {
    return combine(record(first), record(second));
}

function main(): void {
    arktest.assertEQ(nested(3, 5), 8);
    arktest.assertEQ(order, 35);
    arktest.assertTrue(absent(undefined) === undefined);
    arktest.assertEQ(forwarded(23456), 23456);
    arktest.assertEQ(selected("input"), "string");
}
