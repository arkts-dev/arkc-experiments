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

function branch(flag: boolean, input: string | null): int {
    let value: string | null = input;
    let stable: string | null = 'stable';
    if (flag) {
        value = 'left';
        arktest.assertEQ(value.length, 4);
    } else {
        value = 'right';
        arktest.assertEQ(value.length, 5);
    }
    // Both branches add value to the snapshot; stable survives unchanged.
    return value.length + stable.length;
}

function terminatingBranch(flag: boolean, value: string | null): int {
    if (value === null) {
        return 0;
    }
    if (flag) {
        return value.length;
    }
    const result = flag ? value.length + 1 : value.length + 2;
    return result;
}

function loopExit(limit: int): int {
    let value: string | null = 'before';
    let count = 0;
    while (count < limit) {
        ++count;
        if (count == 2) {
            value = 'break';
            break;
        }
        value = 'iteration';
    }
    return value === null ? 0 : value.length;
}

function main(): void {
    arktest.assertEQ(branch(true, null), 10);
    arktest.assertEQ(branch(false, 'input'), 11);
    arktest.assertEQ(terminatingBranch(true, 'cast'), 4);
    arktest.assertEQ(terminatingBranch(false, 'cast'), 6);
    arktest.assertEQ(terminatingBranch(false, null), 0);
    arktest.assertEQ(loopExit(0), 6);
    arktest.assertEQ(loopExit(1), 9);
    arktest.assertEQ(loopExit(3), 5);
}
