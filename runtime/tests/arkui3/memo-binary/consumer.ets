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

module memo_callbacks_consumer

import { Service, Visible } from 'memo_inferred_reexport';
import { read } from 'memo_plain';
import { defaultEvaluations, produced } from 'memo_callbacks_producer';
import { initCurrentStateManager, TestNode, testTick } from 'arkui.incremental.runtime';
import { __context } from 'arkui.incremental.runtime.internals';
import { contextNode } from 'arkui.incremental.runtime.memo.node';

function offset(): int {
    return 11;
}

function main(): void {
    arktest.assertEQ(read(), 17);
    initCurrentStateManager(true);
    const delta = offset();
    let renders = 0;
    const root = TestNode.create((node): void => {
        arktest.assertTrue(contextNode<TestNode>() === node);
        __context();
        const context = __context();
        arktest.assertTrue(context === __context());
        // Source imports infer the inherited callback's return from its body.
        const service: Visible = new Service();
        arktest.assertEQ(service.callback(), 7);
        arktest.assertEQ(produced(), 20);
        arktest.assertEQ(produced(29), 32);
        arktest.assertEQ(produced(undefined), 20);
        arktest.assertEQ(produced(32, (value: int) => value + delta), 43);
        renders++;
    });
    testTick(root);
    arktest.assertEQ(renders, 1);
    arktest.assertEQ(defaultEvaluations(), 2);
}
