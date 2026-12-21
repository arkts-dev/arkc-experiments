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

function nested(n: int): int {
    let i = 0;
    let trace = 0;
    outer: while (i < n) {
        ++i;
        let j = 0;
        do {
            ++j;
            if (i == 2) { continue outer; }
            if (i == 4) { break outer; }
            if (j == 2) { break; }
            trace = trace * 10 + i;
        } while (j < 3);
    }
    return trace;
}

function bottomTest(n: int): int {
    let i = 0;
    let sum = 0;
    do {
        if (i == 1) { continue; }
        sum = sum + i;
    } while (++i < n);
    return sum;
}

function counted(n: int): int {
    let trace = 0;
    outer: for (let i = 1; i <= n; ++i) {
        for (let j = 1; ; ++j) {
            if (i == 2) { continue outer; }
            if (j == 2) { break; }
            trace = trace * 10 + i;
        }
    }
    {
        let i = 4;
        trace = trace * 10 + i;
    }
    return trace;
}

function main(): void {
    arktest.assertEQ(counted(3), 134);
    arktest.assertEQ(nested(0), 0);
    arktest.assertEQ(nested(5), 13);
    arktest.assertEQ(bottomTest(4), 5);
}
