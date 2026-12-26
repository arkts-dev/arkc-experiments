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

module arkui.incremental.runtime.memo.testing

import { StateContext } from 'arkui.incremental.runtime.state';
import { memo } from 'arkui.incremental.runtime.annotations';
import { memoEntry1 } from 'arkui.incremental.runtime.memo.entry';

export class TestNode {
    draw: () => void = () => {};

    static create(@memo render: (node: TestNode) => void): TestNode {
        const node = new TestNode();
        const context = new StateContext();
        context.node = node;
        node.draw = () => { memoEntry1<TestNode, void>(context, 1, render, node); };
        return node;
    }
}
