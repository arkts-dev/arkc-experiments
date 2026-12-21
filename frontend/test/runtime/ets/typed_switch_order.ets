/**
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

module typed_switch_order

let trace: int = 0;
function digit(value: int): int {
    trace = trace * 10 + value;
    return value;
}
function tag(value: int): int { digit(1); return value; }
function third(fail: boolean): int {
    digit(3);
    if (fail) { throw new Error("case test"); }
    return 3;
}

function ordered(value: int, fail: boolean): int {
    trace = 0;
    switch (tag(value)) {
        // @SuppressWarnings("W0020")
        case digit(2): digit(5);
        // @SuppressWarnings("W0020")
        default: digit(6);
        case third(fail): digit(7); break;
        case digit(4): digit(8);
    }
    return trace;
}

function defaultFirst(value: int): int {
    switch (value) {
        default: return 10;
        case 5: return 20;
    }
}

function savedTag(value: int): int {
    switch (value) {
        case (value = 7): return 1;
        case 5: return 2;
        default: return value;
    }
}

function compare<T extends long>(key: T, real: double): int {
    switch (key) {
        case real: return 1;
        case 9007199254740993: return 2;
        default: return 3;
    }
}

function main(): void {
    arktest.assertEQ(compare<long>(9007199254740993, 9007199254740992.0), 2);
    arktest.assertEQ(compare<long>(9007199254740992, 9007199254740992.0), 1);
    arktest.assertEQ(savedTag(7), 1);
    arktest.assertEQ(savedTag(5), 2);
    arktest.assertEQ(savedTag(4), 7);
    // Matching the first case bypasses the throwing test, then falls
    // through the bodies of both the default and the following case.
    arktest.assertEQ(ordered(2, true), 12567);
    arktest.assertEQ(ordered(3, false), 1237);
    arktest.assertEQ(ordered(4, false), 12348);
    arktest.assertEQ(ordered(9, false), 123467);
    arktest.expectThrow(() => { ordered(9, true); });
    arktest.assertEQ(trace, 123);
    arktest.assertEQ(defaultFirst(5), 20);
    arktest.assertEQ(defaultFirst(4), 10);
}
