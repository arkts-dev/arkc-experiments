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
import { LazyOrientedFlowStyle, LazyScrollableOptions } from "./LazyOptions"
import { Orientation } from "./policy"
import { SizePolicy } from "./policy"
import { Color } from "../graphics/color"

/**
 * A {@link LazyScrollableList} style.
 */
export interface LazyScrollableListStyle extends LazyOrientedFlowStyle {
}

/** @internal */
export interface LazyFlowListStyle extends LazyOrientedFlowStyle {
}

/** @internal */
export interface LazyFlowListOptions extends LazyScrollableOptions {
    orientation: Orientation
    contentGap: number
}

/**
 * @internal
 */
@memo()
export function lazyFlowListStyle(style: Partial<LazyScrollableListStyle>): Partial<LazyFlowListStyle> {
    const newStyle: Partial<LazyFlowListStyle> = {
        lazy: style.lazy,
        contentGap: style.contentGap,
        orientation: style.orientation,
        color: Color.Transparent,
    }
    if (style.orientation == Orientation.Vertical) {
        newStyle.heightPolicy = SizePolicy.Wrapped
    } else {
        newStyle.widthPolicy = SizePolicy.Wrapped
    }
    return newStyle
}
