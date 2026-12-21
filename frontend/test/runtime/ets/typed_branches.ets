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

module typed_branches

let order: int = 0;
function record(value: int): int {
    order = order * 10 + value;
    return value;
}
function condition(marker: int, value: boolean): boolean {
    record(marker);
    return value;
}

function choose(early: boolean, alternate: boolean, value: int | undefined): int {
    let result: int = 0;
    if (condition(1, early)) {
        const prefix = record(2);
        if (value === undefined) {
            const missing = record(3);
            return prefix + missing;
        } else {
            const present = record(value);
            return prefix + present;
        }
    } else {
        const prefix = record(5);
        if (condition(6, alternate)) {
            const first = record(7);
            result = prefix + first;
        } else {
            const second = record(8);
            result = prefix + second;
        }
    }
    record(9);
    return result;
}

function check(early: boolean, alternate: boolean, value: int | undefined, expected: int, effects: int): void {
    order = 0;
    arktest.assertEQ(choose(early, alternate, value), expected);
    arktest.assertEQ(order, effects);
}

function main(): void {
    check(true, false, undefined, 5, 123);
    check(true, true, 4, 6, 124);
    check(false, true, undefined, 12, 15679);
    check(false, false, 4, 13, 15689);
}
