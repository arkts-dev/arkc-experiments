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

import { initCurrentStateManager, getCurrentStateManager, mutableState, TestNode, testTick } from 'arkui.incremental.runtime';
import { StateContext } from 'arkui.incremental.runtime.state';
import { renderCached } from 'memo_cached_declaration';
import { cachedSingleRuns, cachedPairRuns } from 'memo_cached_provider';
import { undefinedReads } from 'memo_callbacks_producer';
import { renderComputed, checkComputed } from 'memo_computed_declaration';
import { renderPadded, renderExplicit, optionalRuns, invokeBinary, invokeNestedBinary, selected, again } from 'memo_entries';
import { invokeInferred, invokeText, callbackRuns, tracked, trackedRuns, conditional, conditionalRuns, perform, effectCount } from 'memo_inferred_entry';
import { invokeReference } from 'memo_method_reference';
import {
    checkDefaults, invokeColumn, invokeOmitted, invokeOwned, measurementRuns, ownedRuns,
    renderDefaults, renderSkipped, setOwnedOffset, twiceRuns
} from 'memo_owned_declaration';

function main(): void {
    initCurrentStateManager(true);
    // Initialize the provider's state outside the render.
    setOwnedOffset(0);
    let renders = 0;
    const pulse = mutableState<int>(0);
    const node = new TestNode();
    const root = getCurrentStateManager().updatableNode<TestNode>(node, (context: StateContext): void => {
        arktest.assertEQ(pulse.value, renders);
        arktest.assertTrue(selected(context, 23) === node);
        arktest.assertTrue(again(context, -7) === node);
        arktest.assertTrue(again(context, 7) === undefined);
        arktest.assertEQ(invokeInferred(context, 31), 42);
        arktest.assertEQ(invokeText(context, 31), "text");
        const n = renders < 2 ? 40 : 41;
        arktest.assertEQ(tracked(context, 51, n), n + 1);
        arktest.assertEQ(renderPadded(context, 121, 10), 36);
        arktest.assertEQ(renderExplicit(context, 131, 10), 136);
        arktest.assertEQ(invokeBinary(context, 101, n), 2 * n + 11);
        arktest.assertEQ(invokeNestedBinary(context, 111, n), n + 15);
        arktest.assertEQ(invokeOwned(context, 91, n), 2 * (n + (renders >= 3 ? 5 : 0)));
        arktest.assertEQ(invokeOmitted(context, 201, n), 2 * (n * 10 + 3));
        arktest.assertEQ(invokeColumn(context, 211, n), n * 100 + 8);
        arktest.assertEQ(measurementRuns(), 1);
        // The second render reruns both defaults and reuses the result.
        const pair = renderDefaults(context, 231, renders == 3);
        arktest.assertEQ(pair, renders < 2 ? 23 : (renders == 2 ? 34 : 45));
        // Changing only the skipped input keeps the cached result. A change to
        // either tracked input must read the current value of all three.
        const skipped = renderSkipped(context, 221, renders >= 3 ? 2 : 1, renders, renders >= 2 ? 5 : 4);
        arktest.assertEQ(skipped, renders < 2 ? 104 : (renders == 2 ? 125 : 235));
        // The pair is first called on the second render. The provider checks
        // that all three callbacks keep their identity on later renders.
        arktest.assertEQ(renderCached(context, 151, renders), renders == 0 ? 7 : 49 + 3 * renders);
        arktest.assertEQ(cachedSingleRuns(), renders + 1);
        arktest.assertEQ(cachedPairRuns(), renders);
        // The second argument is first read on the third render.
        arktest.assertEQ(conditional(context, 61, renders >= 2, renders), renders >= 2 ? renders : 0);
        perform(context, 71, renders < 2);
        arktest.assertEQ(effectCount(), renders < 2 ? 1 : 3);
        checkComputed(renderComputed(context, 191, renders < 3 ? 4 : 5, renders - 1), renders);
        arktest.assertEQ(invokeReference(context, renders >= 2), 42);
        renders++;
    });
    testTick(root);
    arktest.assertEQ(renders, 1);
    arktest.assertEQ(optionalRuns(), 6);
    arktest.assertEQ(undefinedReads(), 2);
    arktest.assertEQ(twiceRuns(), 3);
    arktest.assertEQ(ownedRuns(), 1);
    arktest.assertEQ(callbackRuns(), 1);
    pulse.value = 1;
    testTick(root);
    arktest.assertEQ(renders, 2);
    arktest.assertEQ(twiceRuns(), 3);
    arktest.assertEQ(ownedRuns(), 1);
    arktest.assertEQ(trackedRuns(), 1);
    arktest.assertEQ(conditionalRuns(), 1);
    pulse.value = 2;
    testTick(root);
    arktest.assertEQ(renders, 3);
    arktest.assertEQ(twiceRuns(), 6);
    arktest.assertEQ(ownedRuns(), 2);
    arktest.assertEQ(trackedRuns(), 2);
    arktest.assertEQ(conditionalRuns(), 2);
    setOwnedOffset(5);
    pulse.value = 3;
    testTick(root);
    arktest.assertEQ(renders, 4);
    checkDefaults();
    // Argument evaluation still runs when the callback reads its cached result.
    arktest.assertEQ(optionalRuns(), 6);
    arktest.assertEQ(undefinedReads(), 8);
    arktest.assertEQ(twiceRuns(), 7);
    arktest.assertEQ(ownedRuns(), 3);
    arktest.assertEQ(trackedRuns(), 2);
    arktest.assertEQ(conditionalRuns(), 3);
    arktest.assertEQ(callbackRuns(), 1);
}
