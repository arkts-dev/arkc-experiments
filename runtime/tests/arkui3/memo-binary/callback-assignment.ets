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

module memo_callback_assignment

import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
import { initCurrentStateManager, getCurrentStateManager, TestNode, testTick } from 'arkui.incremental.runtime';
import { StateContext } from 'arkui.incremental.runtime.state';

@memo
function choose(value: int, @memo callback?: (arg: int) => int): int {
    let saved = callback;
    if (value < 0) { saved = undefined; }
    if (saved === undefined) { return value + 1; }
    return saved(value);
}

@memo
function exercise(value: int): int {
    return choose(value, (arg: int): int => { return arg * 10; });
}

@memo_entry
function render(__memo_context: StateContext, __memo_id: int, value: int): int {
    return exercise(value);
}

function main(): void {
    initCurrentStateManager(true);
    const root = getCurrentStateManager().updatableNode<TestNode>(new TestNode(), (context: StateContext): void => {
        arktest.assertEQ(render(context, 101, 2), 20);
        arktest.assertEQ(render(context, 101, -3), -2);
    });
    testTick(root);
}
