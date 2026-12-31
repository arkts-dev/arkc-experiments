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
import { rememberMutableState } from "arkui.incremental.runtime"
import { Popup, PopupStyle } from "../layer/popup"
import { AmbientTheme, ThemeStyle } from "../theme/theme"
import { SizePolicy } from "../layout/policy"
import { Row } from "../layout/flow"
import { indents } from "../layout/indents"
import { Color } from "../graphics/color"
import { UseStyle, ComponentBoundsChangedEvent } from "../components"
import { Container } from "../layout/box"
import { Text } from "../components/text"
import { PointerEvent } from "arktsx.graphics"

export interface SelectionMenuOptions {
    showPaste: boolean
    showCopy: boolean
    showCut: boolean
    showSelectAll: boolean
    // @SuppressWarnings("optional-interface-property")
    hidden?: boolean
    // @SuppressWarnings("optional-interface-property")
    onResize?: (event: ComponentBoundsChangedEvent) => void
    onPaste: () => void
    onCopy: () => void
    onCut: () => void
    onSelectAll: () => void
    // @SuppressWarnings("optional-interface-property")
    onClose?: () => void
}

export class MenuStyle extends PopupStyle implements SelectionMenuOptions {
    // @SuppressWarnings("late-initialization")
    showPaste!: boolean
    // @SuppressWarnings("late-initialization")
    showCopy!: boolean
    // @SuppressWarnings("late-initialization")
    showCut!: boolean
    // @SuppressWarnings("late-initialization")
    showSelectAll!: boolean
    hidden?: boolean
    // @SuppressWarnings("late-initialization")
    onPaste!: () => void
    // @SuppressWarnings("late-initialization")
    onCopy!: () => void
    // @SuppressWarnings("late-initialization")
    onCut!: () => void
    // @SuppressWarnings("late-initialization")
    onSelectAll!: () => void
}

/**
 * Non modal menu for selection related clipboard actions.
 */
@memo
export function SelectionMenu(
    style: MenuStyle,
): void {
    Popup({
        contentBackground: Color.Transparent,
        // Non-modal, as in the reference: a modal layer blocks pointer
        // dispatch to ALL lower layers (see PointerEventHandler
        // lookForHoveredItems), so text-selection knobs under the menu
        // would never receive taps/drags while the menu is open.
        modal: false,
        focusable: false,
        sizePolicy: SizePolicy.Wrapped,
        onClose: style.onClose,
    }) {
        UseStyle(ThemeStyle("SelectionMenu"))
        UseStyle(style)
        Row({
            padding: indents(5),
            color: Color.Transparent,
            sizePolicy: SizePolicy.Wrapped,
            contentGap: 2,
        }) {
            if (style.showPaste) {
                MenuButton("Paste", style.hidden ?? false, style.onPaste)
            }

            if (style.showCopy) {
                MenuButton("Copy", style.hidden ?? false, style.onCopy)
            }

            if (style.showCut) {
                MenuButton("Cut", style.hidden ?? false, style.onCut)
            }

            // @SuppressWarnings("implicit-truthiness")
            if (style.onSelectAll) {
                MenuButton("Select All", style.hidden ?? false, style.onSelectAll)
            }
        }
    }
}

@memo
function MenuButton(text: string, hidden: boolean, handler?: () => void): void {
    const selectColor = (AmbientTheme().isDark ? Color.White : Color.Black)
    const boxColor = rememberMutableState(selectColor.withOpacity(0.05.toFloat()))

    Container(ThemeStyle("SelectionMenu", "MenuButton")) {
        UseStyle({
            focusable: false,
            sizePolicy: SizePolicy.Wrapped,
            color: boxColor.value,
            onPointerDown: (event: PointerEvent) => {
                if (!hidden) boxColor.value = selectColor.withOpacity(0.5.toFloat())
                event.consume()
            },
            onPointerEnter: (event: PointerEvent) => {
                if (!hidden) boxColor.value = selectColor.withOpacity(0.3.toFloat())
            },
            onPointerLeave: (event: PointerEvent) => {
                if (!hidden) boxColor.value = selectColor.withOpacity(0.1.toFloat())
            },
            onPointerUp: (event: PointerEvent) => {
                event.consume()
            },
            onClick: (event: PointerEvent) => {
                if (!hidden) {
                    handler?.()
                    event.consume()
                }
            }
        })

        Text(text)
        return
    }
}


export const SCROLL_TAP_WIDTH: number = 48
