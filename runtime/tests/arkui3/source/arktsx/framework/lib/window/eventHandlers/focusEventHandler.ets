/*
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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    contextLocalValue, 
    remember, 
    scheduleCallback,
} from "arkui.incremental.runtime"
import { getTimestamp } from "arktsx.graphics"

import { ComponentEvent, ComponentEventType } from "../../components/style"
import { ComponentNode, OnDispose } from "../../components/component"
import { ComponentType } from "../../components/types"
import { InternalNamedStates } from "../../utils/names"
import { LayeredPaneNode } from "../../layer/layer"
import { LayersDataStorage } from "./layerData"

/** @internal */
export class FocusEventHandler {
    private readonly data: LayersDataStorage

    constructor(
        data: LayersDataStorage
    ) {
        this.data = data
    }

    private handleComponentEvent(node: ComponentNode | undefined, type: ComponentEventType): void {
        // @SuppressWarnings("non-exhaustive-switch")
        switch (type) {
            case ComponentEventType.FocusGet: {
                break
            }
            case ComponentEventType.FocusLost: {
                break
            }
        }
        const onFocusEvent = node?.style?.onFocus
        if (onFocusEvent) {
            onFocusEvent(new ComponentEvent(type, getTimestamp()))
        }
    }

    focusComponent(component: ComponentNode): boolean {
        const data = this.data
        if (data.focusedComponent === component) {
            return true
        } else {
            if (component.style.focusable) {
                if (data.focusedComponent) {
                    this.handleComponentEvent(data.focusedComponent, ComponentEventType.FocusLost)
                }
                data.focusedComponent = component
                this.handleComponentEvent(data.focusedComponent, ComponentEventType.FocusGet)
                this.fillUnderFocusedItems(data.focusedComponent)
                return true
            }
            if (component.style.consumeEvents) {
                return true
            }
        }
        return false
    }

    /**
     * Clear keyboard focus back to "nothing focused". Distinct from
     * `focusComponent` because the window root is not focusable, so routing a
     * reset through it would leave a disposed focused node (and its stale
     * text-input routing) in place.
     */
    resetFocus(): void {
        const data = this.data
        if (data.focusedComponent) {
            this.handleComponentEvent(data.focusedComponent, ComponentEventType.FocusLost)
        }
        data.focusedComponent = undefined
        data.focusedFocusable = undefined
        data.underFocusedItems = new Array<ComponentNode>()
    }

    private fillUnderFocusedItems(topFocused: ComponentNode | undefined): void {
        const data = this.data
        data.underFocusedItems = new Array<ComponentNode>()

        if (!topFocused) return;
        if (this.isModalLayer(topFocused)) return;

        let parent = topFocused.parent
        while (parent) {
            data.underFocusedItems.push(parent as ComponentNode)
            if (this.isModalLayer(parent)) {
                break
            }
            parent = parent.parent
        }
        data.underFocusedItems = data.underFocusedItems.reverse()
    }

    private isModalLayer(node: ComponentNode): boolean {
        return node.isKind(ComponentType.LayeredPaneNode) && (node as LayeredPaneNode).modal
    }
}

/**
 * @internal
 */
export interface FocusManager {
    setFocusedComponent(component: ComponentNode, relatedFocusable?: Focusable): boolean
    getFocusedComponent(): ComponentNode | undefined
    getFocusedFocusable(): Focusable | undefined
    findFocused(): Focusable | undefined
    resetFocus(): void
}

@memo
export function rememberFocusState(): Focusable {
    return remember(() => new Focusable())
}

export interface FocusableOptions {
    /** currently enabled or not */
    // @SuppressWarnings("optional-interface-property")
    enabled?: boolean
    /** tab index for component/group */
    // @SuppressWarnings("optional-interface-property")
    tabIndex?: long
    /** next tabIndex to focus */
    // @SuppressWarnings("optional-interface-property")
    nextTabIndex?: long
}

/**
 * Class for managing focused state. To associate a component with {@link Focusable}, see {@link focusBy}.
 * To create group of focusable components use {@link withFocusableGroup} and to associate a component 
 * with created group use {@link FocusInGroup}.
 * 
 * This interface is for internal use, all custom implementations will not work.
 */
export class Focusable {
    /** Tab index for this Focusable */
    private _tabIndex: long = 0
    /** Tab index to focus next */
    private _nextTabIndex?: long
    /** Local FocusManager that provides information about currently focused component. */
    private _manager?: FocusManager
    /** Component which Focusable associated with */
    private _rootComponent?: ComponentNode
    /** Children {@link Focusable Focusables} ordered by their tab indexes*/
    private _children?: Array<Focusable>
    /** Map of pairs: [node.Id, tabIndex] for Focusable {@link Focusable._children children} */
    private _childrenTabIndexes?: Map<long, long>
    /** Parent {@link Focusable} */
    private _parent?: Focusable

    /** {@link Focusable._rootComponent Root component} possibility to focus */
    private _focusable: boolean = true
    /** Component currently available to focus or not */
    private _enabled: boolean = true

    private _realTabIndex: long = 0

    toString(): string {
        // @SuppressWarnings("implicit-truthiness")
        const isGroup: boolean = !!(this.childrenNum())
        return `[focusable with id =${this.id}, tabIndex=${this._tabIndex}, isGroup =${isGroup}` + (isGroup ? ` (childrenNum=${this.childrenNum()})]` : '')
    }

    childrenNum(): number {
        return this._children?.length ?? 0
    }

    get id(): long {
        return this._rootComponent?.id ?? -1
    }

    findFocused(): Focusable | undefined {
        if (!this._rootComponent) {
            console.log('not registered');
            return undefined
        }

        const mngr = this._manager
        // @SuppressWarnings("implicit-truthiness")
        if (!mngr) {
            console.log('not registered');
            return undefined
        }

        const focusedNode = mngr.getFocusedComponent() // get focused ComponentNode
        if (focusedNode) {
            if (focusedNode.id == this.id) return this

            const tabIndexesMap = this._childrenTabIndexes
            const childrenArray = this._children
            if (!tabIndexesMap) { return undefined }
            if (!childrenArray) { return undefined }

            const focusedTabIndex = tabIndexesMap.get(focusedNode.id)
            if (focusedTabIndex != undefined) {
                return childrenArray[focusedTabIndex.toInt()] // return related Focusable
                // return this // return related Focusable
            } else {
                for (let child of childrenArray) {
                    const focused = child.findFocused()
                    if (focused) return focused
                }
            }
        }

        return undefined
    }

    /**
     * Focus specific component by it's tab index. 
     * If current {@link Focusable} has no child - false returns.
     * 
     * @param tabIndex 
     * @returns success or not
     */
    focusChild(tabIndex: long): boolean {
        // @SuppressWarnings("implicit-truthiness")
        if (!this._manager || !this._rootComponent) {
            console.log('not registered');
            return false
        }

        const childrenArray = this._children
        if (!childrenArray) {
            return false
        }
        
        const childrenNum = childrenArray.length
        tabIndex = tabIndex > 0 ? tabIndex : 0
        tabIndex = tabIndex > childrenNum - 1 ? childrenNum - 1 : tabIndex
        return childrenArray[tabIndex.toInt()].focus()
    }

    /**
     * Focus component assosiated with this {@link Focusable}
     * 
     * @returns success or not
     */
    focus(): boolean {
        const mngr = this._manager
        const root = this._rootComponent
        // @SuppressWarnings("implicit-truthiness")
        if (!mngr || !root) {
            console.log('not registered');
            return false
        }

        if (!this._enabled) {
            return false
        }

        if (this._focusable) {
            const result = mngr.setFocusedComponent(root, this)
            if (result) return true
        }

        const childrenArray = this._children
        if (!childrenArray) return false

        for (let child of childrenArray) {
            const result = child.focus()
            if (result) return true
        }

        return false
    }

    private focusNextSibling(): boolean {
        const parent = this._parent
        if (parent) {
            // @SuppressWarnings("implicit-truthiness")
            let from = this._nextTabIndex ? this._nextTabIndex : this._realTabIndex + 1
            return parent.focusNext(from)
        }
        return this.focus()
    }

    /**
     * Focus traverse next.
     * 
     * @returns success or not
     */
    focusNext(from: long = 0): boolean {
        // @SuppressWarnings("implicit-truthiness")
        if (!this._manager || !this._rootComponent) {
            console.log('not registered');
            return false
        }

        const childrenArray = this._children
        if (!childrenArray) {
            return this.focusNextSibling()
        }

        if (from >= childrenArray.length) {
            return this.focusNextSibling()
        }

        for (let i = from; i < childrenArray.length; i++) {
            const child = childrenArray[i.toInt()]
            const result = child.focus()
            if (result) return true
        }

        return this.focusNextSibling()
    }

    private focusPreviousSibling(from: long): boolean {
        const parent = this._parent
        if (parent) {
            const siblingsArray = parent._children
            if (!siblingsArray) {
                // kind of impossible
                return parent.focusPrevious()
            }
            if (from < 0) {
                return parent.focusPrevious()
            }
            for (let i = from; i > -1; i--) {
                const child = siblingsArray[i.toInt()]
                const result = child.focus()
                if (result) return true
            }
            return parent.focusPrevious()
        }

        const childrenArray = this._children
        // @SuppressWarnings("implicit-truthiness")
        if (childrenArray && childrenArray.length) {
            return childrenArray[childrenArray.length - 1].focus()
        }

        return this.focus()
    }

    /**
     * Focus traverse previous.
     * 
     * @returns success or not
     */
    focusPrevious(): boolean {
        // @SuppressWarnings("implicit-truthiness")
        if (!this._manager || !this._rootComponent) {
            console.log('not registered');
            return false
        }

        return this.focusPreviousSibling(this._realTabIndex - 1)
    }

    /**
     * Register focusable component
     * 
     * @param manager - local focus manager
     * @param component - component to register
     * @param parent - parent {@link Focusable} if needed
     * @param focusable - possible to focus or not
     * @param options - options
     * @internal do not use it directly. This method calls from {@link FocusInGroup}, {@link focusBy}
     */
    @memo
    register(manager: FocusManager, component: ComponentNode, newParent?: Focusable, focusable?: boolean, options?: FocusableOptions): void {
        this._manager = manager
        this._rootComponent = component
        this._enabled = options?.enabled ?? true
        this._focusable = focusable ?? true
        this._nextTabIndex = options?.nextTabIndex
        let parent = this._parent
        if (newParent) {
            parent = newParent
        }
        if (parent) {
            parent.registerChild(this, options?.tabIndex)
        }

        if (focusable !== true) {
            if (this === this._manager?.getFocusedFocusable()) {
                scheduleCallback(() => {
                    this._manager!.resetFocus();
                })
            }
        }
    }

    /**
     * Register new child in group.
     * 
     * @returns tab index by which new child registered
     */
    private registerChild(child: Focusable, tabIndex?: long): long {
        let childrenArray = this._children
        let tabIndexesMap = this._childrenTabIndexes
        if (childrenArray === undefined) {
            childrenArray = new Array<Focusable>()
        }
        if (tabIndexesMap === undefined) {
            tabIndexesMap = new Map<long, long>()
        }

        // if no tab index provided - set last in order
        if (tabIndex === undefined) {
            tabIndex = childrenArray.length
        }
        child._tabIndex = tabIndex

        // add child to children array
        let initialTabIndex = tabIndexesMap.get(child.id)
        if (initialTabIndex === undefined) {
            childrenArray.push(child)
        }

        // update children tab indexes
        this.updateTabIndexes()

        return tabIndex
    }

    /**
     * Unregister this focusable
     * @internal do not use it directly. This method calls from {@link FocusInGroup}, {@link focusBy}
     */
    unregister(): void {
        // The focused-focusable lookup is always undefined here (topFocusable is
        // never populated), so detect focus by the component node instead: when
        // the disposed component is the focused one, clear focus or its stale
        // node keeps receiving text input after unmount.
        const manager = this._manager
        const root = this._rootComponent
        // @SuppressWarnings("implicit-truthiness")
        if (manager && root) {
            if (manager.getFocusedComponent()?.id === root.id) {
                scheduleCallback(() => manager.resetFocus())
            }
        }

        const parent = this._parent
        if (parent) {
            const siblingsArray = parent._children
            const siblingsTabIndexesMap = parent._childrenTabIndexes
            if (siblingsArray && siblingsTabIndexesMap) {
                const tabIdx = siblingsTabIndexesMap.get(this.id)
                if (tabIdx !== undefined) {
                    siblingsTabIndexesMap.delete(this.id)
                    siblingsArray.splice(tabIdx.toInt(), 1)
                    parent.updateTabIndexes()
                }
            }
        }

        this._manager = undefined
        this._rootComponent = undefined
        this._children = undefined
        this._childrenTabIndexes = undefined
        this._parent = undefined
    }

    /** @internal */
    unregisterChildren(): void {
        const children = this._children
        if (children) {
            for (let child of children) {
                child.unregister()
            }
        }

        this._children = undefined
        this._childrenTabIndexes = undefined
    }

    private updateTabIndexes(): void {
        const tabIndexesMap = this._childrenTabIndexes
        const childrenArray = this._children
        if (childrenArray && tabIndexesMap) {
            // update children array
            childrenArray.sort((a, b) => (a._tabIndex - b._tabIndex).toInt())

            // update children tab indexes
            for (let tabIdx = 0; tabIdx < childrenArray.length; tabIdx++) {
                childrenArray[tabIdx]._realTabIndex = tabIdx
                tabIndexesMap.set(childrenArray[tabIdx].id, tabIdx)
            }
        }
    }
}

/**
 * Associates a component with the specified {@link Focusable}.
 */
@memo
export function focusBy(focusable: Focusable): void {
    const component = ComponentNode.byContext('focusBy')
    const manager = contextLocalValue<FocusManager>(InternalNamedStates.CURRENT_WINDOW)
    focusable.register(manager, component)
    OnDispose((e: ComponentEvent) => {
        focusable.unregister()
    })
}