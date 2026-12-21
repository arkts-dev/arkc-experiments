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

module memo_entries

import { renderOptional } from 'memo_callbacks_producer';
import { optionalValue, selectedValue, twice } from 'memo_owned_declaration';
import { memo, memo_entry } from 'arkui.incremental.runtime.annotations';
import { StateContext } from 'arkui.incremental.runtime.state';
import { memoEntry1 } from 'arkui.incremental.runtime.memo.entry';
import { contextNode } from 'arkui.incremental.runtime.memo.node';
import { TestNode } from 'arkui.incremental.runtime.memo.testing';

@memo_entry
export function invokeBinary(__memo_context: StateContext, __memo_id: int, n: int): int {
    return twice(selectedValue<int>(n)) + optionalValue() + optionalValue(selectedValue<string>("present"));
}

@memo_entry
export function invokeNestedBinary(__memo_context: StateContext, __memo_id: int, n: int): int {
    const left = n + 7;
    const right = n - 4;
    return memoEntry1<int, int>(__memo_context, __memo_id, (value: int): int => {
        return twice(value) + left - 2 * right;
    }, n);
}

@memo
function currentNode(): TestNode { return contextNode<TestNode>(1, "selected"); }

@memo_entry
export function selected(__memo_context: StateContext, __memo_id: int): TestNode {
    contextNode<TestNode>();
    const node = currentNode();
    return node;
}

function identity(value: TestNode): TestNode { return value; }

@memo_entry
export function again(__memo_context: StateContext, __memo_id: int): TestNode | undefined {
    return __memo_id < 0 ? identity(contextNode<TestNode>(1)) : undefined;
}

let runs = 0;
function record(value: int): int { ++runs; return value; }
export function optionalRuns(): int { return runs; }

@memo_entry
export function renderPadded(__memo_context: StateContext, __memo_id: int, bias: int): int {
    return renderOptional(__memo_context, __memo_id, (value: int): int => record(value + bias));
}

@memo_entry
export function renderExplicit(__memo_context: StateContext, __memo_id: int, bias: int): int {
    return renderOptional(__memo_context, __memo_id, (value: int, extra?: string): int => {
        return record(value + bias + (extra === undefined ? 0 : 100));
    });
}
