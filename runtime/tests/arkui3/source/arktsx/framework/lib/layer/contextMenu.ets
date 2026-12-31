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
import { MouseEventButton, OS, Platform, PointerEvent, Rectangle } from "arktsx.graphics"
import {
    memoize,
    MutableState,
    mutableState,
    rememberMutableState,
    rememberNumberTransition,
    Repeat,
} from "arkui.incremental.runtime"
import { Alignment } from "../layout/alignment"
import { position, Position } from "../layout/position"
import { Size, size } from "../layout/size"
import { OnBoundsChange, OnClick, OnPointerDown, OnPointerLongPress, OnResize, UseStyle, UseOpacity } from "../components/component"
import { Layer, LayerStyle } from "./layer"
import { OverlayOptions, DismissMode, UseOverlayDismiss, UseOverlayPosition, PopupPositionParams, Placement } from "./overlay"
import { Column, Row, FlowStyle, OrientedFlowStyle } from "../layout/flow"
import { AmbientTheme, ThemeStyle } from "../theme/theme"
import { Text, TextStyle } from "../components/text"
import { Container } from "../layout/box"
import { SizePolicy } from "../layout/policy"
import { Image } from "../components/image"
import { HorizontalSpace } from "../components/spacer"
import { indents } from "../layout/indents"
import { Color } from "../graphics/color"
import { opacity } from "../graphics/filters"
import { ComponentBoundsChangedEvent } from "../components/style"

export class ContextMenuController {
    private _shown = mutableState(false)

    public get shown(): boolean {
        return this._shown.value
    }

    public show(): void {
        this._shown.value = true
    }

    public hide(): void {
        this._shown.value = false
    }
}

export enum Positioning {
    Component,
    Point
}

export interface ContextMenuOptions {
    // @SuppressWarnings("optional-interface-property")
    positioning?: Positioning
    // @SuppressWarnings("optional-interface-property")
    onShow?: () => void
}

export enum IconPosition {
    Left,
    Right
}

export literal class ContextMenuPopupStyle extends FlowStyle implements ContextMenuOptions, OverlayOptions {
    positioning?: Positioning
    onShow?: () => void
    modal?: boolean
    onClose?: () => void
    dismissMode?: DismissMode
    dismissButton?: MouseEventButton
    iconPosition?: IconPosition
    placement?: Placement
}

export interface MenuItemDescriptor {
    text: string
    // @SuppressWarnings("optional-interface-property")
    separatorLine?: boolean
    onClick: () => void
    // @SuppressWarnings("optional-interface-property")
    icons?: string
    // @SuppressWarnings("optional-interface-property")
    description?: string
    // @SuppressWarnings("optional-interface-property")
    foreground?: Color
}

/**
 * Renders a context menu popup at a given position.
 * Unlike ContextMenu, this does not handle trigger events — caller controls visibility.
 */
@memo
export function ContextMenuPopup(
    menuPosition: Position,
    style: ContextMenuPopupStyle,
    menuItems: MenuItemDescriptor[],
    onDismissRequest?: () => void
): void {
    Layer({
        modal: true,
        onClose: onDismissRequest,
        dismissMode: DismissMode.AnyClick,
    } as LayerStyle, () => {
        const contentBounds = rememberMutableState(Rectangle.makeEmpty())
        const boundsReady = rememberMutableState(false)

        UseOverlayDismiss(contentBounds, {
            onClose: onDismissRequest,
            dismissMode: DismissMode.AnyClick,
            dismissButton: MouseEventButton.ButtonLeft,
        } as OverlayOptions)

        const popupSize = rememberMutableState(Size.Zero)

        Column({
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            maxWidth: 180,
            clippable: true,
            onResize: (event: ComponentBoundsChangedEvent) => {
                popupSize.value = size(event.width, event.height)
                contentBounds.value = Rectangle.makeXYWH(
                    event.globalX.toFloat(), event.globalY.toFloat(),
                    event.width.toFloat(), event.height.toFloat()
                )
                boundsReady.value = true
            },
        }, () => {
            UseStyle(ThemeStyle("ContextMenu"))

            const positionParams = memoize((): PopupPositionParams => {
                return {
                    anchorBounds: Rectangle.makeXYWH(menuPosition.x.toFloat(), menuPosition.y.toFloat(), 0.0f, 0.0f),
                    contentWidth: popupSize.value.width.toFloat(),
                    contentHeight: popupSize.value.height.toFloat(),
                    placement: style.placement ?? Placement.BottomStart,
                    margin: 0.0f,
                    flipEnabled: false,
                }
            })
            if (boundsReady.value) {
                UseOverlayPosition(positionParams)
            } else {
                // tdo: rework
                UseOpacity(0)
            }

            const itemWidth: MutableState<double> = rememberMutableState<double>(0)

            Repeat(menuItems.length, (index: int) => {
                const item = menuItems[index.toInt()]
                ContextMenuItem(item, style.iconPosition ?? IconPosition.Left, itemWidth, () => {
                    OnClick((event: PointerEvent) => {
                        item.onClick()
                    })
                })
                if (item.separatorLine == true) {
                    Container({
                        padding: indents(0),
                        height: 1,
                        width: itemWidth.value,
                        color: Color.Transparent,
                    }, () => {
                        Container({
                            height: 1,
                            color: AmbientTheme().colors.background.primary,
                        })
                    })
                }
            })
        })
    })
}

@memo
export function ContextMenu(
    controller: ContextMenuController,
    style: ContextMenuPopupStyle,
    menuItems: MenuItemDescriptor[]
): void {
    if (Platform.isMobile()) {
        OnPointerLongPress((event: PointerEvent) => {
            controller.show()
            style.onShow?.()
        })
    }
    else if (Platform.os == OS.Web) {
        OnClick((event: PointerEvent) => {
            if (event.button == MouseEventButton.ButtonLeft) {
                controller.show()
                style.onShow?.()
            }
        })
    }
    else {
        OnClick((event: PointerEvent) => {
            if (event.button == MouseEventButton.ButtonRight) {
                controller.show()
                style.onShow?.()
            }
        })
    }

    const ownerSize = rememberMutableState(Size.Zero)
    const ownerPosition = rememberMutableState(Position.Zero)
    const clickPosition = rememberMutableState(Position.Zero)

    OnBoundsChange((event: ComponentBoundsChangedEvent) => {
        ownerSize.value = size(event.width, event.height)
        ownerPosition.value = position(event.globalX.toFloat(), event.globalY.toFloat())
    })

    OnPointerDown((event: PointerEvent) => { clickPosition.value = position(event.x.toFloat(), event.y.toFloat()) })
    const opacityAnimation = rememberNumberTransition(controller.shown, 200)

    if (controller.shown) {
        Layer({
            modal: true,
            onClose: () => { controller.hide(); style.onClose?.() }
        } as LayerStyle, () => {
            const contentBounds = rememberMutableState(Rectangle.makeEmpty())
            const boundsReady = rememberMutableState(false)

            UseOverlayDismiss(contentBounds, {
                onClose: () => { controller.hide(); style.onClose?.() },
                dismissMode: DismissMode.AnyClick,
            } as OverlayOptions)

            const popupSize = rememberMutableState(Size.Zero)
            Column({
                filters: opacity(opacityAnimation.value),
                consumeEvents: true,
                sizePolicy: SizePolicy.Wrapped,
                maxWidth: 180,
                clippable: true,
                visible: !(popupSize.value.width == 0 || popupSize.value.height == 0),
            } as OrientedFlowStyle, () => {
                UseStyle(ThemeStyle("ContextMenu"))
                UseStyle(style)
                OnResize((event: ComponentBoundsChangedEvent) => {
                    popupSize.value = size(event.width, event.height)
                    contentBounds.value = Rectangle.makeXYWH(
                        event.globalX.toFloat(), event.globalY.toFloat(),
                        event.width.toFloat(), event.height.toFloat()
                    )
                    boundsReady.value = true
                })

                const positionParams = memoize((): PopupPositionParams => {
                    return {
                        anchorBounds: Rectangle.makeXYWH(
                            (style.positioning === Positioning.Component ? ownerPosition.value.x : clickPosition.value.x).toFloat(),
                            (style.positioning === Positioning.Component ? ownerPosition.value.y : clickPosition.value.y).toFloat(),
                            // @SuppressWarnings("union-call")
                            (style.positioning === Positioning.Component ? ownerSize.value.width : 0).toFloat(),
                            // @SuppressWarnings("union-call")
                            (style.positioning === Positioning.Component ? ownerSize.value.height : 0).toFloat()
                        ),
                        contentWidth: popupSize.value.width.toFloat(),
                        contentHeight: popupSize.value.height.toFloat(),
                        placement: style.placement ?? Placement.BottomStart,
                        margin: 0.0f,
                        flipEnabled: false,
                    }
                })
                if (boundsReady.value) {
                    UseOverlayPosition(positionParams)
                } else {
                    // tdo: rework
                    UseOpacity(0)
                }

                const itemWidth: MutableState<double> = rememberMutableState<double>(0)

                Repeat(menuItems.length, (index: int) => {
                    const item = menuItems[index.toInt()]
                    ContextMenuItem(item, style.iconPosition ?? IconPosition.Left, itemWidth, () => {
                        OnClick((event: PointerEvent) => {
                            item.onClick()
                            controller.hide()
                            style.onClose?.()
                            event.consume()
                        })
                    })
                    if (item.separatorLine == true) {
                        Container({
                            padding: indents(0),
                            height: 1,
                            width: itemWidth.value,
                            color: Color.Transparent,
                        }, () => {
                            Container({ height: 1, color: AmbientTheme().colors.background.primary })
                        })
                    }
                })
            })
        })
    }
}

@memo
export function ContextMenuItem(
    itemDescriptor: MenuItemDescriptor,
    iconPosition: IconPosition,
    itemWidth: MutableState<double>,
    @memo()
    content?: () => void
): void {
    const isHovered = rememberMutableState<boolean>(false)
    const isPressed = rememberMutableState<boolean>(false)

    const hoveredStyle = ThemeStyle("ContextMenu", "ContextMenuItemHovered")
    const normalStyle = ThemeStyle("ContextMenu", "ContextMenuItem")
    const foreground: Color | undefined = (isHovered.value || isPressed.value)
        ? hoveredStyle.foreground
        : normalStyle.foreground

    Row({
        sizePolicy: SizePolicy.Wrapped,
        contentGapStretched: true,
        hoverable: true,
        onPointerDown: (event: PointerEvent) => { isPressed.value = true },
        onPointerUp: (event: PointerEvent) => { isPressed.value = false },
        onPointerLeave: (event: PointerEvent) => { isHovered.value = false; isPressed.value = false },
        onPointerEnter: (event: PointerEvent) => { isHovered.value = true },
        onResize: (event: ComponentBoundsChangedEvent) => {
            itemWidth.value = Math.max(itemWidth.value, event.width)
        },
    } as OrientedFlowStyle, () => {
        UseStyle(normalStyle)
        if (isHovered.value || isPressed.value) {
            UseStyle(hoveredStyle)
        }

        Row({
            contentAlignment: Alignment.StartCenter,
            color: Color.Transparent,
            sizePolicy: SizePolicy.Wrapped,
            contentGap: 16
        }, () => {
            if (iconPosition == IconPosition.Left) {
                if (itemDescriptor.icons != undefined) {
                    Image(itemDescriptor.icons!, undefined, () => {
                        UseStyle(ThemeStyle("ContextMenu", "Icons"))
                        if (itemDescriptor.foreground) {
                            UseStyle({ foreground: itemDescriptor.foreground })
                        }
                    })
                }
                Text(itemDescriptor.text, { foreground: foreground }, () => {
                    if (itemDescriptor.foreground) {
                        UseStyle({ foreground: itemDescriptor.foreground })
                    }
                })
            } else {
                Text(itemDescriptor.text, { foreground: foreground }, () => {
                    if (itemDescriptor.foreground) {
                        UseStyle({ foreground: itemDescriptor.foreground })
                    }
                })
            }
        })
        if (iconPosition == IconPosition.Right) {
            if (itemDescriptor.icons != undefined) {
                HorizontalSpace(120)
                Image(itemDescriptor.icons!, undefined, () => {
                    UseStyle(ThemeStyle("ContextMenu", "Icons"))
                    if (itemDescriptor.foreground) {
                        UseStyle({ foreground: itemDescriptor.foreground })
                    }
                })
            }
        }
        if (itemDescriptor.description != undefined) {
            HorizontalSpace(60)
            Text(itemDescriptor.description!, undefined, () => {
                UseStyle(ThemeStyle("ContextMenu", "Description"))
                if (itemDescriptor.foreground) {
                    UseStyle({ foreground: itemDescriptor.foreground })
                }
            })
        }

        content?.()
    })
}
