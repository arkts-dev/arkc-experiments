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
import {
    Alignment,
    Button, 
    ButtonCornersType, 
    ButtonViewType, 
    ButtonSizeType,
    Color,
    Column,
    ComboBox,
    Container,
    Divider,
    DividerAxis,
    Dropdown,
    Placement,
    DropdownStyle,
    indents,
    OnClick,
    Popup,
    PopupStyle,
    position,
    rememberComboBoxState,
    rememberTextFieldState,
    Row,
    ScrollableColumn,
    SelectionMenu,
    SizePolicy,
    Text,
    TextField,
} from "arktsx.ui"
import { Repeat, rememberMutableState } from "arkui.incremental.runtime"

@memo
export function TabOverlay(): void {
    const popupOutside = rememberMutableState(false)
    const popupExplicitPos = rememberMutableState(false)
    const popupCenter = rememberMutableState(false)
    const popupBottomRight = rememberMutableState(false)
    const comboBoxState1 = rememberComboBoxState(false)
    const comboBoxState2 = rememberComboBoxState(false, 2)
    const dropdownOpen = rememberMutableState(false)
    const selectionMenuVisible = rememberMutableState(false)

    ScrollableColumn({
        contentGap: 16,
        color: Color.Transparent,
    }) {
        Text("Overlay Components — Test Suite", { fontSize: 18 })
        Divider({ axis: DividerAxis.Horizontal })

        // ====== Popup: OutsideContent (default) ======
        Container({ color: Color.rgb(230, 240, 255), padding: indents(12), sizePolicy: SizePolicy.Wrapped }) {
            Column({ contentGap: 8, sizePolicy: SizePolicy.Wrapped }) {
                Text("Popup — OutsideContent (default)", { fontSize: 14 })
                Text("Click OUTSIDE to dismiss. Click INSIDE — stays open.", { fontSize: 11, color: Color.Gray })
                Button({
                    width: 220, height: 36,
                    buttonView: ButtonViewType.Filled,
                    buttonCorners: ButtonCornersType.Rounded,
                    buttonSize: ButtonSizeType.Small,
                    onClick: () => { popupOutside.value = true },
                }, () => { Text("Open OutsideContent Popup", { fontSize: 12 }) })
            }
        }

        if (popupOutside.value) {
            Popup({
                modal: true,
                headerText: "OutsideContent Mode",
                hasCloseButton: true,
                headerBackground: Color.rgb(30, 90, 168),
                headerForeground: Color.White,
                contentBackground: Color.rgb(230, 240, 255),
                onClose: () => { popupOutside.value = false },
            } as PopupStyle, () => {
                Text("Click OUTSIDE the popup — it will close.", { fontSize: 13 })
                Text("Click INSIDE — stays open.", { fontSize: 12, color: Color.Gray })
            })
        }

        Divider({ axis: DividerAxis.Horizontal })

        // ====== Popup: Explicit position ======
        Text("Popup — Explicit Position", { fontSize: 16 })

        Container({ color: Color.rgb(240, 255, 240), padding: indents(12), sizePolicy: SizePolicy.Wrapped }) {
            Column({ contentGap: 8, sizePolicy: SizePolicy.Wrapped }) {
                Text("Popup with explicit position(x, y)", { fontSize: 14 })
                Text("Uses UseOverlayExplicitPosition — clamped to screen edges with 8px margin.", { fontSize: 11, color: Color.Gray })
                Button({
                    width: 220, height: 36,
                    buttonView: ButtonViewType.Filled,
                    buttonCorners: ButtonCornersType.Rounded,
                    buttonSize: ButtonSizeType.Small,
                    onClick: () => { popupExplicitPos.value = true },
                }, () => { Text("Open at position(100, 200)",  { fontSize: 12 }) })
            }
        }

        if (popupExplicitPos.value) {
            Popup({
                modal: true,
                headerText: "Explicit Position",
                hasCloseButton: true,
                headerBackground: Color.rgb(34, 139, 84),
                headerForeground: Color.White,
                contentBackground: Color.rgb(240, 255, 240),
                position: position(100, 200),
                onClose: () => { popupExplicitPos.value = false },
            } as PopupStyle, () => {
                Text("This popup is placed at (100, 200).", { fontSize: 13 })
                Text("Edge-clamped to stay within screen bounds.", { fontSize: 12, color: Color.Gray })
            })
        }

        Divider({ axis: DividerAxis.Horizontal })

        // ====== Popup: Center alignment ======
        Text("Popup — Center Alignment", { fontSize: 16 })

        Container({ color: Color.rgb(255, 240, 255), padding: indents(12), sizePolicy: SizePolicy.Wrapped }) {
            Column({ contentGap: 8, sizePolicy: SizePolicy.Wrapped }) {
                Text("Popup with Alignment.Center", { fontSize: 14 })
                Text("Uses BoxLayout on full-screen surface — alignment overrides all other positioning.", { fontSize: 11, color: Color.Gray })
                Button({
                    width: 220, height: 36,
                    buttonView: ButtonViewType.Filled,
                    buttonCorners: ButtonCornersType.Rounded,
                    buttonSize: ButtonSizeType.Small,
                    onClick: () => { popupCenter.value = true },
                }, () => { Text("Open Centered Popup", { fontSize: 12 }) })
            }
        }

        if (popupCenter.value) {
            Popup({
                modal: true,
                headerText: "Center Alignment",
                hasCloseButton: true,
                headerBackground: Color.rgb(150, 60, 160),
                headerForeground: Color.White,
                contentBackground: Color.rgb(255, 240, 255),
                alignment: Alignment.Center,
                onClose: () => { popupCenter.value = false },
            } as PopupStyle, () => {
                Text("Centered on screen via alignment.", { fontSize: 13 })
                Text("BoxLayout positions by Alignment.Center.", { fontSize: 12, color: Color.Gray })
            })
        }

        Divider({ axis: DividerAxis.Horizontal })

        // ====== Popup: BottomRight alignment ======
        Text("Popup — BottomRight Alignment", { fontSize: 16 })

        Container({ color: Color.rgb(255, 245, 230), padding: indents(12), sizePolicy: SizePolicy.Wrapped }) {
            Column({ contentGap: 8, sizePolicy: SizePolicy.Wrapped }) {
                Text("Popup with Alignment.BottomRight", { fontSize: 14 })
                Text("Positioned at bottom-right corner of the full-screen surface.", { fontSize: 11, color: Color.Gray })
                Button({
                    width: 220, height: 36,
                    buttonView: ButtonViewType.Filled,
                    buttonCorners: ButtonCornersType.Rounded,
                    buttonSize: ButtonSizeType.Small,
                    onClick: () => { popupBottomRight.value = true },
                }, () => { Text("Open Bottom-Right Popup", { fontSize: 12 }) })
            }
        }

        if (popupBottomRight.value) {
            Popup({
                modal: true,
                headerText: "Bottom-Right",
                hasCloseButton: true,
                headerBackground: Color.rgb(200, 110, 30),
                headerForeground: Color.White,
                contentBackground: Color.rgb(255, 245, 230),
                alignment: Alignment.BottomRight,
                onClose: () => { popupBottomRight.value = false },
            } as PopupStyle, () => {
                Text("Positioned at bottom-right of screen.", { fontSize: 13 })
                Text("Uses Alignment.BottomRight via BoxLayout.", { fontSize: 12, color: Color.Gray })
            })
        }

        Divider({ axis: DividerAxis.Horizontal })

        // ====== ComboBox / Dropdown ======
        Text("ComboBox / Dropdown (AnyClick — click anywhere closes)", { fontSize: 16 })

        Container({ color: Color.rgb(255, 255, 230), padding: indents(12), sizePolicy: SizePolicy.Wrapped }) {
            Column({ contentGap: 8, sizePolicy: SizePolicy.Wrapped }) {
                Text("ComboBox — AnyClick mode (A1 fix)", { fontSize: 13 })
                Text("Click anywhere — trigger, item, or outside — dropdown closes.", { fontSize: 11, color: Color.Gray })
                Row({ contentGap: 12, sizePolicy: SizePolicy.Wrapped }) {
                    ComboBox(comboBoxState1, 7, {
                        width: 160, height: 40,
                    }, (item: int, selected: boolean) => {
                        Row({ padding: indents(8, 4), sizePolicy: SizePolicy.Wrapped }) {
                            if (selected) {
                                Text("Item " + (item + 1).toString(), { fontSize: 13 })
                            } else {
                                Text("Item " + (item + 1).toString(), { fontSize: 13, color: Color.Gray })
                                OnClick(() => {
                                    comboBoxState1.selectedItem = item
                                    comboBoxState1.expanded = false
                                })
                            }
                        }
                    })

                    ComboBox(comboBoxState2, 10, {
                        width: 180, height: 40,
                        dropdownStyle: { width: 260, placement: Placement.TopEnd } as DropdownStyle,
                    }, (item: int, selected: boolean) => {
                        Row({ padding: indents(8, 4), sizePolicy: SizePolicy.Wrapped }) {
                            if (selected) {
                                Text("Option " + (item + 1).toString(), { fontSize: 13 })
                            } else {
                                Text("Option " + (item + 1).toString(), { fontSize: 13, color: Color.Gray })
                                OnClick(() => {
                                    comboBoxState2.selectedItem = item
                                    comboBoxState2.expanded = false
                                })
                            }
                        }
                    })
                }
            }
        }

        Button({
            width: 210, height: 36,
            buttonView: ButtonViewType.Filled,
            buttonCorners: ButtonCornersType.Rounded,
            buttonSize: ButtonSizeType.Small,
            onClick: () => { dropdownOpen.value = !dropdownOpen.value },
        }, () => {
            Text(dropdownOpen.value ? "Close Dropdown" : "Open Standalone Dropdown", { fontSize: 12 })
        })

        Dropdown(dropdownOpen.value, {
            x: 300, y: 400,
            width: 200,
            heightPolicy: SizePolicy.Wrapped,
            onClose: () => { dropdownOpen.value = false },
        } as DropdownStyle, () => {
            Repeat(6, (i: int) => {
                Container({
                    padding: indents(8, 4),
                    sizePolicy: SizePolicy.Wrapped,
                    hoverable: true,
                    color: Color.Transparent,
                }) {
                    Text("Item " + (i + 1).toString(), { fontSize: 13 })
                    OnClick(() => { dropdownOpen.value = false })
                }
            })
        })

        Divider({ axis: DividerAxis.Horizontal })

        // ====== SelectionMenu ======
        Text("SelectionMenu (modal — click outside or Escape to close)", { fontSize: 16 })
        Button({
            width: 180, height: 36,
            buttonView: ButtonViewType.Filled,
            buttonCorners: ButtonCornersType.Rounded,
            buttonSize: ButtonSizeType.Small,
            onClick: () => { selectionMenuVisible.value = true },
        }, () => { Text("Show SelectionMenu", { fontSize: 12 }) })

        if (selectionMenuVisible.value) {
            SelectionMenu({
                showPaste: true,
                showCopy: true,
                showCut: true,
                showSelectAll: true,
                modal: true,
                onPaste: () => { console.log("[sel] Paste"); selectionMenuVisible.value = false },
                onCopy: () => { console.log("[sel] Copy"); selectionMenuVisible.value = false },
                onCut: () => { console.log("[sel] Cut"); selectionMenuVisible.value = false },
                onSelectAll: () => { console.log("[sel] Select All"); selectionMenuVisible.value = false },
                onClose: () => { console.log("[sel] dismiss"); selectionMenuVisible.value = false },
            })
        }

        Divider({ axis: DividerAxis.Horizontal })

        // ====== TextField — Context Menu on right-click/long-press ======
        Text("TextField — Right-click selected text for ContextMenu", { fontSize: 16 })

        const textFieldState1 = rememberTextFieldState("Select some text and right-click to see context menu. Select some text and right-click to see context menu")
        TextField(textFieldState1, { widthSpec: "360" })
    }
}
