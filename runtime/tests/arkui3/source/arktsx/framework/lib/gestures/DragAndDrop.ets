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

import { memo } from 'arkui.incremental.runtime.annotations'
import { rememberMutableState } from "arkui.incremental.runtime"
import {
    UseStyle,
    OnPointerDown,
    OnPointerDrag,
    OnPointerUp,
    OnDrop,
    OnDragEnter,
    OnDragLeave,
} from "../components/component"
import { Style } from "../components/style"
import { DropData, DataType } from "./DropData"
import { PointerEvent } from "arktsx.graphics"
import { opacity } from "../graphics/filters"

const DRAG_START_DISTANCE = 5

/**
 * Makes the context component a drag source with associated data.
 * During drag, the component's opacity is reduced for visual feedback.
 *
 * Usage:
 * ```
 * Component({}) {
 *     Text("Drag me")
 *     Draggable(DropData.text("hello world"))
 * }
 * ```
 *
 * @param dataType - the type of data being dragged
 * @param values - the actual values
 */
@memo
export function Draggable(
    dataType: DataType,
    values: object[]
): void {
    const isDragging = rememberMutableState(false)
    const startX = rememberMutableState(0)
    const startY = rememberMutableState(0)
    const hasMoved = rememberMutableState(false)

    UseStyle({
        dragData: new DropData<object>(dataType, values),
    })

    OnPointerDown((event: PointerEvent) => {
        startX.value = event.x
        startY.value = event.y
        hasMoved.value = false
    })

    OnPointerDrag((event: PointerEvent) => {
        if (!hasMoved.value) {
            const dx = event.x - startX.value
            const dy = event.y - startY.value
            if (dx * dx + dy * dy > DRAG_START_DISTANCE * DRAG_START_DISTANCE) {
                hasMoved.value = true
                isDragging.value = true
            }
        }
    })

    OnPointerUp((_event: PointerEvent) => {
        isDragging.value = false
        hasMoved.value = false
    })

    // Apply visual feedback (opacity reduction) while dragging
    if (isDragging.value) {
        UseStyle({ filters: opacity(0.5) })
    }
}

/**
 * Makes the context component a drop target that receives drag data.
 * Provides visual feedback when a drag is hovering over the target.
 *
 * Usage:
 * ```
 * Component({}) {
 *     Text("Drop here")
 *     DropTarget((event, data) => {
 *         if (data?.type === DataType.Text) {
 *             console.log("Dropped: " + data.values[0])
 *         }
 *     })
 * }
 * ```
 *
 * @param onDrop - callback invoked when data is dropped on this component
 * @param highlightStyle - optional style to apply when a drag is hovering over this target
 */
@memo
export function DropTarget(
    onDrop: (event: PointerEvent, data: DropData<object> | undefined) => void,
    highlightStyle?: Style
): void {
    const isDragOver = rememberMutableState(false)

    OnDragEnter((_event: PointerEvent) => {
        isDragOver.value = true
    })

    OnDragLeave((_event: PointerEvent) => {
        isDragOver.value = false
    })

    OnDrop((event: PointerEvent, data: DropData<object> | undefined) => {
        isDragOver.value = false
        onDrop(event, data)
    })

    // @SuppressWarnings("implicit-truthiness")
    if (isDragOver.value && highlightStyle) {
        UseStyle(highlightStyle)
    }
}
