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
import { rememberMutableState, rememberNumberTransition } from 'arkui.incremental.runtime'
import { AnimatedVisibility } from './visibility'
import { Component, OnClick, UseComponentInfo, UseStyle } from '../component'
import { Style } from '../style'
import { ImageCore } from '../image'
import { HorizontalSpace } from '../spacer'
import { Style } from '../style'
import { Color, ImagePainter, pathPainterSVG, rotateAt } from '../../graphics'
import { Alignment, Column, indents, Row, SizePolicy, UseBoxLayout } from '../../layout'
import { AmbientTheme, Shapes } from '../../theme'

export interface CollapsibleStyle extends CustomCollapsibleStyle {
    /**
     * It specifies whether the content of the `Collapsible` component should initially be expanded or not.
     */
    // @SuppressWarnings("optional-interface-property")
    initiallyExpanded?: boolean
}

export interface CustomCollapsibleStyle extends Style {
    /**
     * The duration of the expand/collapse animation.
     * By default, the animation will last 300 ms.
     */
    // @SuppressWarnings("optional-interface-property")
    duration?: int
    /**
     * The color of the separator between header and content.
     * If it is not specified, the separator will not be created.
     */
    // @SuppressWarnings("optional-interface-property")
    separatorColor?: Color
    /**
     * The height of the separator between header and content in device-independent pixels (1 by default).
     */
    // @SuppressWarnings("optional-interface-property")
    separatorHeight?: number
    /**
     * A custom painter for the expand/collapse icon.
     */
    // @SuppressWarnings("optional-interface-property")
    iconPainter?: ImagePainter
    /**
     * The width and the height of the rotating icon in device-independent pixels (9 by default).
     */
    // @SuppressWarnings("optional-interface-property")
    iconSize?: number
    /**
     * The amount of device-independent pixels between the icon and the text (9 by default).
     */
    // @SuppressWarnings("optional-interface-property")
    iconTextGap?: number
    /**
     * This property specifies that the icon should be placed after the text (false by default).
     */
    // @SuppressWarnings("optional-interface-property")
    iconAfterText?: boolean
}

/**
 * A content area which can be collapsed and expanded.
 * @param style - options to modify the container's style
 * @param header - content of the header
 * @param content - content of the collapsible area
 */
@memo
export function Collapsible(
    style: CollapsibleStyle,
    @memo header: () => void,
    @memo content?: () => void
): void {
    const expanded = rememberMutableState(style.initiallyExpanded === true)
    CollapsibleImpl('Collapsible', style, expanded.value, () => {
        OnClick(() => { expanded.value = !expanded.value })
        header()
    }, content)
}

/**
 * A content area which can be collapsed and expanded by the parameter.
 * @param style - options to modify the container's style
 * @param expanded - specifies whether the collapsible area should be expanded or not
 * @param header - content of the header
 * @param content - content of the collapsible area
 */
@memo
export function CustomCollapsible(
    style: CustomCollapsibleStyle,
    expanded: boolean,
    @memo header: () => void,
    @memo content?: () => void
): void {
    CollapsibleImpl('CustomCollapsible', style, expanded, header, content)
}

@memo
export function CollapsibleImpl(
    name: string,
    style: CustomCollapsibleStyle,
    expanded: boolean,
    @memo header: () => void,
    @memo content?: () => void
): void {
    Column({
        heightPolicy: SizePolicy.Wrapped,
        contentAlignment: Alignment.StartTop,
    }) {
        UseComponentInfo({ name: name })
        UseStyle(style)
        Row({
            color: Color.Transparent,
            height: 24,
            contentAlignment: Alignment.StartCenter,
            foreground: undefined,
        }) {
            const iconAtRight = style.iconAfterText === true
            if (!iconAtRight) {
                const rotation = rememberNumberTransition(expanded, duration(style))
                CollapsibleIcon(iconSize(style), 90 - 180 * rotation.value, style.iconPainter)
                HorizontalSpace(iconTextGap(style))
            }
            header()
            // @SuppressWarnings("implicit-truthiness")
            if (iconAtRight && content) {
                const rotation = rememberNumberTransition(expanded, duration(style))
                HorizontalSpace(iconTextGap(style))
                CollapsibleIcon(iconSize(style), 90 + 180 * rotation.value, style.iconPainter)
            }
        }
        if (content) {
            AnimatedVisibility(expanded, {
                color: Color.Transparent,
                duration: style.duration,
                animateHeight: true,
                slide: Alignment.CenterTop,
                fadeTo: 0,
                clippable: true,
                corners: Shapes.toBorder(AmbientTheme().shapes.medium),
            }) {
                Column({
                    color: Color.Transparent,
                    heightPolicy: SizePolicy.Wrapped,
                    contentAlignment: Alignment.StartTop,
                }) {
                    if (style.iconAfterText !== true) {
                        UseStyle({ padding: indents(iconSize(style) + iconTextGap(style), 0, 0, 0) })
                    }
                    content?.()
                }
            }
        }
    }
}

@memo
function CollapsibleIcon(size: number, angle: number, painter?: ImagePainter) {
    Component({ width: size, height: size }) {
        UseBoxLayout()
        ImageCore(painter ?? pathPainterSVG('M0,11.5a1.494,1.494,0,0,1-.936-.329,1.5,1.5,0,0,1-.234-2.108L2.079,5-1.171.937A1.5,1.5,0,0,1-.937-1.171a1.5,1.5,0,0,1,2.108.234l4,5a1.5,1.5,0,0,1,0,1.874l-4,5A1.5,1.5,0,0,1,0,11.5Z', AmbientTheme().colors.base.primary), {
            transforms: rotateAt(Double.toFloat(angle)),
        })
    }
}

function duration(style: CustomCollapsibleStyle): int {
    return style.duration ?? 300
}

function iconSize(style: CustomCollapsibleStyle): number {
    return style.iconSize ?? 9
}

function iconTextGap(style: CustomCollapsibleStyle): number {
    return style.iconTextGap ?? 9
}

function separatorHeight(style: CustomCollapsibleStyle): number {
    return style.separatorHeight ?? style.stroke?.build()?.bottom ?? 1
}

function separatorColor(style: CustomCollapsibleStyle): Color | undefined {
    return style.separatorColor ?? style.stroke?.build()?.color
}
