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
import { memoize, rememberMutableState } from "arkui.incremental.runtime"
import { Rectangle } from "arktsx.graphics"
import { Orientation, SizePolicy } from "../layout/policy"
import { Layer, LayerStyle } from "../layer/layer"
import { OverlayOptions, UseOverlayDismiss, PopupPositionParams, UseOverlayPosition, Placement } from "../layer/overlay"
import { OnBoundsChange, UseComponentInfo, UseOpacity } from "./component"
import { ComponentBoundsChangedEvent } from "./style"
import { ScrollableFlowStyle, Scrollable } from "../layout/scrollable"
import { withOrientation, appendDefinedFlowStyle, OrientedFlowStyle } from "../layout/flow"
import { Alignment } from "../layout/alignment"
import { ThemeStyle } from "../theme/theme"
import { Container, rememberScrollAdapter } from "../layout"
import { appendDefinedStyle } from "./style"
import { Color } from "../graphics/color"
import { ScrollBarStyle } from "./scrollbar"

/**
 * An extended style to configure {@link Dropdown}.
 */
export interface DropdownStyle extends ScrollableFlowStyle, OverlayOptions {
    /** Styling for the scrollbar. Only relevant when content exceeds maxHeight/maxWidth. */
    // @SuppressWarnings("optional-interface-property")
    scrollBarStyle?: ScrollBarStyle
    /** Preferred placement relative to the anchor. Default is {@link Placement.BottomStart}. */
    // @SuppressWarnings("optional-interface-property")
    placement?: Placement
    /** If true, automatically flip placement when there is not enough space on the preferred side. */
    // @SuppressWarnings("optional-interface-property")
    flipEnabled?: boolean
}

/**
 * Dropdown component.
 *
 * @param expanded - indicates if Dropdown expanded or collapsed
 * @param style - style {@link DropdownStyle} of Dropdown
 * @param content - content of Dropdown
 * @param anchorBounds - global bounds of the anchor element for positioning the dropdown
 */
@memo
export function Dropdown(
    expanded: boolean,
    style?: DropdownStyle,
    @memo
    content?: () => void,
    anchorBounds?: Rectangle
): void {
    const scrollable = rememberScrollAdapter(style?.initialOffset, style?.autoScrollToEnd)
    if (expanded) {
        Layer({
            x: style?.x,
            y: style?.y,
            width: style?.width,
            height: style?.height,
        } as LayerStyle, () => {
            UseComponentInfo({ name: "Dropdown" })
            const contentBounds = rememberMutableState(Rectangle.makeEmpty())
            const boundsReady = rememberMutableState(false)

            UseOverlayDismiss(contentBounds, style)

            const flowStyle = memoize<OrientedFlowStyle>(() => {
                const s: OrientedFlowStyle = {}
                // Scrollable needs theme corners/stroke/shadow so content is clipped to the
                // same shape as the outer Container — otherwise content overflows past rounded corners.
                const dropdownTheme = ThemeStyle("Dropdown")
                // @SuppressWarnings("implicit-truthiness")
                if (dropdownTheme) {
                    appendDefinedStyle(s, dropdownTheme)
                }
                s.heightPolicy = SizePolicy.Wrapped
                s.contentAlignment = Alignment.StartCenter
                if (style !== undefined) {
                    // @SuppressWarnings("redundant-non-null-assertion")
                    appendDefinedFlowStyle(s, style!)
                }
                return withOrientation(style?.orientation ?? Orientation.Vertical, s)
            })

            Container({ sizePolicy: SizePolicy.Wrapped, color: Color.Transparent }, () => {
                // Delay positioning until content is measured to avoid a first-frame flicker:
                // without boundsReady, UseOverlayPosition runs with contentHeight=0 / contentWidth=0,
                // which for TopEnd/TopStart placements puts the dropdown at anchor.right (visually
                // to the side of the trigger) before jumping to the correct position on the next frame.
                const posParams = memoize((): PopupPositionParams => {
                    return {
                        anchorBounds: anchorBounds,
                        contentWidth: contentBounds.value.width,
                        contentHeight: contentBounds.value.height,
                        placement: style?.placement ?? Placement.BottomStart,
                        margin: 8,
                        flipEnabled: style?.flipEnabled
                    }
                })
                if (boundsReady.value) {
                    UseOverlayPosition(posParams)
                } else {
                    // tdo: rework
                    UseOpacity(0)
                }
                Scrollable(scrollable, flowStyle, () => {
                    OnBoundsChange((event: ComponentBoundsChangedEvent) => {
                        contentBounds.value = Rectangle.makeXYWH(
                            event.globalX.toFloat(), event.globalY.toFloat(),
                            event.width.toFloat(), event.height.toFloat()
                        )
                        boundsReady.value = true
                    })
                    content?.()
                })
            })
        })
    }
}