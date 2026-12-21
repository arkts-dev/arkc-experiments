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

module memo_entry_client

import { initCurrentStateManager, getCurrentStateManager, TestNode, testTick } from 'arkui.incremental.runtime';
import { StateContext } from 'arkui.incremental.runtime.state';
import { selected, again } from 'memo_entries';

function main(): void {
    initCurrentStateManager(true);
    let renders = 0;
    const node = new TestNode();
    const root = getCurrentStateManager().updatableNode<TestNode>(node, (context: StateContext): void => {
        arktest.assertTrue(selected(context, 23) === node);
        arktest.assertTrue(again(context, -7) === node);
        renders++;
    });
    testTick(root);
    arktest.assertEQ(renders, 1);
}
