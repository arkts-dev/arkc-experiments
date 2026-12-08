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

class Counter { count: int = 0; }

function stop(): never { throw new Error("stopped"); }

function checkedExit(value: Object, count: int): int {
    if (value instanceof Counter) {
        while (count-- > 0) {
            value.count++;
        }
    }
    stop();
}

function noCallback(): void {}

function followingBlock(value: Object, count: int): int {
    if (value instanceof Counter) {
        while (count-- > 0) {
            value.count++;
        }
    }
    noCallback();
    { return 7; }
}

function selectedResult(value: Object, count: int, replace: boolean) {
    if (value instanceof Counter) {
        while (count-- > 0) {
            value.count++;
        }
    }
    try {
        if (replace) { return "discarded"; }
        return 7;
    } finally {
        if (replace) { return 9; }
    }
}

function main() {
    const value = new Counter();
    let stopped = false;
    try {
        checkedExit(value, 2);
    } catch (error) {
        stopped = true;
    }
    arktest.assertTrue(stopped);
    arktest.assertEQ(value.count, 2);
    arktest.assertEQ(followingBlock(value, 1), 7);
    arktest.assertEQ(value.count, 3);
    const first: int = selectedResult(value, 1, false);
    const second: int = selectedResult(value, 1, true);
    arktest.assertEQ(first, 7);
    arktest.assertEQ(second, 9);
    arktest.assertEQ(value.count, 5);
}
