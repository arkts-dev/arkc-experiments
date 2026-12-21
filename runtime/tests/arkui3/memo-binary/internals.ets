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

module memo_internals

import { memo, memo_entry, memo_intrinsic } from 'arkui.incremental.runtime.annotations';
import { __id as actualId } from 'arkui.incremental.runtime.internals';
import * as runtime from 'arkui.incremental.runtime.internals';
import { getCurrentStateManager, initCurrentStateManager, TestNode, testTick } from 'arkui.incremental.runtime';
import { StateContext } from 'arkui.incremental.runtime.state';

function __id(): int { return 73; }

@memo_intrinsic
function pair(expected: StateContext): int {
    arktest.assertEQ(runtime.__context(), expected);
    arktest.assertEQ(__id(), 73);
    return actualId() + runtime.__key();
}

@memo
function cached(expected: StateContext): int {
    arktest.assertEQ(runtime.__context(), expected);
    return pair(expected);
}

@memo_entry
function invoke(__memo_context: StateContext, __memo_id: int): int {
    return cached(__memo_context);
}

function main(): void {
    initCurrentStateManager(true);
    const root = getCurrentStateManager().updatableNode<TestNode>(new TestNode(), (context: StateContext): void => {
        const first = invoke(context, 101);
        const second = invoke(context, 118);
        arktest.assertEQ(second - first, 17);
    });
    testTick(root);
}
