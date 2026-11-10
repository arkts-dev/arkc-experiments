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
import { Size } from "./size"
import { ItemsRangesEvent } from "./ItemsRanges"
import { LazyScrollAdapter, rememberLazyScrollAdapter } from "./LazyScrollAdapter"
import { OrientedFlowStyle } from "./flow"

/**
 * The measure units for {@link LazyScrollableOptions.capacity}.
 */
export enum CapacityUnits {
    /** Number of items. */
    Items = 0,
    /** Number of pages where the page size is the view port size. */
    Pages = 1
}

/**
 * A lazy component options.
 */
export interface LazyOptions {
    /**
     * A hint of the capacity of the active items range area.
     * The value of 2 {@link CapacityUnits.Pages} is the default.
     */
    capacity: long

    /** The {@link capacity} measure units, {@link CapacityUnits.Pages} by default. */
    capacityUnits: CapacityUnits

    /**
     * A hint of the minimal gap between the bounds of the visible and active range areas.
     * Measured in {@link capacityUnits}. Default is 0.
     */
    loadThreshold: number

    /** Automatically fit capacity and loadThreshold. True by default. */
    autoFitCapacity: boolean

    /** The items fixed size for better scrolling performance. */
    itemSize?: Size

    /** Specifies how to handle the {@link ItemsRangesEvent}. */
    onItemsRangesChange?: (event: ItemsRangesEvent) => void
}

/**
 * Style-facing lazy options with all optional fields for use in component styles.
 */
export interface LazyScrollableOptions {
    capacity?: long
    capacityUnits?: CapacityUnits
    loadThreshold?: number
    autoFitCapacity?: boolean
    itemSize?: Size
    onItemsRangesChange?: (event: ItemsRangesEvent) => void
    adapter?: LazyScrollAdapter
}

/**
 * An {@link OrientedFlowStyle} with lazy style options.
 */
export interface LazyOrientedFlowStyle extends OrientedFlowStyle {
    /** A lazy style options. */
    lazy: LazyScrollableOptions
}

/**
 * @internal
 */
@memo()
export function ensureLazyAndAdapter(style: Partial<LazyOrientedFlowStyle>): Partial<LazyOrientedFlowStyle> {
    let lazy = style.lazy
    if (lazy && lazy.adapter) {
        return style
    }
    if (!lazy) {
        lazy = {}
        style.lazy = lazy
    }
    if (!lazy.adapter) {
        lazy.adapter = rememberLazyScrollAdapter()
    }
    return style
}
