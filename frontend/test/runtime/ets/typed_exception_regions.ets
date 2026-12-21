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

module typed_exception_regions

let trace: int = 0;
function mark(step: int): int {
    trace = trace * 10 + step;
    return trace;
}

function returnThroughFinally(replace: boolean): int {
    trace = 0;
    try {
        try {
            return mark(1);
        } finally {
            if (replace) { return mark(2); }
            mark(3);
        }
    } finally {
        mark(4);
    }
}

function handleAndClean(fail: boolean): int {
    trace = 0;
    try {
        mark(1);
        if (fail) { throw new RangeError("range"); }
    } catch (e) {
        arktest.assertEQ(e.message, "range");
        mark(2);
    } finally {
        mark(3);
    }
    return trace;
}

function jumpAndClean(): int {
    trace = 0;
    outer: for (let i: int = 0; i < 2; ++i) {
        try {
            while (true) {
                try {
                    if (i == 0) { continue outer; }
                    break;
                } finally {
                    mark(5);
                }
            }
            break outer;
        } finally {
            mark(7);
        }
    }
    return trace;
}

function throwingCleanup(): int {
    trace = 0;
    try {
        try {
            throw new RangeError("first");
        } finally {
            mark(1);
            throw new Error("replacement");
        }
    } catch (e) {
        arktest.assertEQ(e.message, "replacement");
        return mark(2);
    }
}

function main(): void {
    arktest.assertEQ(returnThroughFinally(false), 1);
    arktest.assertEQ(trace, 134);
    arktest.assertEQ(returnThroughFinally(true), 12);
    arktest.assertEQ(trace, 124);
    arktest.assertEQ(handleAndClean(true), 123);
    arktest.assertEQ(handleAndClean(false), 13);
    arktest.assertEQ(jumpAndClean(), 5757);
    arktest.assertEQ(throwingCleanup(), 12);
}
