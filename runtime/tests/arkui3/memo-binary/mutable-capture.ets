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

module memo_mutable_capture

import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
import { getCurrentStateManager, initCurrentStateManager, TestNode, testTick } from 'arkui.incremental.runtime';
import { StateContext } from 'arkui.incremental.runtime.state';

@memo
function count(initial: int): int {
    const seed = (): int => { return initial; };
    let value = seed();
    const add = (n: int): void => { value += n; };
    const read = (): int => { return value; };
    add(2);
    const first = read();
    add(4);
    return first * 100 + read();
}

@memo_entry
function run(__memo_context: StateContext, __memo_id: int, initial: int): int {
    return count(initial);
}

function main(): void {
    initCurrentStateManager(true);
    const root = getCurrentStateManager().updatableNode<TestNode>(new TestNode(), (context: StateContext): void => {
        arktest.assertEQ(run(context, 331, 5), 711);
    });
    testTick(root);
}
