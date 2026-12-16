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

import { mutableState, MutableState } from "arkui.incremental.runtime"
import { LayeredPaneNode } from "../../layer/layer"
import { View } from "../view"
import { ComponentNode } from "../../components/component"
import { Rotation } from "arktsx.graphics"
import { Focusable } from "./focusEventHandler"

/**
 * @internal
 */
export class HoverableNode {
    private readonly _node: ComponentNode
    public hovered: boolean

    public get node(): ComponentNode {
        return this._node
    }

    constructor(node: ComponentNode, hovered: boolean = false) {
        this.hovered = hovered
        this._node = node
    }
}

/**
 * @internal
 */
export class HoverableLayers {
    private _layers: Map<ComponentNode, HoverableNode[]> = new Map<ComponentNode, HoverableNode[]>()

    get size(): number {
        return this._layers.size
    }

    clear(): void {
        this._layers.clear()
    }

    has(nodes: HoverableNode[]): boolean {
        return this._layers.has(nodes[nodes.length - 1].node)
    }

    isEmpty(): boolean {
        return this._layers.size === 0
    }

    isNotEmpty(): boolean {
        return this._layers.size > 0
    }

    add(nodes: HoverableNode[]): void {
        if (nodes.length > 0) {
            this._layers.set(nodes[nodes.length - 1].node, nodes)
        }
    }

    layers(): HoverableNode[][] {
        return Array.from(this._layers.values())
    }

    getByLayer(layer: HoverableNode[]): HoverableNode[] | undefined {
        if (layer.length === 0) {
            throw new Error("Layer is empty.")
        }
        // @SuppressWarnings("redundant-non-null-assertion")
        return this._layers.get(layer[layer.length - 1].node!)
    }

    save(): HoverableLayers {
        const copy = new HoverableLayers()
        const components = this.layers()
        for (let i = 0; i < components.length; i++) {
            const layer = components[i]
            copy.add(layer.slice())
        }
        return copy
    }

    replace(layers: HoverableNode[][]): void {
        this.clear()
        for (let i = 0; i < layers.length; i++) {
            const layer = layers[i]
            this.add(layer)
        }
    }
}


// TODO: this one forces KoalaManager creation.
// TODO: Refactor this.
export class SystemVariables {
    readonly primaryPointerX: MutableState<int> = mutableState<int>(0)
    readonly primaryPointerY: MutableState<int> = mutableState<int>(0)
    readonly mousePressed: MutableState<boolean> = mutableState<boolean>(false)
    readonly rotation: MutableState<Rotation> = mutableState<Rotation>(Rotation.UNKNOWN)
    readonly scale: MutableState<number> = mutableState<number>(1)
    readonly screenX: MutableState<int> = mutableState<int>(0)
    readonly screenY: MutableState<int> = mutableState<int>(0)
    readonly selectionStarted: MutableState<boolean> = mutableState<boolean>(false)
}

/**
 * @internal
 */
export class LayersDataStorage {
    public readonly systemVariables: SystemVariables
    // @SuppressWarnings("late-initialization")
    private _view!: View
    get view(): View {
        return this._view
    }

    public layers: Set<LayeredPaneNode>
    public readonly hoveredLayers: HoverableLayers
    public draggedLayers: HoverableLayers | undefined
    public topComponent: ComponentNode | undefined
    public focusedComponent: ComponentNode | undefined
    public topFocusable: Focusable | undefined
    public currentFocused: Focusable | undefined // ?
    public focusedFocusable: Focusable | undefined // ?
    public underFocusedItems: ComponentNode[]
    public focusedComponentsStack: ComponentNode[]
    public topComponentForDebugging: ComponentNode | undefined

    constructor(
        layers: Set<LayeredPaneNode> = new Set<LayeredPaneNode>(),
        hoveredLayers: HoverableLayers = new HoverableLayers(),
        draggedLayers: HoverableLayers | undefined = undefined,
        topComponent: ComponentNode | undefined = undefined, // Local traversal cache
        focusedComponent: ComponentNode | undefined = undefined,
        underFocusedItems: ComponentNode[] = [],
        focusedComponentsStack: ComponentNode[] = [],
        topComponentForDebugging: ComponentNode | undefined = undefined,
    ) {
        this.topComponentForDebugging = topComponentForDebugging
        this.focusedComponentsStack = focusedComponentsStack
        this.underFocusedItems = underFocusedItems
        this.focusedComponent = focusedComponent
        this.topComponent = topComponent
        this.draggedLayers = draggedLayers
        this.hoveredLayers = hoveredLayers
        this.layers = layers
        this.systemVariables = new SystemVariables()
    }

    attachView(view: View): void {
        this._view = view
    }
}