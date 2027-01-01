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

function read(x: string | undefined): string {
    const present = x !== undefined;
    if (present) { return x; }
    x = "default";
    return x;
}

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function replaceBetweenTestAndRead(x: string | undefined, change: boolean): int {
    const present = x !== undefined;
    if (present) {
        if (change) { x = undefined; }
        return select(x);
    }
    return 0;
}

function replaceBetweenTestAndCopy(x: string | undefined): int {
    const initial = x !== undefined;
    x = undefined;
    const saved = initial;
    return saved ? select(x) : 0;
}

function exitAfterTest(x: string | undefined, repeat: boolean): int {
    while (true) {
        if (x === undefined) { return 0; }
        if (!repeat) { break; }
        repeat = false;
        x = undefined;
    }
    return select(x);
}

function exitBeforeTest(x: string | undefined, skip: boolean): int {
    while (true) {
        if (skip) { break; }
        if (x === undefined) { return 0; }
        break;
    }
    return select(x);
}

function exitThroughFinally(x: string | undefined, replace: boolean): int {
    while (true) {
        if (x === undefined) { return 0; }
        try {
            if (replace) { break; }
        } finally {
            if (replace) { x = undefined; }
        }
        break;
    }
    return select(x);
}

function main() {
    arktest.assertEQ(read("v"), "v");
    arktest.assertEQ(read(undefined), "default");
    arktest.assertEQ(replaceBetweenTestAndRead("v", true), 2);
    arktest.assertEQ(replaceBetweenTestAndRead(undefined, false), 0);
    arktest.assertEQ(replaceBetweenTestAndCopy("v"), 2);
    arktest.assertEQ(exitAfterTest("v", false), 1);
    arktest.assertEQ(exitAfterTest("v", true), 0);
    arktest.assertEQ(exitBeforeTest("v", false), 2);
    arktest.assertEQ(exitBeforeTest(undefined, true), 2);
    arktest.assertEQ(exitThroughFinally("v", false), 2);
    arktest.assertEQ(exitThroughFinally("v", true), 2);
}
