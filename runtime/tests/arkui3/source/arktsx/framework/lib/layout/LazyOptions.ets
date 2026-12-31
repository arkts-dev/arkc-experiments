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

import { Size } from "./size"
import { ItemsRangesEvent } from "./ItemsRanges"
import { LazyScrollAdapter } from "./LazyScrollAdapter"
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
    // @SuppressWarnings("optional-interface-property")
    itemSize?: Size

    /** Specifies how to handle the {@link ItemsRangesEvent}. */
    // @SuppressWarnings("optional-interface-property")
    onItemsRangesChange?: (event: ItemsRangesEvent) => void
}

/**
 * Style-facing lazy options with all optional fields for use in component styles.
 */
export interface LazyScrollableOptions {
    // @SuppressWarnings("optional-interface-property")
    capacity?: long
    // @SuppressWarnings("optional-interface-property")
    capacityUnits?: CapacityUnits
    // @SuppressWarnings("optional-interface-property")
    loadThreshold?: number
    // @SuppressWarnings("optional-interface-property")
    autoFitCapacity?: boolean
    // @SuppressWarnings("optional-interface-property")
    itemSize?: Size
    // @SuppressWarnings("optional-interface-property")
    onItemsRangesChange?: (event: ItemsRangesEvent) => void
    // @SuppressWarnings("optional-interface-property")
    adapter?: LazyScrollAdapter
}

/**
 * An {@link OrientedFlowStyle} with lazy style options.
 */
export class LazyOrientedFlowStyle extends OrientedFlowStyle {
    // @SuppressWarnings("late-initialization")
    lazy!: LazyScrollableOptions
}
