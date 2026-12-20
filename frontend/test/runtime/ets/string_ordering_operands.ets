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

module string_ordering_operands

type Word = string;
let trace: int = 0;

function mark(index: int, value: Word): Word {
    trace = trace * 10 + index;
    return value;
}

function less(left: Word, right: Word): boolean {
    return mark(1, left) < mark(2, right);
}

function atLeast<T extends string>(left: T, right: T): boolean {
    return left >= right;
}

function branch(left: Word | undefined, right: Word): int {
    if (left !== undefined && mark(1, left) <= mark(2, right)) {
        return 1;
    }
    return 0;
}

function main(): void {
    arktest.assertTrue(less("ant", "bee"));
    arktest.assertFalse(less("bee", "bee"));
    arktest.assertEQ(trace, 1212);

    trace = 0;
    arktest.assertEQ(branch(undefined, "bee"), 0);
    arktest.assertEQ(trace, 0);
    arktest.assertEQ(branch("bee", "bee"), 1);
    arktest.assertEQ(branch("cat", "bee"), 0);
    arktest.assertEQ(trace, 1212);

    arktest.assertTrue(atLeast<string>("bee", "bee"));
    arktest.assertFalse(atLeast<string>("ant", "bee"));
    const left = mark(3, "cat");
    const right = mark(4, "bee");
    arktest.assertTrue(left > right);
    arktest.assertFalse(right > left);
    arktest.assertFalse(left == right);
}
