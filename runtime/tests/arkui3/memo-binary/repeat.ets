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

module memo_repeat

import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
import { getCurrentStateManager, initCurrentStateManager, mutableState, RepeatByArray, TestNode, testTick } from 'arkui.incremental.runtime';
import { StateContext } from 'arkui.incremental.runtime.state';

let order = 0;

function record(value: int): void {
    order = order * 10 + value;
}

@memo
function rows(values: Array<int>): void {
    RepeatByArray(values, (value: int, index: int): int => index, (value: int, index: int): void => {
        record(value);
    });
}

@memo_entry
function invoke(__memo_context: StateContext, __memo_id: int, values: Array<int>): void {
    rows(values);
}

function main(): void {
    initCurrentStateManager(true);
    const list = mutableState<Array<int>>([3, 5]);
    const root = getCurrentStateManager().updatableNode<TestNode>(new TestNode(), (context: StateContext): void => {
        invoke(context, 101, list.value);
    });
    testTick(root);
    arktest.assertEQ(order, 35);
    list.value = [3, 5, 7];
    testTick(root);
    arktest.assertEQ(order, 357);
}
