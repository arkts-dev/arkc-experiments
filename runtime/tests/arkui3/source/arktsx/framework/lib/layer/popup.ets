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
import { Rectangle, PointerEvent } from "arktsx.graphics"
import {
    Easing,
    constAnimation,
    memoize,
    remember,
    rememberAnimatedState,
    rememberMutableState,
    rememberTransition,
} from "arkui.incremental.runtime"
import { ImageByPathSVG, ImageStyle } from "../components/image"
import {
    OnClick,
    OnPointerDown,
    OnPointerDrag,
    OnPointerEnter,
    OnPointerLeave,
    UseLayout,
    UseStyle,
    OnBoundsChange,
    UseOpacity
} from "../components/component"
import { Text } from "../components/text"
import { ComponentBoundsChangedEvent } from "../components/style"
import { Color } from "../graphics/color"
import { Alignment, Column, Indents, Layouts, position, Position, size, SizePolicy } from "../layout"
import { Container } from "../layout/box"
import { AmbientTheme, ThemeStyle } from "../theme/theme"
import { Shapes } from "../theme/shapes"
import { Styles } from "../theme/styles"
import { Layer, LayerStyle } from "./layer"
import { OverlayOptions, UseOverlayDismiss, UseOverlayPosition, PopupPositionParams } from "./overlay"
import { SvgIcons } from "../components/icons"
import { opacity } from "../graphics/filters"

class Defaults {
    opacity: double
    width: int
    fadeDuration: int

    constructor(opacity: double, width: int, fadeDuration: int) {
        this.opacity = opacity
        this.width = width
        this.fadeDuration = fadeDuration
    }
}

const defaults: Defaults = new Defaults(1.0, 250, 150)

export interface PopupOptions {
    // @SuppressWarnings("optional-interface-property")
    headerText?: string
    // @SuppressWarnings("optional-interface-property")
    headerPadding?: Indents
    // @SuppressWarnings("optional-interface-property")
    headerBackground?: Color
    // @SuppressWarnings("optional-interface-property")
    headerForeground?: Color

    // @SuppressWarnings("optional-interface-property")
    contentPadding?: Indents
    // @SuppressWarnings("optional-interface-property")
    contentBackground?: Color

    // @SuppressWarnings("optional-interface-property")
    fadeDuration?: number
    // @SuppressWarnings("optional-interface-property")
    hasCloseButton?: boolean

    // @SuppressWarnings("optional-interface-property")
    draggable?: boolean
    // @SuppressWarnings("optional-interface-property")
    position?: Position
}

/**
 * PopupStyle extends LayerStyle and PopupOptions, inheriting the following from {@link OverlayOptions}
 * (via {@link LayerStyle}):
 *   - modal, onClose, dismissMode
 *
 * PopupOptions fields:
 * headerText - string representing text in the header of the popup. If undefined, popup is created without header.
 * headerPadding - indents around headerText in the header. If undefined, default value is taken from the Ambient theme's
 *                 "Tooltip"/"Header" section.
 * headerBackground - background color of the header. Default is taken from the Ambient theme's "Tooltip"/"Header" section.
 * headerForeground - foreground color of the header. Default is taken from the Ambient theme's "Tooltip"/"Header" section.
 * contentPadding - indents around content in the body.
 * contentBackground - background color of the content.
 * fadeDuration - if greater than 0 applies fade-in effect for the Popup. Measured in milliseconds. Fade-in is transitioned from
 *                zero opacity to LayerStyle.opacity (if undefined default opacity is 1.0).
 * hasCloseButton - if true, places close button in the top right corner of the popup. Click on the button closes popup.
 *                  The close button is displayed if header text is defined.
 * draggable - if true makes, popup draggable with mouse drag or swipe gestures. This setting is ignored if explicit alignment is set.
 * position - used when alignment is undefined. Provides start position where the popup is shown.
 *
 * LayerStyle fields:
 * width - changes the width of the popup. Default width is 250.
 * opacity - sets opacity level of the popup. Default is 1.0.
 * shadow - sets shadow around popup. Default shadow value is 20.
 * onClose - called when popup has to be closed and removed from the hierarchy. Users may put setting some visible flag to false.
 */
export literal class PopupStyle extends LayerStyle implements PopupOptions {
    headerText?: string
    headerPadding?: Indents
    headerBackground?: Color
    headerForeground?: Color
    contentPadding?: Indents
    contentBackground?: Color
    fadeDuration?: number
    hasCloseButton?: boolean
    draggable?: boolean
}

/**
 * @param style - partial style object describing user styles.
 * @param content - optional content which is added to the bottom of the popup's top Column container. contentHeight passed to the
 *                  lambda allows to dynamically compute popup vertical size.
 */
@memo
export function Popup(
    style: PopupStyle,
    @memo
    content: () => void
): void {
    let opacity = style.opacity ?? defaults.opacity
    const transition = style.fadeDuration !== undefined && style.fadeDuration! > 0 ?
        rememberTransition(true, style.fadeDuration!.toInt(), Easing.Linear, (state: double) => state * opacity) :
        rememberAnimatedState(() => constAnimation(opacity))

    Layer(style, () => {
        UseOpacity(transition.value)
        // Forward only sizePolicy to LayeredPaneNode — needed so
        // Layer layout wraps to content instead of stretching full-screen.
        // Full style is applied to the Column below, not here.
        if (style.sizePolicy !== undefined) {
            UseStyle({ sizePolicy: style.sizePolicy })
        }

        // todo: hack! rework!
        if (style.alignment !== undefined) {
            UseLayout(Layouts.Box)
        }

        const contentBounds = rememberMutableState(Rectangle.makeEmpty())
        const boundsReady = rememberMutableState(false)

        UseOverlayDismiss(contentBounds, style)

        Container({ sizePolicy: SizePolicy.Wrapped, color: Color.Transparent }, () => {
            const screenPosition = rememberMutableState(style.position)
            const popupPositionParams = memoize((): PopupPositionParams => {
                return {
                    contentWidth: contentBounds.value.width,
                    contentHeight: contentBounds.value.height,
                    position: style.alignment
                        ? undefined
                        : style.draggable === true
                            ? screenPosition.value
                            : style.position,
                    alignment: style.alignment,
                    margin: 8,
                }
            })
            if (boundsReady.value) {
                UseOverlayPosition(popupPositionParams)
            } else {
                // tdo: rework
                UseOpacity(0)
            }
            
            Column({}, () => {
                UseStyle(ThemeStyle("Tooltip", "Content"))
                UseStyle(style)
                UseStyle({
                    hoverable: true,
                    width: style.width
                        ?? style.size?.width
                        ?? (
                            style.sizePolicy === SizePolicy.Fixed || style.widthPolicy === SizePolicy.Fixed
                                || (style.sizePolicy === undefined && style.widthPolicy === undefined)
                                ? defaults.width.toDouble() : undefined
                        ),
                    heightPolicy: style.heightPolicy ?? (
                        // @SuppressWarnings("implicit-truthiness")
                        style.sizePolicy || style.height || style.size?.height ? undefined : SizePolicy.Wrapped
                    ),
                    color: style.contentBackground,
                    corners: Shapes.toBorder(AmbientTheme().shapes.small)
                })

                OnBoundsChange((event: ComponentBoundsChangedEvent) => {
                    contentBounds.value = Rectangle.makeXYWH(
                        event.globalX.toFloat(), event.globalY.toFloat(),
                        event.width.toFloat(), event.height.toFloat()
                    )
                    boundsReady.value = true
                    style.onBoundsChange?.(event)
                })

                if (style.draggable === true) {
                    const lastDragPosition = rememberMutableState(position(0, 0))
                    OnPointerDown((event: PointerEvent) => { lastDragPosition.value = position(event.x.toFloat(), event.y.toFloat()) })
                    OnPointerDrag((event: PointerEvent) => {
                        let dx = event.x.toFloat() - lastDragPosition.value.x
                        let dy = event.y.toFloat() - lastDragPosition.value.y
                        lastDragPosition.value = position(event.x.toFloat(), event.y.toFloat())

                        screenPosition.value = position(screenPosition.value!.x + dx, screenPosition.value!.y + dy)
                    })
                }

                // @SuppressWarnings("implicit-truthiness")
                if (style.headerText) {
                    const tooltipStyle = ThemeStyle("Tooltip")
                    const headerStyle = Styles.innerStyleOf(tooltipStyle, "Header")
                    Container({
                        color: style.headerBackground ?? headerStyle.backgroundColor,
                        heightPolicy: SizePolicy.Wrapped,
                        padding: style.headerPadding ?? headerStyle.padding,
                        corners: Shapes.toBorder(AmbientTheme().shapes.small),
                    }, () => {
                        Text(style.headerText!, { color: style.headerForeground ?? headerStyle.foreground! })
                        if (style.hasCloseButton === true) {
                            const buttonColor = remember(() => Styles.innerStyleOf(tooltipStyle, "CloseButton").color)
                            const hoveredButtonColor = remember(() => Styles.innerStyleOf(tooltipStyle, "HoveredCloseButton").color)
                            const isHovered = rememberMutableState(false)

                            ImageByPathSVG(SvgIcons.CloseButton, {
                                size: size(18, 18),
                                alignment: Alignment.EndCenter,
                                hoverable: true
                            } as ImageStyle, () => {
                                UseStyle({ foreground: isHovered.value ? hoveredButtonColor : buttonColor })
                                OnPointerEnter((event: PointerEvent) => {
                                    isHovered.value = true
                                    return
                                })
                                OnPointerLeave((event: PointerEvent) => {
                                    isHovered.value = false
                                    return
                                })
                                OnClick((event: PointerEvent) => {
                                    style.onClose?.()
                                    event.consume()
                                })
                            })
                        }
                    })
                }

                Column({
                    widthPolicy: style.sizePolicy === SizePolicy.Wrapped || style.widthPolicy === SizePolicy.Wrapped
                        ? SizePolicy.Wrapped : SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    color: Color.Transparent,

                    padding: style.contentPadding
                }, content)
            })
        })

    })
}

// interface TextPopupOptions {
//     contentText        : string
//     contentForeground  : Color
//     fontSize           : number
// }

// /**
//  * TexPopupStyle extends PopupStyle and has following optional fields along with ones from PopupStyle:
//  *
//  * contentText - string representing text in the popup body. If undefined then popup is created without text content.
//  * contentPadding - indents around contentText in the body. If undefined, default value is taken from the Ambient theme's
//  *                 "Tooltip"/"Content" section.
//  * contentBackground - background color of the content text. Default is taken from the Ambient theme's "Tooltip"/"Content" section.
//  * contentForeground - foreground color of the content text. Default is taken from the Ambient theme's "Tooltip"/"Content" section.
//  */
//  export interface TextPopupStyle extends TextPopupOptions, PopupStyle {}


// /**
//  * TexPopup adds standard text section to the popup body right below the header.
//  * @param style - same as in Popup function.
//  * @param content - optional content is added to the top Column container after content text. See Popup for semantics.
//  */
//  @memo
// export function TextPopup(style: Partial<TextPopupStyle>,
//     @memo
//     content? : () => void
// ) {
//     const contentStyle = Styles.innerStyleOf(AmbientTheme().styles.get("Tooltip"), "Content")
//     if (style.contentPadding === undefined) {
//         style.contentPadding = contentStyle.padding
//     }
//     if (style.contentBackground === undefined) {
//         style.contentBackground = contentStyle.color
//     }
//     Popup(style,
//         () => {
//             if (style.contentText) {
//                 Text(style.contentText, {
//                     oneline: false,
//                     color: style.contentForeground ?? contentStyle.foreground!,
//                     fontSize: style.fontSize
//                 })
//             }
//             content?.()
//         })
// }
