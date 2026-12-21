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

module memo_callable_client

import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
import { initCurrentStateManager, getCurrentStateManager, mutableState, TestNode, testTick } from 'arkui.incremental.runtime';
import { StateContext } from 'arkui.incremental.runtime.state';
import {
    allocationCount, apply, callbackRuns, capture, changeDefault, checkCaptureEffects, choose, missing, missingCount,
    optionalArgumentCount, render, renderLocals, renderNested, renderOptional
} from 'memo_callable_provider';

function join(value: string, suffix: string): string { return value + suffix; }

@memo
function draw(value: string): string {
    return apply(value, (text: string): string => { return join(text, "?"); });
}

@memo_entry
function renderImported(__memo_context: StateContext, __memo_id: int, value: string): string {
    return draw(value);
}

@memo
function applyOptionalImported(value: int): int {
    const present = choose(value, (arg: int): int => { return arg * 100; });
    const omitted = choose(value);
    const explicit = choose(value, missing());
    return present + omitted + explicit;
}

@memo_entry
function renderOptionalImported(__memo_context: StateContext, __memo_id: int, value: int): int {
    return applyOptionalImported(value);
}

@memo
function defaultCapture(step: int): int {
    return step < 0 ? capture(2, 7, 9) : capture(2);
}

@memo_entry
function renderDefaultCapture(__memo_context: StateContext, __memo_id: int, step: int): int {
    return defaultCapture(step);
}

function main(): void {
    initCurrentStateManager(true);
    const pulse = mutableState<int>(0);
    let renders = 0;
    const root = getCurrentStateManager().updatableNode<TestNode>(new TestNode(), (context: StateContext): void => {
        const value = pulse.value < 2 ? "a" : "b";
        arktest.assertEQ(render(context, 211, value), value + "!!");
        arktest.assertEQ(renderImported(context, 223, value), value + "?");
        arktest.assertEQ(callbackRuns(), pulse.value < 2 ? 2 : 4);
        const localInput = pulse.value < 2 ? 5 : 6;
        arktest.assertEQ(renderLocals(context, 307, -1), -1);
        arktest.assertEQ(renderLocals(context, 311, localInput), pulse.value < 2 ? 711 : 812);
        arktest.assertEQ(allocationCount(), pulse.value < 2 ? 1 : 2);
        arktest.assertEQ(renderNested(context, 337, localInput), localInput + 10);
        arktest.assertEQ(renderOptional(context, 401, localInput), localInput * 1034 + 11);
        arktest.assertEQ(renderOptionalImported(context, 411, localInput), localInput * 102 + 2);
        arktest.assertEQ(missingCount(), pulse.value < 2 ? 2 : 4);
        arktest.assertEQ(optionalArgumentCount(), pulse.value < 2 ? 2 : 4);
        const step = pulse.value;
        arktest.assertEQ(renderDefaultCapture(context, 509, step), step < 2 ? 333 : 445);
        checkCaptureEffects(step + 1, step < 2 ? 1 : 2);
        if (step == 2) {
            arktest.assertEQ(renderDefaultCapture(context, 509, -1), 711);
            checkCaptureEffects(3, 3);
        }
        ++renders;
    });
    testTick(root);
    pulse.value = 1;
    testTick(root);
    changeDefault();
    pulse.value = 2;
    testTick(root);
    arktest.assertEQ(renders, 3);
}
