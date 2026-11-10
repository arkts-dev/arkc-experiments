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

import { ComponentNode } from "../../components/component"
import { LayeredPaneNode } from "../../layer";
import { Position, position } from "../../layout/position";
import {
    MultiPointerEvent,
    PointerComplexity,
    PointerEvent,
    PointerEventType,
    getTimestamp,
    MouseEventButton,
    Platform,
    Cursor
} from "arktsx.graphics"
import { HoverableLayers, LayersDataStorage, HoverableNode } from "./layerData";
import { WindowContext } from "../window";
import {
    BasicMap,
    DropData,
    GestureDetector,
    GestureOrEvent,
    PinchGestureRecognizer,
    RotateGestureRecognizer,
    TranslateGestureRecognizer,
    SwipeGestureRecognizer,
    Gesture,
    GestureType,
    KMap,
    PinchGesture,
    RotateGesture,
    TranslateGesture,
    SwipeGesture,
    PointerEventWithGesture,
    GestureRecognizer
} from "../../gestures";

function sqr(x: float): float {
    return x * x
}

export class PointerEventHandler {
    private idleMoveEvent = new PointerEvent(0, 0, 0, 0, 0, 0, PointerEventType.Move, MouseEventButton.Unknown, getTimestamp())
    private pointerUpSaveSlot?: PointerEvent
    private pointerDownSaveSlot?: PointerEvent
    private longPressEvent?: PointerEvent
    private multiGestureDetector: GestureDetector
    private singleGestureDetector: GestureDetector
    public dropData?: DropData<object>
    public dropCancelCallback?: () => void
    public dropSuccessCallback?: () => void
    private readonly context: WindowContext
    private readonly data: LayersDataStorage
    public static readonly LONG_CLICK_DELAY: int = 500  // mS

    hasPendingLongPress(): boolean {
        return this.longPressEvent !== undefined
    }
    public static readonly DOUBLE_CLICK_DELAY: int = 500 // mS

    constructor(
        context: WindowContext,
        data: LayersDataStorage,
    ) {
        this.context = context
        this.data = data
        this.multiGestureDetector = new GestureDetector([
            new PinchGestureRecognizer() as GestureRecognizer<Gesture>,
            new RotateGestureRecognizer() as GestureRecognizer<Gesture>,
            new TranslateGestureRecognizer() as GestureRecognizer<Gesture>,
        ])
        this.singleGestureDetector =  new GestureDetector([
            new SwipeGestureRecognizer() as GestureRecognizer<Gesture>
        ])
    }

    onPointerEvent(event: PointerEvent): void {
        if (event.type === PointerEventType.Drop) {
            const layers = this.data.hoveredLayers.layers()
            for (let li = 0; li < layers.length; li++) {
                const layer = layers[li]
                console.log(`[PointerEventHandler] Layer ${li}: ${layer.length} nodes`)
                for (let ni = 0; ni < layer.length; ni++) {
                    const node = layer[ni].node
                    console.log(`[PointerEventHandler]   Node ${ni}: hasOnDrop=${node.style.onDrop !== undefined}, hasDragEnter=${node.style.onDragEnter !== undefined}, hasClick=${node.style.onClick !== undefined}, hasHandlers=${node.hasPointerEventHandlers}`)
                }
            }
        }
        const data = this.data

        if (!data.systemVariables) {
            console.error("[PointerEventHandler] data.systemVariables is null!")
            return
        }
        this.idleMoveEvent.x = event.x
        this.idleMoveEvent.y = event.y
        if (data.systemVariables.primaryPointerX) {
            data.systemVariables.primaryPointerX.value = event.x
        } else {
            console.error("[PointerEventHandler] primaryPointerX is null!")
        }
        if (data.systemVariables.primaryPointerY) {
            data.systemVariables.primaryPointerY.value = event.y
        } else {
            console.error("[PointerEventHandler] primaryPointerY is null!")
        }

        let gesturesArray = this.singleGestureDetector.detect(event)

        let previouslyHoveredLayers = data.hoveredLayers.save()
        data.hoveredLayers.replace(this.lookForHoveredItems(event))

        this.clearLongPressExecutionIfNeeded(event)

        const gestures = new GesturesRecognitionResult(
            gesturesArray,
            event.type == PointerEventType.Drag
                ? data.draggedLayers
                : data.hoveredLayers
        )

        if (event.type === PointerEventType.Down) {
            this.longPressEvent = event.copy({ type: PointerEventType.LongPress })
            this.pointerDownSaveSlot = event.copy()
            data.draggedLayers = data.hoveredLayers.save()
            // Check if any dragged component has dragData
            this.dropData = undefined
            if (data.draggedLayers != undefined) {
                const draggedLayersArray = data.draggedLayers!.layers()
                for (let layerIndex = 0; layerIndex < draggedLayersArray.length; layerIndex++) {
                    const layer = draggedLayersArray[layerIndex]
                    for (let i = 0; i < layer.length; i++) {
                        const dragData = layer[i].node.style.dragData
                        if (dragData !== undefined) {
                            this.dropData = dragData
                            break
                        }
                    }
                    if (this.dropData !== undefined) break
                }
            }
            if (data.systemVariables && data.systemVariables.mousePressed) {
                data.systemVariables.mousePressed.value = true
            } else {
                console.error("[PointerEventHandler] Down: systemVariables or mousePressed is null!")
            }
        }

        if (event.type === PointerEventType.Up) {
            // click
            if (this.pointerDownSaveSlot &&
                this.isPointerWithin(20, this.toPosition(this.pointerDownSaveSlot!), this.toPosition(event))
            ) {
                let clickEvent = event.copy({ type: PointerEventType.Click })
                this.triggerBubblingEvent(data.hoveredLayers, clickEvent, gestures)
            }
            // double click
            if (this.pointerUpSaveSlot &&
                event.timestamp - this.pointerUpSaveSlot!.timestamp < PointerEventHandler.DOUBLE_CLICK_DELAY &&
                this.isPointerWithin(20, this.toPosition(this.pointerUpSaveSlot!), this.toPosition(event))
            ) {
                let doubleClickEvent = event.copy({ type: PointerEventType.DoubleClick })
                this.triggerBubblingEvent(data.hoveredLayers, doubleClickEvent, gestures)
            }
            // drop
            if (data.systemVariables.mousePressed.value == true) {
                let dropEvent: PointerEvent = event.copy({ type: PointerEventType.Drop })
                this.triggerBubblingEvent(data.hoveredLayers, dropEvent, undefined)
                this.dropData = undefined
            }
            this.pointerUpSaveSlot = event.copy()
            if (data.systemVariables) {
                if (data.systemVariables.mousePressed) {
                    data.systemVariables.mousePressed.value = false
                } else {
                    console.error("[PointerEventHandler] systemVariables.mousePressed is null!")
                }
            } else {
                console.error("[PointerEventHandler] systemVariables is null!")
            }
        }

        if (event.type === PointerEventType.Drag) {
            if (data.draggedLayers != undefined) {
                this.triggerBubblingEvent(data.draggedLayers!, event, gestures)
                if (this.dropData != undefined) {
                    this.handlePointerEnterLeaveEvents(event, previouslyHoveredLayers, undefined)
                }
                return
            }
        } else if (
            event.type !== PointerEventType.Down &&
            event.type !== PointerEventType.Scroll &&
            event.type !== PointerEventType.LongPress
        ) {
            if (data.draggedLayers !== undefined) {
                const draggedLayersGestures = new GesturesRecognitionResult(gesturesArray, data.draggedLayers)
                this.triggerBubblingEvent(data.draggedLayers!, event, draggedLayersGestures)
                if (!Platform.isMobile() && data.hoveredLayers.isNotEmpty() && data.draggedLayers !== undefined) {
                    this.handlePointerEnterLeaveEvents(event, data.draggedLayers!, gestures)
                }
                data.draggedLayers = undefined
                return
            }
        }

        if (data.hoveredLayers.isNotEmpty()) {
            if (!Platform.isMobile()) {
                this.handlePointerEnterLeaveEvents(event, previouslyHoveredLayers, gestures)
            }
            // TODO handle pointer events works with hovered layers, some strange cases with DRAG
            this.handlePointerCommonEvent(event, gestures)
        }
    }

    onMultiPointerEvent(event: MultiPointerEvent): void {
        const data = this.data
        this.clearLongPressExecutionIfNeeded(event)

        const gestures = new GesturesRecognitionResult(this.multiGestureDetector.detect(event), data.hoveredLayers)

        this.handlePointerEnterLeaveEvents(event, data.hoveredLayers, gestures)
        this.handlePointerCommonEvent(event, gestures)
    }

    private dropHandledCount = 0
    private triggerBubblingEvent(layers: HoverableLayers, event: PointerEvent, gestures: GesturesRecognitionResult | undefined): void {
        this.dropHandledCount = 0
        let isEventConsumed = false
        const components = layers.layers()
        for (let layerIndex = 0; layerIndex < components.length; layerIndex++) {
            const layer = components[layerIndex]
            for (let i = 0; i < layer.length; i++) {
                const item = layer[i]
                const node = item.node
                this.handlePointerEvent(node, layerIndex, i, event, gestures)
                if (event.consumed || node.style.consumeEvents) {
                    isEventConsumed = true
                    break
                }
            }
            if (isEventConsumed) {
                break
            }
        }
        if (event.type == PointerEventType.Drop) {
            if (this.dropHandledCount == 0) {
                this.dropCancelCallback?.()
            } else {
                this.dropSuccessCallback?.()
            }
            this.dropCancelCallback = undefined
            this.dropSuccessCallback = undefined
            this.dropData = undefined
            this.data.systemVariables.mousePressed.value = false
        }
    }

    private handlePointerEnterLeaveEvents(
        event: PointerEvent,
        previouslyHoveredLayers: HoverableLayers,
        gestures: GesturesRecognitionResult | undefined
    ): void {
        const data = this.data
        let actualEventType = event.type
        let actualEventComplexity = event.complexity
        event.complexity = PointerComplexity.SinglePointer
        let isEventConsumed = false
        const hoveredLayers = data.hoveredLayers.layers()
        for (let layerIndex = 0; layerIndex < hoveredLayers.length; layerIndex++) {
            const layer = hoveredLayers[layerIndex]
            const commonLayer = previouslyHoveredLayers.getByLayer(layer)
            this.inheritHoverState(commonLayer, layer)
            let currentHoveredLayer = layer.slice()
            let previouslyHoveredLayer = commonLayer ? commonLayer.slice() : new Array<HoverableNode>()
            if (isEventConsumed) {
                event.type = PointerEventType.Leave
                const difference = currentHoveredLayer.filter(x => !previouslyHoveredLayer.includes(x))
                for (let i = 0; i < difference.length; i++) {
                    const item = difference[i]
                    if (item.hovered) {
                        this.handlePointerEvent(item.node, layerIndex, i, event, gestures)
                        item.hovered = false
                    }
                }
                for (let i = 0; i < previouslyHoveredLayer.length; i++) {
                    const item = previouslyHoveredLayer[i]
                    if (item.hovered) {
                        this.handlePointerEvent(item.node, layerIndex, i, event, gestures)
                    }
                }
            } else {
                const commonTail: HoverableNode[] = []
                let divergencePoint = layer.length
                while (true) {
                    let current = currentHoveredLayer.pop()
                    let previous = previouslyHoveredLayer.pop()
                    if (current === undefined || previous === undefined || current.node !== previous.node) {
                        if (current) currentHoveredLayer.push(current)
                        if (previous) previouslyHoveredLayer.push(previous)
                        break
                    }
                    commonTail.unshift(previous)
                    divergencePoint--
                }

                event.type = PointerEventType.Leave
                for (let i = 0; i < previouslyHoveredLayer.length; i++) {
                    const item = previouslyHoveredLayer[i]
                    this.handlePointerEvent(item.node, layerIndex, i, event, gestures)
                }
                for (let i = 0; i < currentHoveredLayer.length; i++) {
                    const item = currentHoveredLayer[i]
                    event.type = PointerEventType.Enter
                    this.handlePointerEvent(item.node, layerIndex, i, event, gestures)
                    item.hovered = true
                    if (event.consumed || item.node.style.consumeEvents) {
                        isEventConsumed = true
                        break
                    }
                }

                // common tail
                for (let i = 0; i < commonTail.length; i++) {
                    const item = commonTail[i]
                    if (isEventConsumed) {
                        event.type = PointerEventType.Leave
                        if (item.hovered) {
                            this.handlePointerEvent(item.node, layerIndex, i, event, gestures)
                            layer[divergencePoint].hovered = false
                        }
                    } else {
                        event.type = PointerEventType.Enter
                        if (!item.hovered) {
                            this.handlePointerEvent(item.node, layerIndex, i, event, gestures)
                            layer[divergencePoint].hovered = true
                        }
                        if (event.consumed || item.node.style.consumeEvents) {
                            isEventConsumed = true
                        }
                    }
                    divergencePoint++
                }
            }
        }

        if (gestures != undefined) {
            gestures.init(data.hoveredLayers)
        }

        event.type = actualEventType
        event.complexity = actualEventComplexity
    }

    private inheritHoverState(from: HoverableNode[] | undefined, to: HoverableNode[]): void {
        if (from && from.length > 0 && to.length > 0) {
            let fromLayer = from.slice()
            let toLayer = to.slice()
            while (true) {
                let fromElement = fromLayer.pop()
                let toElement = toLayer.pop()
                if (toElement === undefined || fromElement === undefined || toElement.node !== fromElement.node) {
                    break
                }
                toElement.hovered = fromElement.hovered
            }
        }
    }

    private lookForHoveredItems(
        event: PointerEvent
    ): HoverableNode[][] {
        const data = this.data
        let hovered: HoverableNode[][] = new Array<HoverableNode[]>()
        // Top down lookup of hovered items in layers.
        for (let index = data.view.layers.length - 1; index >= 0; index--) {
            const layer = data.view.layers[index]
            let layerHovered = this.getHoveredNodeChain(layer, event)
            hovered.push(layerHovered)
            let layeredNode = layer
            if (layeredNode.modal) {
                this.setCursorStyle(hovered)
                return hovered
            }
        }

        hovered.push(this.getHoveredNodeChain(this.data.view.root, event))
        this.setCursorStyle(hovered)

        return hovered
    }

    private getHoveredNodeChain(rootItem: ComponentNode, event: PointerEvent): HoverableNode[] {
        const data = this.data
        let hovered: HoverableNode[] = []
        data.topComponent = undefined
        data.topComponentForDebugging = rootItem
        this.findTopHoveredItem(event.x, event.y, rootItem)
        if (!data.topComponent) {
            data.topComponent = rootItem
        }
        let node: ComponentNode | undefined = data.topComponent
        while (node) {
            hovered.push(new HoverableNode(node))
            if (node == rootItem) break
            node = node.parent ? node.parent as ComponentNode : undefined
        }
        return hovered
    }

    private findTopHoveredItem(globalX: number, globalY: number, item: ComponentNode): void {
        const data = this.data
        if (item.style.visible) {
            const children = item.componentsInZOrder
            const length = children.length
            for (let i = 0; i < length; i++) {
                const child = children[i]
                let x = globalX - child.globalX
                let y = globalY - child.globalY
                const style = child.style
                const transforms = style.transforms
                if (transforms) {
                    const matrix = transforms.matrix33 ?? child.transform()?.matrix33
                    if (matrix) {
                        const D = matrix.a11 * matrix.a22 - matrix.a12 * matrix.a21
                        if (D === 0) return undefined // cannot invert matrix
                        const T1 = matrix.a12 * matrix.a23 - matrix.a13 * matrix.a22 + matrix.a22 * x - matrix.a12 * y
                        const T2 = matrix.a11 * matrix.a23 - matrix.a13 * matrix.a21 + matrix.a21 * x - matrix.a11 * y
                        x = T1 / D
                        y = -T2 / D
                    }
                }
                const positionX = x + child.globalX
                const positionY = y + child.globalY
                const hitBoxResult = child.childrenHitBoxContains(positionX.toInt(), positionY.toInt(), item.globalX.toInt(), item.globalY.toInt())
                if (hitBoxResult) {
                    const responseAreaResult = style.visible && child.responseAreaContains(positionX.toInt(), positionY.toInt(), item.globalX.toInt(), item.globalY.toInt())
                    if (responseAreaResult) {
                        data.topComponentForDebugging = child
                        if (style.hoverable && style.visible && !child.discarded) {
                            const topComponent = data.topComponent
                            if (topComponent == undefined || child.hasPointerEventHandlers || !topComponent.hasPointerEventHandlers) {
                                data.topComponent = child
                            }
                        }
                    }
                    // recursion // !!!
                    this.findTopHoveredItem(positionX, positionY, child)
                }
            }
        }
    }

    handlePointerEvent(node: ComponentNode, layerId: number, nodeId: number, event: PointerEvent, gestures: GesturesRecognitionResult | undefined): void {
        event.componentGlobalX = node.globalX.toInt()
        event.componentGlobalY = node.globalY.toInt()

        let gestureTypesToObjects: KMap<GestureType, Gesture> = new BasicMap<GestureType, Gesture>(
            (a: GestureType, b: GestureType) => b - a
        )
        let sequence: GestureOrEvent[] = []
        sequence.push(this.fromEvent(event))
        if (gestures) {
            for (let gesture of gestures.gestures) {
                sequence.push(GestureOrEvent.gesture(gesture.type))
                gestureTypesToObjects.put(gesture.type, gesture)
            }
        }
        node.style.beforeAnyPointerEvents?.(event, sequence)
        for (let handledEvent of sequence) {
            if (handledEvent.gesture != undefined && gestures != undefined) {
                if (!gestures.recognizeGestureForNode(handledEvent.gesture!, layerId, nodeId)) { continue }
            }
            this.executeEvent(handledEvent, gestureTypesToObjects, node, event)
        }
        node.style.onCustomGesture?.(event)
    }

    private handlePointerCommonEvent(event: PointerEvent, gestures: GesturesRecognitionResult | undefined): void {
        const data = this.data
        let isEventConsumed = false
        let topFocusableFound = false
        const hoveredLayers = data.hoveredLayers.layers()
        for (let layerIndex = 0; layerIndex < hoveredLayers.length; layerIndex++) {
            const layer = hoveredLayers[layerIndex]
            for (let i = 0; i < layer.length; i++) {
                const item = layer[i]
                const node = item.node
                if (!topFocusableFound && event.type == PointerEventType.Down) {
                    topFocusableFound = this.context.setFocusedComponent(node)
                }
                this.handlePointerEvent(node, layerIndex, i, event, gestures)
                if (event.consumed || node.style.consumeEvents) {
                    isEventConsumed = true
                    break
                }
            }
            if (isEventConsumed) {
                break
            }
        }
    }

    handleIdleMoveEvent(): void {
        const data = this.data
        let previouslyHoveredItems = data.hoveredLayers.save()
        data.hoveredLayers.replace(this.lookForHoveredItems(this.idleMoveEvent))
        if (!Platform.isMobile() && data.hoveredLayers.isNotEmpty()) {
            this.handlePointerEnterLeaveEvents(this.idleMoveEvent, previouslyHoveredItems, undefined)
        }
    }

    // TODO: this is a gross hack, remove!
    handleSpecialEvents(timestamp: number): void {
        const data = this.data
        // long press pointer event
        if (this.longPressEvent! && (timestamp - this.longPressEvent!.timestamp) > PointerEventHandler.LONG_CLICK_DELAY) {
            if (this.longPressEvent) {
                const hoveredLayers = data.hoveredLayers.layers()
                for (let layerIndex = 0; layerIndex < hoveredLayers.length; layerIndex++) {
                    const layer = hoveredLayers[layerIndex]
                    for (let i = 0; i < layer.length; i++) {
                        const node = layer[i].node
                        this.handlePointerEvent(node, layerIndex, i, this.longPressEvent!, undefined)
                        if (this.longPressEvent!.consumed || node.style.consumeEvents) {
                            break
                        }
                    }
                }
            }
            this.longPressEvent = undefined
        }
    }

    private clearLongPressExecutionIfNeeded(event: PointerEvent): void {
        let stored = this.longPressEvent
        if (stored) {
            let isOutOfArea = !this.isPointerWithin(20, this.toPosition(stored), this.toPosition(event))
            let isUpEvent = event.type == PointerEventType.Up
            let isDragEvent = event.type == PointerEventType.Drag
            if (isOutOfArea || (isUpEvent && !isOutOfArea) || isDragEvent) {
                this.longPressEvent = undefined
            }
        }
    }

    private _currentCursorStyle: Cursor = Cursor.Default
    private setCursorStyle(hovered: HoverableNode[][]): void {
        let cursorStyle = Cursor.Default
        for (let layerIndex = 0; layerIndex < hovered.length; layerIndex++) {
            const layer = hovered[layerIndex]
            for (let i = 0; i < layer.length; i++) {
                const node = layer[i].node
                if (node.style.cursor !== Cursor.Inherit) {
                    cursorStyle = node.style.cursor
                    break
                }
            }
        }
        if (cursorStyle !== this._currentCursorStyle) {
            this._currentCursorStyle = cursorStyle
            this.context.redrawer.setCursor(cursorStyle)
        }
    }

    private isPointerWithin(radius: int, p1: Position, p2: Position): boolean {
        return sqr(p2.x - p1.x) + sqr(p2.y - p1.y) < sqr(radius)
    }

    private toPosition(event: PointerEvent): Position {
        return position(event.x, event.y)
    }

    private fromEvent(event: PointerEvent): GestureOrEvent {
        return event.complexity == PointerComplexity.SinglePointer
            ? GestureOrEvent.singlePointer(event.type)
            : GestureOrEvent.multiPointer(event.type)
    }

    private executeEvent(handledEvent: GestureOrEvent, gestureTypesToObjects: KMap<GestureType, Gesture>, node: ComponentNode, event: PointerEvent): void {
        const isPressed: boolean = this.data.systemVariables.mousePressed.value
        if (handledEvent.gesture !== undefined) {
            let gesture = gestureTypesToObjects.get(handledEvent.gesture!)!
            switch (gesture.type) {
                case GestureType.Pinch:
                    node.style.onPinchGesture?.(new PointerEventWithGesture<PinchGesture>(event, gesture as PinchGesture))
                    break
                case GestureType.Rotate:
                    node.style.onRotateGesture?.(new PointerEventWithGesture<RotateGesture>(event, gesture as RotateGesture))
                    break
                case GestureType.Translate:
                    node.style.onTranslateGesture?.(new PointerEventWithGesture<TranslateGesture>(event, gesture as TranslateGesture))
                    break
                case GestureType.Swipe:
                    node.style.onSwipeGesture?.(new PointerEventWithGesture<SwipeGesture>(event, gesture as SwipeGesture))
                    break
            }
        } else if (handledEvent.event !== undefined) {
            if (event.complexity == PointerComplexity.MultiPointers) {
                let multiEvent = event as MultiPointerEvent
                switch (event.type) {
                    case PointerEventType.Down:
                        node.style.onMultiPointerDown?.(multiEvent)
                        break
                    case PointerEventType.Up:
                        node.style.onMultiPointerUp?.(multiEvent)
                        break
                    case PointerEventType.Move:
                        node.style.onMultiPointerMove?.(multiEvent)
                        break
                }
            }
            if (event.complexity == PointerComplexity.SinglePointer) {
                switch (event.type) {
                    case PointerEventType.Down:
                        node.style.onPointerDown?.(event)
                        break
                    case PointerEventType.Up:
                        node.style.onPointerUp?.(event)
                        break
                    case PointerEventType.LongPress:
                        node.style.onPointerLongPress?.(event)
                        break
                    case PointerEventType.Click:
                        node.style.onClick?.(event)
                        break
                    case PointerEventType.DoubleClick:
                        node.style.onDoubleClick?.(event)
                        break
                    case PointerEventType.Move:
                        node.style.onPointerMove?.(event)
                        break
                    case PointerEventType.Drag:
                        node.style.onPointerDrag?.(event)
                        break
                    case PointerEventType.Enter:
                        if (isPressed) {
                            node.style.onDragEnter?.(event)
                        } else {
                            node.style.onPointerEnter?.(event)
                        }
                        break
                    case PointerEventType.Leave:
                        if (isPressed) {
                            node.style.onDragLeave?.(event)
                        } else {
                            node.style.onPointerLeave?.(event)
                        }
                        break
                    case PointerEventType.Scroll:
                        // Walk up the component tree, dispatching to the nearest
                        // scrollable ancestor. If a nested scrollable is at its
                        // boundary (returns without consuming), keep walking to
                        // an outer scrollable.
                        let target: ComponentNode | undefined = node
                        while (target) {
                            if (target.style.onPointerScroll) {
                                target.style.onPointerScroll!(event)
                                if (event.consumed) break
                            }
                            target = target.parentComponent
                        }
                        break
                    case PointerEventType.Drop:
                        if (node.style.onDrop) {
                            this.dropHandledCount++
                            node.style.onDrop!(event, this.dropData)
                        }
                        break
                }
            }
        }
    }

    private deepEquals(one: HoverableNode[], another: HoverableNode[]): boolean {
        if (one.length != another.length) return false
        for (let i = 0; i < one.length; i++) {
            if (one[i].node !== another[i].node) return false
        }
        return true
    }
}

export class GesturesRecognitionResult {
    private nodesWithHighestPriority: Map<GestureType, number>[] = []
    private nodesWithPriorities: Map<GestureType, Set<number>>[] = []
    private nodesWithHighestParallelPriority: Map<GestureType, number>[] = []
    private nodesWithParallelPriorities: Map<GestureType, Set<number>>[] = []
    public readonly gestures: Gesture[]

    constructor(gestures: Gesture[], layers: HoverableLayers | undefined) {
        this.gestures = gestures
        this.init(layers)
    }

    public init(hoveredLayers: HoverableLayers | undefined): void {
        if (hoveredLayers == undefined) return
        this.nodesWithPriorities = []
        this.nodesWithHighestPriority = []
        this.nodesWithParallelPriorities = []
        this.nodesWithHighestParallelPriority = []

        const layers = hoveredLayers.layers()
        for (let layerId = 0; layerId < layers.length; layerId++) {
            const layer = layers[layerId.toInt()]
            this.nodesWithHighestPriority.push(new Map<GestureType, number>())
            this.nodesWithPriorities.push(new Map<GestureType, Set<number>>())
            this.nodesWithHighestParallelPriority.push(new Map<GestureType, number>())
            this.nodesWithParallelPriorities.push(new Map<GestureType, Set<number>>())

            for (let nodeId = 0; nodeId < layer.length; nodeId++) {
                const node = layer[nodeId].node
                for (let prioritizedGestureType of node.priorities) {
                    if (!this.nodesWithPriorities[layerId.toInt()].has(prioritizedGestureType)) {
                        this.nodesWithPriorities[layerId.toInt()].set(prioritizedGestureType, new Set<number>())
                    }
                    this.nodesWithHighestPriority[layerId.toInt()].set(prioritizedGestureType, nodeId)
                    this.nodesWithPriorities[layerId.toInt()].get(prioritizedGestureType)!.add(nodeId)
                }
                for (let parallelPrioritizedGestureType of node.parallelPriorities) {
                    if (!this.nodesWithParallelPriorities[layerId.toInt()].has(parallelPrioritizedGestureType)) {
                        this.nodesWithParallelPriorities[layerId.toInt()].set(parallelPrioritizedGestureType, new Set<number>())
                    }
                    this.nodesWithHighestParallelPriority[layerId.toInt()].set(parallelPrioritizedGestureType, nodeId)
                    this.nodesWithParallelPriorities[layerId.toInt()].get(parallelPrioritizedGestureType)!.add(nodeId)
                }
            }
        }
    }

    public recognizeGestureForNode(gesture : GestureType, layerId: number, nodeId: number) : boolean {
        let affectedByPriority = false
        let isLastPriorityNode = false
        let affectedByParallel = false
        let isLastNode         = nodeId == 0
        let isParallel         = false

        let lastPrioritizingNode = this.nodesWithHighestPriority[layerId.toInt()]?.get(gesture)
        if (lastPrioritizingNode !== undefined) {
            if (nodeId < lastPrioritizingNode) {
                affectedByPriority = true
            } else {
                isLastPriorityNode = nodeId == lastPrioritizingNode
            }
        }
        let lastParallelNode = this.nodesWithHighestParallelPriority[layerId.toInt()]?.get(gesture)
        if (lastParallelNode !== undefined) {
            isParallel = this.nodesWithParallelPriorities[layerId.toInt()].get(gesture)!.has(nodeId)
            affectedByParallel = nodeId < lastParallelNode
        }
        if (affectedByPriority) {
            return isParallel
        } else if (affectedByParallel) {
            return isLastNode || isParallel || isLastPriorityNode
        }
        return true
    }
}
