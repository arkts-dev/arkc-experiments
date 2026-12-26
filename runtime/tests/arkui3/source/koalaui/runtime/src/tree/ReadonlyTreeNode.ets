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

export interface ReadonlyTreeNode {
    /**
     * @returns a parent tree node if it is exist
     */
    readonly parent: ReadonlyTreeNode | undefined
    /**
     * @returns the first child node contained in this node if it is exist
     */
    readonly firstChild: ReadonlyTreeNode | undefined
    /**
     * @returns the next sibling of this node if it is exist
     */
    readonly nextSibling: ReadonlyTreeNode | undefined
    /**
     * @returns text representation of the node used to generate a tree hierarchy
     */
    toString(): string
    /**
     * @returns text representation of a tree hierarchy starting from the tree node
     */
    toHierarchy(): string
}

export function toNodeHierarchy(node: ReadonlyTreeNode, withParents: boolean = true, withChildren: boolean = true): string {
    const array = new Array<string>()
    visitHierarchy((node: ReadonlyTreeNode, depth: int) => {
        array.push('  '.repeat(depth) + node.toString())
    }, node, withParents, withChildren)
    return array.join('\n')
}

type NodeAcceptor = (node: ReadonlyTreeNode, depth: int) => void

function visitHierarchy(accept: NodeAcceptor, node: ReadonlyTreeNode, withParents: boolean, withChildren: boolean): void {
    const depth = withParents ? visitParents(accept, node) : 0
    accept(node, depth)
    if (withChildren) {
        visitChildren(accept, node, depth + 1, true)
    }
}

function visitParents(accept: NodeAcceptor, node: ReadonlyTreeNode): int {
    let parent = node.parent
    // @SuppressWarnings("implicit-truthiness")
    if (!parent) { return 0 }
    const depth = visitParents(accept, parent)
    accept(parent, depth)
    return depth + 1
}

function visitChildren(accept: NodeAcceptor, node: ReadonlyTreeNode, depth: int, recursively: boolean): void {
    // @SuppressWarnings("implicit-truthiness")
    for (let child = node.firstChild; child; child = child.nextSibling) {
        accept(child, depth)
        if (recursively) {
            visitChildren(accept, child, depth + 1, recursively)
        }
    }
}
