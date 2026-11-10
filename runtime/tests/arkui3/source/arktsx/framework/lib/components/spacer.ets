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
import { Component, UseComponentInfo } from './component'
import { Color } from '../graphics/color'

/**
 * Adds a transparent node to the composition that always has the specified size.
 * @param width - the width of the component in device-independent pixels
 * @param height - the height of the component in device-independent pixels
 * @param color - the optional color if this spacer should not be transparent
 * @see HorizontalGlue
 * @see HorizontalSpace
 * @see VerticalGlue
 * @see VerticalSpace
 */
@memo
export function Spacer(width: number, height: number, color?: Color): void {
    Component({ hoverable: false, focusable: false, width: width, height: height, color: color }) {
        UseComponentInfo({ name: 'Spacer' })
    }
}

/**
 * Adds a transparent node to the composition that always has the specified minimum width.
 * It looks like a gooey substance that expands as much as necessary
 * to fill the space between its neighboring nodes in a row.
 * @param minWidth - the minimum width of the component in device-independent pixels
 * @see VerticalGlue
 * @see HorizontalSpace
 */
@memo
export function HorizontalGlue(minWidth: number = 0): void {
    Component({ focusable: false, hoverable: false, minWidth: minWidth, height: 0 }) {
        UseComponentInfo({ name: 'HorizontalGlue' })
    }
}

/**
 * Adds a transparent node to the composition that always has the specified minimum height.
 * It looks like a gooey substance that expands as much as necessary
 * to fill the space between its neighboring nodes in a column.
 * @param minHeight - the minimum height of the component in device-independent pixels
 * @see HorizontalGlue
 * @see VerticalSpace
 */
@memo
export function VerticalGlue(minHeight: number = 0): void {
    Component({ focusable: false, hoverable: false, width: 0, minHeight: minHeight }) {
        UseComponentInfo({ name: 'VerticalGlue' })
    }
}

/**
 * Adds a transparent node to the composition that always has the specified width.
 * It forces a certain amount of space between two components in a row.
 * @param width - the width of the component in device-independent pixels
 * @see VerticalSpace
 * @see HorizontalGlue
 */
@memo
export function HorizontalSpace(width: number): void {
    Component({ focusable: false, hoverable: false, width: width, height: 0 }) {
        UseComponentInfo({ name: 'HorizontalSpace' })
    }
}

/**
 * Adds a transparent node to the composition that always has the specified height.
 * It forces a certain amount of space between two components in a column.
 * @param height - the height of the component in device-independent pixels
 * @see HorizontalSpace
 * @see VerticalGlue
 */
@memo
export function VerticalSpace(height: number): void {
    Component({ focusable: false, hoverable: false, width: 0, height: height }) {
        UseComponentInfo({ name: 'VerticalSpace' })
    }
}
