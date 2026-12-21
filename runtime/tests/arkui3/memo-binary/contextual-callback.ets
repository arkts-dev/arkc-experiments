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

module memo_contextual_callback

import { initCurrentStateManager, getCurrentStateManager, mutableState, TestNode, testTick } from 'arkui.incremental.runtime';
import { StateContext } from 'arkui.incremental.runtime.state';
import { memo } from 'arkui.incremental.runtime.annotations';
import { MeasureBase, run, runMeasure, measure, measurementCount, measurementValue } from 'memo_method_reference_provider';

class Measure extends MeasureBase {
    override width(): int { return 2; }
}

@memo
function twice(n: int): int { return n * 2; }

function render(context: StateContext, value: int, width: int, height: int): void {
    arktest.assertEQ(run(context, twice), 82);
    const horizontal = width;
    const vertical = height;
    runMeasure((n: int) => measure(n, horizontal, vertical), context, value);
}

function main(): void {
    initCurrentStateManager(true);
    const tick = mutableState<int>(0);
    const root = getCurrentStateManager().updatableNode<TestNode>(new TestNode(), (context: StateContext): void => {
        render(context, tick.value < 2 ? 40 : 41, new Measure().width(), 7);
    });
    testTick(root);
    arktest.assertEQ(measurementValue(), 4027);
    arktest.assertEQ(measurementCount(), 1);
    tick.value = 1;
    testTick(root);
    arktest.assertEQ(measurementCount(), 1);
    tick.value = 2;
    testTick(root);
    arktest.assertEQ(measurementValue(), 4127);
    arktest.assertEQ(measurementCount(), 2);
}
