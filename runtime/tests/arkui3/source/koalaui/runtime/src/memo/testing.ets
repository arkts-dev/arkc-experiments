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

import { memo, memo_intrinsic } from '../annotations'
import { Disposable } from '../common/Disposable'
import { getCurrentStateManager } from '../manager'
import { __memo_context_type, __memo_id_type, ComputableState, ReadableState, StateManager } from '../state'
import { CallsiteID, IncrementalNode } from '../tree/IncrementalNode'
import { ReadonlyTreeNode, toNodeHierarchy } from '../tree/ReadonlyTreeNode'
import { memoRoot } from './entry'
import { NodeAttach } from './node'

/** @internal */
export class TestNode extends IncrementalNode {
    content: string

    constructor(kind: int = 1, content: string = '<UNDEFINED>') {
        super(kind)
        this.content = content
    }

    toString(): string {
        return this.content
    }

    static create(
        @memo()
        content: (node: TestNode) => void
    ): ComputableState<TestNode> {
        return memoRoot(new TestNode(), content)
    }

    @memo_intrinsic()
    static attach(
        @memo()
        content: (node: TestNode) => void
    ): void {
        NodeAttach((): TestNode => new TestNode(), content)
    }

}

/* parent node that has a Reusable pool */
export class ReusableTestNode extends TestNode {
    constructor() {
        super()
    }

    reusePool: Map<string, Array<Disposable>> = new Map<string, Array<Disposable>>()

    override reuse(reuseKey: string, id: CallsiteID): Disposable | undefined {
        const scopes = this.reusePool.get(reuseKey)
        return scopes?.pop()
    }

    override recycle(reuseKey: string, child: Disposable, id: CallsiteID): boolean {
        let scopes = this.reusePool.get(reuseKey)
        if (!scopes) {
            scopes = new Array<Disposable>()
            this.reusePool.set(reuseKey, scopes)
        }
        scopes.push(child)
        return true
    }

    override dispose(): void {
        super.dispose()
        for (const scopes of this.reusePool.values()) {
            for (const scope of scopes) {
                scope.dispose()
            }
        }
        this.reusePool.clear()
    }
}

/** @internal */
export function testRoot(
    @memo()
    content: (node: TestNode) => void
): ComputableState<TestNode> {
    const root = TestNode.create(content)
    root.value
    return root
}

/** @internal */
export function testUpdate(withCallbacks: boolean = true, manager: StateManager = getCurrentStateManager()): int {
    if (withCallbacks) { manager.callCallbacks() }
    manager.syncChanges()
    return manager.updateSnapshot()
}

/** @internal */
export function testTick<Node extends IncrementalNode>(root: ReadableState<Node>, withCallbacks: boolean = true): void {
    testUpdate(withCallbacks)
    root.value
}

/** @internal */
export function toRootHierarchy<Node extends IncrementalNode>(root: ComputableState<Node>, isScopeTree: boolean = false): string {
    const node: ReadonlyTreeNode = root.value // recompute if needed
    return toNodeHierarchy(isScopeTree ? root as ReadonlyTreeNode : node)
}

/**
 * @param value - the string from which to compute a callsite identifier
 * @return a numeric callsite identifier
 */
export function toCallsiteID(value: string): CallsiteID {
    let hash = 5381
    for (let i = 0; i < value.length; i++) {
        hash = Long.toInt(hash * 33) ^ value.charCodeAt(i)
    }
    return hash
}
