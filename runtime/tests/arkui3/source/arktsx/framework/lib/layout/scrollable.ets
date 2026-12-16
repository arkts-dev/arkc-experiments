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
import { contextLocalScope } from "arkui.incremental.runtime"
import { InternalNamedStates } from "../utils/names"
import { Component, UseComponentInfo } from "../components/component"
import { ThemeStyle } from "../theme/theme"
import { OrientedFlowStyle, UseFlowLayout, withOrientation } from "./flow"
import { Orientation } from "./policy"
import { ScrollAdapter, rememberScrollAdapter } from "./scrollAdapter"
import { StableLayer } from '../components/stableLayer'
import { SizePolicy } from './policy'
import { UseStyle } from '../components/component'
import { Color } from '../graphics'


/**
 * An extended style to configure scrollable containers.
 * @see ScrollableColumn
 * @see ScrollableRow
 */
export interface ScrollableFlowStyle extends OrientedFlowStyle {
    /**
     * The relative alignment of all content within this container.
     * It ranges from 0 to 1, where 0 is the content start and 1 is its end.
     */
    // @SuppressWarnings("optional-interface-property")
    initialOffset?: float
    /**
     * It specifies whether to automatically scroll to the end of the content when it is resized.
     */
    // @SuppressWarnings("optional-interface-property")
    autoScrollToEnd?: boolean
}

/**
 * A scrollable container that places its children in a horizontal sequence.
 * @param style - options to modify the container's style
 * @param content - content of the container
 * @see ScrollableColumn
 * @see Scrollable
 */
@memo
export function ScrollableRow(
    style: ScrollableFlowStyle,
    @memo
    content?: () => void
): void {
    const adapter = rememberScrollAdapter(style.initialOffset, style.autoScrollToEnd)
    Scrollable(adapter, withOrientation(Orientation.Horizontal, style), content)
}


/**
 * A scrollable container that places its children in a vertical sequence.
 * @param style - options to modify the container's style
 * @param content - content of the container
 * @see ScrollableRow
 * @see Scrollable
 */
@memo
export function ScrollableColumn(
    style: ScrollableFlowStyle,
    @memo
    content?: () => void
): void {
    const adapter = rememberScrollAdapter(style.initialOffset, style.autoScrollToEnd)
    Scrollable(adapter, withOrientation(Orientation.Vertical, style), content)
}


/**
 * A scrollable container that places its children sequentially.
 * @param orientation - orientation of children's placement
 * @param style - options to modify the container's style
 * @param content - content of the container
 * @see ScrollableColumn
 * @see ScrollableRow
 */
@memo
export function Scrollable(
    adapter: ScrollAdapter,
    style: OrientedFlowStyle,
    @memo
    content?: () => void,
): void {
    Component(ThemeStyle("Container")) {
        if (content) {
            UseComponentInfo({ name: "Scrollable" })
            UseFlowLayout(style, adapter)
            contextLocalScope(InternalNamedStates.SCROLL_CONTEXT, adapter) {
                // TODO: experimental, make [cacheable] render-based feature not a separate component
                if (style.cacheable == true) {
                    StableLayer({
                        color: Color.Transparent,
                        sizePolicy: style.orientation == Orientation.Vertical ? SizePolicy.Wrapped : SizePolicy.Stretched,
                        widthPolicy: style.orientation == Orientation.Horizontal ? SizePolicy.Wrapped : SizePolicy.Stretched,
                    }, () => {
                        UseFlowLayout({
                            orientation: style.orientation,
                            contentAlignment: style.contentAlignment,
                            contentHorizontalAlignment: style.contentHorizontalAlignment,
                            contentVerticalAlignment: style.contentVerticalAlignment,
                            contentGap: style.contentGap,
                            contentGapStretched: style.contentGapStretched,
                            contentStretched: style.contentStretched,
                        })
                        content()
                    })
                } else {
                    content()
                }
            }
        }
    }
}

