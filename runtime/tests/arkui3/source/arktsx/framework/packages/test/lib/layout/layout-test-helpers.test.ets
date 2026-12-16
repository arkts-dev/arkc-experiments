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

import { ComponentNode } from "arktsx.ui"
import { Constraints } from "arktsx.ui"
import { SizePolicy } from "arktsx.ui"
import { Indents } from "arktsx.ui"
import { Layout } from "arktsx.ui"

/**
 * Test ComponentNode subclass that allows setting test children
 */
export class TestComponentNode extends ComponentNode {
    private testChildren: ComponentNode[] = []

    public setTestChildren(children: ComponentNode[]): void {
        this.testChildren = children
    }

    // Override components getter to return test children
    get components(): ReadonlyArray<ComponentNode> {
        return this.testChildren
    }
}

/**
 * Helper function to create a test component node
 */
export function createTestNode(widthPolicy: SizePolicy, heightPolicy: SizePolicy, width: number = 100, height: number = 100): ComponentNode {
    const node = new ComponentNode()
    node.style.widthPolicy = widthPolicy
    node.style.heightPolicy = heightPolicy
    node.style.width = width
    node.style.height = height
    node.style.padding = Indents.Zero
    node.markGeometryDirty()
    return node
}

/**
 * Container configuration options
 */
export interface ContainerOptions {
    // @SuppressWarnings("optional-interface-property")
    widthPolicy?: SizePolicy
    // @SuppressWarnings("optional-interface-property")
    heightPolicy?: SizePolicy
    // @SuppressWarnings("optional-interface-property")
    width?: number
    // @SuppressWarnings("optional-interface-property")
    height?: number
    // @SuppressWarnings("optional-interface-property")
    padding?: Indents
}

/**
 * Helper function to create container node with test children and configurable options
 */
export function createContainerWithChildren(children: ComponentNode[], options: ContainerOptions = {}): TestComponentNode {
    const node = new TestComponentNode()
    if (options.widthPolicy !== undefined) node.style.widthPolicy = options.widthPolicy!
    if (options.heightPolicy !== undefined) node.style.heightPolicy = options.heightPolicy!
    if (options.padding !== undefined) node.style.padding = options.padding!
    if (options.width !== undefined) node.style.width = options.width!
    if (options.height !== undefined) node.style.height = options.height!
    node.setTestChildren(children)
    node.markGeometryDirty()
    return node
}

/**
 * Child layout information
 */
export interface ChildLayoutInfo {
    node: ComponentNode
    width: number
    height: number
    x: number
    y: number
}

/**
 * Layout result information
 */
export interface LayoutResult {
    containerWidth: number
    containerHeight: number
    children: ChildLayoutInfo[]
}

/**
 * Helper function to perform full layout using PUBLIC API (measure + layout)
 */
export function performLayout(layout: Layout, children: ComponentNode[], availableWidth: number, availableHeight: number, options: ContainerOptions = {}): LayoutResult {
    const node = createContainerWithChildren(children, options)

    const constraints = Constraints.bounds(availableWidth, availableHeight)

    // Use PUBLIC API: measure phase
    layout.measure(node, constraints)

    // Use PUBLIC API: layout phase
    layout.layout(node, 0, 0)

    const result: LayoutResult = {
        containerWidth: node.boxWidth,
        containerHeight: node.boxHeight,
        children: []
    }

    for (const child of children) {
        const childInfo: ChildLayoutInfo = {
            node: child,
            width: child.boxWidth,
            height: child.boxHeight,
            x: child.localX,
            y: child.localY
        }
        result.children.push(childInfo)
    }

    return result
}

/**
 * Helper function to perform full layout with min/max constraints
 */
export function performLayoutWithBounds(layout: Layout, children: ComponentNode[], minWidth: number, maxWidth: number, minHeight: number, maxHeight: number, options: ContainerOptions = {}): LayoutResult {
    const node = createContainerWithChildren(children, options)

    const constraints = Constraints.bounds(minWidth, maxWidth, minHeight, maxHeight)

    // Use PUBLIC API: measure phase
    layout.measure(node, constraints)

    // Use PUBLIC API: layout phase
    layout.layout(node, 0, 0)

    const result: LayoutResult = {
        containerWidth: node.boxWidth,
        containerHeight: node.boxHeight,
        children: []
    }

    for (const child of children) {
        const childInfo: ChildLayoutInfo = {
            node: child,
            width: child.boxWidth,
            height: child.boxHeight,
            x: child.localX,
            y: child.localY
        }
        result.children.push(childInfo)
    }

    return result
}
