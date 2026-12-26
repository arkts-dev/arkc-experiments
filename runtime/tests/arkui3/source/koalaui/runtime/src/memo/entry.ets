/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { memo, memo_entry } from '../annotations'
import { RuntimeProfiler } from '../common/RuntimeProfiler'
import { getCurrentStateManager } from '../manager'
import { __memo_context_type, __memo_id_type, ComputableState, StateContext, StateManager } from '../state'
import { CallsiteID, IncrementalNode } from '../tree/IncrementalNode'

/**
 * Creates a memoized composition root for incremental tree building.
 * @param node - a root node for the composition
 * @param update - a memo-function to build and update the composition
 * @returns a computable state containing the given node as the composition root
 */
export function memoRoot<Node extends IncrementalNode>(
    node: Node,
    @memo()
    update: (node: Node) => void,
    manager?: StateManager
): ComputableState<Node> {
    return memoRootEx<Node>(0, node, update, manager)
}

/**
 * Creates a memoized composition root with an explicit callsite ID.
 * @param node - a root node for the composition
 * @param update - a memo-function to build and update the composition
 * @returns a computable state containing the given node as the composition root
 */
export function memoRootEx<Node extends IncrementalNode>(
    id: CallsiteID,
    node: Node,
    @memo()
    update: (node: Node) => void,
    manager: StateManager = getCurrentStateManager()
): ComputableState<Node> {
    return manager.updatableNode<Node>(node, (context: StateContext) => {
        RuntimeProfiler.instance?.buildRootEnter()
        memoEntry1<Node, void>(context, id, update, node)
        RuntimeProfiler.instance?.buildRootExit()
    })
}

/**
 * This is where regular code can enter the memo realm.
 * This function allows to run a memo function in a non-memo context.
 * @internal
 */
@memo_entry()
export function memoEntry<R>(
    __memo_context: __memo_context_type,
    __memo_id: __memo_id_type,
    @memo()
    entry: () => R,
): R {
    return entry()
}

/**
 * This is where regular code can enter the memo realm.
 * This function allows to run a memo function in a non-memo context.
 * @internal
 */
@memo_entry()
export function memoEntry1<T, R>(
    __memo_context: __memo_context_type,
    __memo_id: __memo_id_type,
    @memo()
    entry: (arg: T) => R,
    arg: T,
): R {
    return entry(arg)
}

/**
 * This is where regular code can enter the memo realm.
 * This function allows to run a memo function in a non-memo context.
 * @internal
 */
@memo_entry()
export function memoEntry2<T1, T2, R>(
    __memo_context: __memo_context_type,
    __memo_id: __memo_id_type,
    @memo()
    entry: (arg1: T1, arg2: T2) => R,
    arg1: T1,
    arg2: T2,
): R {
    return entry(arg1, arg2)
}
