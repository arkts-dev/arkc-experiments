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

/// TODO : theming and testing !

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    MutableState,
    mutableState,
    Repeat,
    remember,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import { CustomCollapsible, CustomCollapsibleStyle } from './collapsible'
import { OnClick, UseComponentInfo, UseStyle } from '../component'
import { Spacer } from '../spacer'
import { Color } from '../../graphics'
import { Column, Container, Indents, SizePolicy } from '../../layout'
import { ThemeStyle } from '../../theme'

export interface AccordionStyle extends CustomCollapsibleStyle {
    /**
     * It specifies the index at which contents of the `Accordion` component should initially be expanded.
     */
    // @SuppressWarnings("optional-interface-property")
    initiallyExpanded?: int
}

export interface MultiAccordionStyle extends CustomCollapsibleStyle {
    /**
     * It specifies indices at which contents of the `MultiAccordion` component should initially be expanded.
     */
    // @SuppressWarnings("optional-interface-property")
    initiallyExpanded?: (index: int) => boolean
}

/**
 * A content area which can be collapsed and expanded.
 * @param style - options to modify the container's style
 * @param count - amount of collapsible panel in the container
 * @param header - content of the header by its index
 * @param content - content of the collapsible area by its index
 */
@memo
export function Accordion(
    style: AccordionStyle,
    count: int,
    @memo header: (index: int) => void,
    @memo content: (index: int) => void,
): void {
    const expanded = rememberMutableState<int>(style.initiallyExpanded ?? 0)
    AccordionImpl('Accordion', style, count, (index: int) => index === expanded.value, (index: int) => {
        OnClick(() => { expanded.value = expanded.value === index ? -1 : index })
        header(index)
    }, content)
}

/**
 * A content area which can be collapsed and expanded.
 * @param style - options to modify the container's style
 * @param count - amount of collapsible panel in the container
 * @param header - content of the header by its index
 * @param content - content of the collapsible area by its index
 */
@memo
export function MultiAccordion(
    style: MultiAccordionStyle,
    count: int,
    @memo header: (index: int) => void,
    @memo content: (index: int) => void
): void {
    const expanded = remember<Array<MutableState<boolean>>>(() => {
        return arrayOf<MutableState<boolean>>(count, (index: int) => mutableState(style.initiallyExpanded?.(index) === true))
    })
    AccordionImpl('MultiAccordion', style, count, (index: int) => expanded[index].value, (index: int) => {
        OnClick(() => { expanded[index].value = !expanded[index].value })
        header(index)
    }, content)
}

@memo
export function CustomAccordion(
    style: CustomCollapsibleStyle,
    count: int,
    expanded: (index: int) => boolean,
    @memo header: (index: int) => void,
    @memo content: (index: int) => void
): void {
    AccordionImpl('CustomAccordion', style, count, expanded, header, content)
}

@memo
function AccordionImpl(
    name: string,
    style: CustomCollapsibleStyle,
    count: int,
    expanded: (index: int) => boolean,
    @memo header: (index: int) => void,
    @memo content: (index: int) => void
) {
    Column({ color: Color.Transparent }) {
        UseComponentInfo({ name: name })
        UseStyle({
            padding: Indents.Zero,
            heightPolicy: SizePolicy.Wrapped,
        })
        Repeat(count, (index: int) => {
            if (index > 0) CollapsibleSeparator(style)
            Spacer(8, 8)
            CustomCollapsible(style, expanded(index), () => {
                UseStyle(ThemeStyle('Collapsible', 'Header'))
                header(index)
            }, () => {
                content(index)
            })
        })
    }
}

function arrayOf<T>(length: int, ctor: (index: int) => T): Array<T> {
    return new Array<T>(length, ctor)
}

@memo
function CollapsibleSeparator(style: CustomCollapsibleStyle) {
    if (style.separatorColor || style.stroke) {
        Container({
            color: style.separatorColor ?? style.stroke?.build().color,
            height: style.separatorHeight ?? style.stroke?.build().start ?? 1,
        })
    }
}
