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

enum Value { FIRST = 3, SECOND = 7 }
let reads = 0;
function readValue(): Value { reads++; return Value.SECOND; }
function choose(flag: boolean): number { return flag ? readValue() : 0.5; }
function consume(value: number, callback: () => number): number { return value + callback(); }
function greater(left: Value, right: Value): boolean { return left.valueOf() > right.valueOf(); }
function ordinal(value: Value): int {
    switch (value) {
        case Value.FIRST: return 1;
        case Value.SECOND: return 2;
        default: return 0;
    }
}
arktest.assertEQ(choose(true), 7);
arktest.assertEQ(choose(false), 0.5);
arktest.assertEQ(reads, 1);
arktest.assertEQ(consume(readValue(), () => 0.25), 7.25);
arktest.assertEQ(reads, 2);
arktest.assertEQ(readValue() | 8, 15);
arktest.assertEQ(reads, 3);
arktest.assertEQ(ordinal(readValue()), 2);
arktest.assertEQ(reads, 4);
arktest.assertTrue(greater(Value.SECOND, Value.FIRST));
arktest.assertFalse(greater(Value.FIRST, Value.SECOND));
function select(value: byte | string): int { return 1; }
function select(value: int | string): int { return 2; }
function conditionalCall(flag: boolean, value: Value): int {
    return select(flag ? value : "fallback");
}
arktest.assertEQ(conditionalCall(true, Value.SECOND), 2);
arktest.assertEQ(conditionalCall(false, Value.SECOND), 2);
