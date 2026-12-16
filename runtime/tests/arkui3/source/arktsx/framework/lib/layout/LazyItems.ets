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
import { contextLocalValue, contextNode, DataNode, rememberMutableState, RepeatRange } from "arkui.incremental.runtime"
import { ItemsRangesEvent } from "./ItemsRanges"
import { ComponentType } from "../components/types"
import { InternalNamedStates } from "../utils/names"
import { IntegerRangeWithSpan } from "./IntegerRangeWithSpan"
import { IntegerRange } from "./IntegerRange"
import { LazyNode } from "./LazyComponent"
import { LazyItemsGroup } from "./LazyComponent"
import { trace, traceLazily } from "./LazyTrace"
import { ItemsRangesComposite, ItemsRangesModel } from "./ItemsRanges"
import { Span } from "./span"
import { SizePolicy } from "./policy"
import { Size } from "./size"
import type { Style } from "../components/style"
import { ItemsDataSource } from "./ItemsDataSource"
import { ItemWrapper } from "./ItemWrapper"
import { LazyOptions, LazyScrollableOptions } from "./LazyOptions"
import { Orientation } from "./policy"

/**
 * @internal
 */
@memo()
export function LazyItemsContainer<ItemsData>(
    dataSource: ItemsDataSource<ItemsData>,
    @memo()
    item: (element: ItemsData) => void
): void {
    const node = contextNode<LazyNode>(ComponentType.LazyNode)
    const scopeOptions = contextLocalValue<LazyScrollableOptions>(InternalNamedStates.LAZY_SCOPE_OPTIONS)

    const group = rememberMutableState<LazyItemsGroup>(new LazyItemsGroup(node))
    DataNode.attach<LazyItemsGroup>(ComponentType.LazyItemsGroupNode, group.value)

    const count = dataSource.count
    group.value.updateCount(count < 0 ? 0 : count)

    // Sync from the persistent node's active range (survives component re-creation).
    // The LazyNode persists via NodeAttach, but rememberMutableState resets when
    // the component is re-created. Read the node's range at initialization time
    // instead of writing to the state during render (which is prohibited by the
    // incremental runtime: "prohibited to modify a state when updating a call tree").
    const nodeActiveRange = node.model.activeRange
    const initialRange = (!nodeActiveRange.isEmpty()) ? nodeActiveRange.copy() : IntegerRange.empty()
    const globalActiveRange = rememberMutableState<IntegerRange>(initialRange)

    const range = group.value.model.entireRange.intersection(globalActiveRange.value)
    range.translate((0 - group.value.model.entireRange.first))

    RepeatRange(
        range.first.toInt(),
        (range.last + 1).toInt(),
        (index: int): ItemsData => dataSource.get(index.toLong()),
        (element: ItemsData, index: int): int => dataSource.key(element).toInt(),
        (element: ItemsData, index: int): void => { ItemWrapper(getItemSizePolicyStyle(node.orientation(), scopeOptions?.itemSize), () => item(element)) }
    )
    group.value.host.onActiveRangeUpdate(globalActiveRange.value)

    // Wire up callback so that active range changes from validate() propagate
    // back to globalActiveRange, triggering a re-render with the new range.
    // Only update if the range expands (forward or backward), not when the
    // node's initial range is smaller than what we already render.
    node.options.onItemsRangesChange = (event: ItemsRangesEvent) => {
        const newRange = event.itemsRanges.activeRange
        if (!newRange.isEmpty() && !newRange.equals(globalActiveRange.value)) {
            globalActiveRange.value = newRange.copy()
        }
    }
}

/**
 * @internal
 */
export function getItemSizePolicyStyle(orientation: Orientation, size?: Size): Style | undefined {
    if (size) {
        return orientation == Orientation.Vertical ? {
            height: size.height,
            heightPolicy: SizePolicy.Fixed
        } as Style : {
            width: size.width,
            widthPolicy: SizePolicy.Fixed
        } as Style
    }
    return orientation == Orientation.Vertical ? {
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped
    } as Style : {
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Stretched
    } as Style
}
