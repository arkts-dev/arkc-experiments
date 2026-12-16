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
import { Key, PointerEvent, Rectangle } from "arktsx.graphics"
import {
    memoize,
    mutableState,
    MutableState,
    remember,
    rememberMutableState,
    Repeat,
} from "arkui.incremental.runtime"
import { roundedCorners } from "../graphics"
import {
    Span,
    Alignment,
    SizePolicy,
    Container,
    Row,
    appendDefinedFlowStyle,
} from "../layout"
import { Color } from "../graphics/color"
import {
    Dropdown,
    DropdownStyle
} from "./dropdown"
import {
    Placement,
    DismissMode
} from "../layer/overlay"
import {
    ImageByPathSVG,
    ImageStyle
} from "./image"
import { indents } from "../layout/indents"
import {
    Component,
    OnClick,
    UseStyle,
    OnBoundsChange,
    UseComponentInfo,
} from "./component"
import { ThemeStyle } from "../theme/theme"
import {
    appendDefinedStyle,
    Style,
    ComponentBoundsChangedEvent
} from "./style"
import { stroke } from "../graphics/stroke"
import {
    TextField,
    TextFieldState,
    CursorIndex
} from "./textField"
import {
    rememberFocusState,
    Focusable
} from "../window/eventHandlers/focusEventHandler"
import { Text } from "./text"
import { SvgIcons } from "./icons"

/**
 * Options to configure a default icon of {@link ComboBox}.
 */
export interface IconOptions {
    /**
     * The icon.
     * Visible is default.
     */
    // @SuppressWarnings("optional-interface-property")
    visible?: boolean,
    /**
     * Style of an icon.
     */
    // @SuppressWarnings("optional-interface-property")
    style?: Style
}

/**
 * Options to configure a default underline of {@link ComboBox}.
 */
export interface UnderlineOptions {
    /**
     * Color of an underline.
     */
    // @SuppressWarnings("optional-interface-property")
    color?: Color,
    /**
     * Width of an underline.
     */
    // @SuppressWarnings("optional-interface-property")
    width?: number,
    /**
     * Height of an underline.
     */
    // @SuppressWarnings("optional-interface-property")
    height?: number
}

/**
 * An extended style to configure {@link ComboBox}.
 *
 * {@link ComboBoxEditableStyle} extends this with editable-specific callbacks.
 */
export interface ComboBoxStyle extends Style {
    /** Icon appearance (visibility, style). Dropdown arrow by default. */
    // @SuppressWarnings("optional-interface-property")
    iconOptions?: IconOptions
    /** Underline color and dimensions below the text field. */
    // @SuppressWarnings("optional-interface-property")
    underlineOptions?: UnderlineOptions
    /** Dropdown overlay configuration — placement, flip, dismiss mode, size, etc. */
    // @SuppressWarnings("optional-interface-property")
    dropdownStyle?: DropdownStyle
    /** Called when the dropdown opens. */
    // @SuppressWarnings("optional-interface-property")
    onOpen?: () => void
    /** Called when the dropdown closes. */
    // @SuppressWarnings("optional-interface-property")
    onClose?: () => void
}

/**
 * The state of ComboBox.
 */
export class ComboBoxState implements ExpandedState {
    private _expanded: MutableState<boolean>
    private _selectedItem: MutableState<int>

    constructor(expanded: boolean = false, selectedItem: int = 0) {
        this._expanded = mutableState(expanded)
        this._selectedItem = mutableState(selectedItem)
    }

    /**
     * Sets the state of ComboBox to expanded or not.
     */
    public set expanded(newValue: boolean) {
        this._expanded.value = newValue
    }

    /**
     * Gets if ComboBox is in expanded state or not.
     */
    public get expanded(): boolean {
        return this._expanded.value
    }

    /**
     * Sets the index of a selected item.
     */
    public set selectedItem(newValue: int) {
        this._selectedItem.value = newValue
    }

    /**
     * Gets the index of a selected item.
     */
    public get selectedItem(): int {
        return this._selectedItem.value
    }
}

/**
 * Creates a ComboBox state.
 *
 * @param expanded - indicates if a ComboBox list is expanded or not
 * @param selectedItem - the initial index of a selected item
 * @returns a new state of {@link ComboBox}
 *
 */
@memo
export function rememberComboBoxState(expanded: boolean, selectedItem: int = 0): ComboBoxState {
    return remember(() => new ComboBoxState(expanded, selectedItem))
}

/**
 * Renders the dropdown arrow icon.
 *
 * Shared between {@link ComboBox} and {@link ComboBoxEditable}.
 */
@memo
function ComboBoxArrowIcon(
    expanded: boolean,
    iconOptions?: IconOptions
): void {
    // TODO: use expanded for arrow rotation animation when transforms are supported
    // const rotation = rememberNumberTransition(expanded, 150)
    const composedIcon = memoize<ImageStyle>((): ImageStyle => {
        const iconBase = ThemeStyle("ComboBox", "Icon")
        const s: ImageStyle = {}
        // @SuppressWarnings("implicit-truthiness")
        if (iconBase) appendDefinedStyle(s, iconBase)
        const iconStyle = iconOptions?.style
        // @SuppressWarnings("implicit-truthiness")
        if (iconStyle) appendDefinedStyle(s, iconStyle)
        // TODO: transforms property not available in current framework
        // s.transforms = rotateAt(-180 * rotation.value)
        return s
    })
    ImageByPathSVG(SvgIcons.DropArrow, composedIcon)
}

/**
 * Minimal interface for dropdown state — matches both
 * {@link ComboBoxState} and {@link ComboBoxEditableState}.
 */
export interface ExpandedState {
    expanded: boolean
}

/**
 * Shared dropdown spawning logic for {@link ComboBox} and {@link ComboBoxEditable}.
 *
 * Encapsulates dropdown measurement, position calculation, and rendering
 * that was previously duplicated between the two components.
 */
@memo
function DropdownStyled(
    state: ExpandedState,
    comboBoxRect: MutableState<Rectangle>,
    comboBoxStyle: ComboBoxStyle | undefined,
    dropdownStyle: DropdownStyle | undefined,
    @memo
    items: () => void
): void {
    const dropdownStyleComposed = memoize(() => {
        const s: DropdownStyle = {}
        s.heightPolicy = SizePolicy.Wrapped
        s.contentAlignment = Alignment.StartCenter
        // @SuppressWarnings("implicit-truthiness")
        if (dropdownStyle) {
            // @SuppressWarnings("redundant-non-null-assertion")
            appendDefinedFlowStyle(s, dropdownStyle!)
        }

        // Inherit trigger width as dropdown width when not explicitly set
        if (dropdownStyle?.width === undefined && comboBoxStyle?.width != undefined) {
            s.width = comboBoxStyle?.width
        }
        s.placement = dropdownStyle?.placement ?? Placement.BottomStart
        s.flipEnabled = dropdownStyle?.flipEnabled
        s.dismissMode = DismissMode.AnyClick
        if (dropdownStyle?.onClose !== undefined) {
            s.onClose = () => {
                if (!state.expanded) return
                // @SuppressWarnings("redundant-non-null-assertion")
                dropdownStyle!.onClose!()
            }
        } else {
            s.onClose = () => {
                if (!state.expanded) return
                state.expanded = false
            }
        }
        return s
    })

    Dropdown(state.expanded, dropdownStyleComposed, () => {
        items()
    }, comboBoxRect.value)
}

/**
 * ComboBox component.
 *
 * @param state - state {@link ComboBoxState} of a ComboBox.
 * @param count - a count of items in a dropdown
 * @param style - style {@link ComboBoxStyle} of ComboBox.
 * @param content - content of a dropdown or a selected item.
 *      This is a callback function is invoked to provide an item of a dropdown or a selected item.
 *      @param index - an index of a current item, isn't valid if 'selected' param is true
 *      @param selected - indicates if an item is a selected one or an item of dropdown
 *
 */
@memo
export function ComboBox(
    state: ComboBoxState,
    count: int,
    style?: ComboBoxStyle,
    @memo
    content?: (index: int, selected: boolean) => void
): void {
    const comboBoxRect = rememberMutableState(Rectangle.makeEmpty())
    Container(ThemeStyle("ComboBox"), () => {
        UseComponentInfo({ name: "ComboBox" })
        UseStyle(style)
        OnBoundsChange((event: ComponentBoundsChangedEvent) => {
            comboBoxRect.value = Rectangle.makeXYWH(
                event.globalX.toFloat(),
                event.globalY.toFloat(),
                event.width.toFloat(),
                event.height.toFloat()
            )
        })
        OnClick((event: PointerEvent) => {
            state.expanded = !state.expanded
            state.expanded ? style?.onOpen?.() : style?.onClose?.()
            event.consume()
        })

        Row({
            color: Color.Transparent,
            heightPolicy: SizePolicy.Wrapped,
            contentGapStretched: true
        }) {
            Container({
                color: Color.Transparent,
                clippable: true,
                sizePolicy: SizePolicy.Wrapped,
            }) {
                content?.(state.selectedItem, true)
            }

            if (style?.iconOptions?.visible ?? true) {
                Container({
                    color: Color.Transparent,
                    clippable: true,
                    sizePolicy: SizePolicy.Wrapped,
                }) {
                    ComboBoxArrowIcon(state.expanded, style?.iconOptions)
                }
            }
        }

        DropdownStyled(
            state,
            comboBoxRect,
            style,
            style?.dropdownStyle,
            () => {
                Repeat(count, (idx: int) => {
                    const isSelected = idx === state.selectedItem
                    content?.(idx, isSelected)
                })
            }
        )
    })
}

/* Editable ComboBox */

/**
 * An extended style to configure {@link ComboBoxEditable}.
 */
export interface ComboBoxEditableStyle extends ComboBoxStyle {
    // @SuppressWarnings("optional-interface-property")
    onValueChanged?: (value: string) => void
    // @SuppressWarnings("optional-interface-property")
    onSubmit?: (value: string) => void
}

/**
 * The state of ComboBoxEditable.
 */
export class ComboBoxEditableState extends TextFieldState implements ExpandedState {
    private _expanded: MutableState<boolean>

    constructor(
        text: MutableState<string | undefined>,
        focusable: Focusable,
        selection: MutableState<Span>,
        cursorIndex: MutableState<CursorIndex>,
        expanded: boolean = false,
    ) {
        super(text, focusable, selection, cursorIndex)
        this._expanded = mutableState(expanded)
    }

    /**
     * Sets the state of ComboBoxEditable to expanded or not.
     */
    public set expanded(newValue: boolean) {
        this._expanded.value = newValue
    }

    /**
     * Gets if ComboBoxEditable is in expanded state or not.
     */
    public get expanded(): boolean {
        return this._expanded.value
    }
}

/**
 * Creates a ComboBoxEditable state.
 *
 * @param expanded - indicates if a ComboBoxEditable list is expanded or not
 * @param text - the initial text value
 * @returns a new state of {@link ComboBoxEditable}
 */
@memo
export function rememberComboBoxEditableState(expanded: boolean, text: string | undefined): ComboBoxEditableState {
    const textState = rememberMutableState(text)
    const focusable = rememberFocusState()
    const selection = rememberMutableState(Span.empty)
    const cursorIndex = rememberMutableState(new CursorIndex(0, false))
    return remember(() => new ComboBoxEditableState(textState, focusable, selection, cursorIndex, expanded))
}

/**
 * ComboBoxEditable component.
 *
 * @param state - state {@link ComboBoxEditableState} of a ComboBox.
 * @param comboBoxItems - a items in a dropdown
 * @param style - style {@link ComboBoxEditableStyle} of ComboBoxEditable.
 * @param content - content of a dropdown.
 *      This is a callback function is invoked to provide an item of a dropdown.
 *      @param value - an value of a current item
 *
 *
 */
@memo
export function ComboBoxEditable(
    state: ComboBoxEditableState,
    comboBoxItems: Array<string>,
    style?: ComboBoxEditableStyle,
    @memo
    content?: (value: string, selected: boolean) => void
): void {
    const comboBoxRect = rememberMutableState(Rectangle.makeEmpty())
    const items = rememberMutableState(comboBoxItems)
    const selectedItem = rememberMutableState(-1)

    const baseStyle = ThemeStyle("ComboBox")
    const composed = memoize(() => {
        const s: Style = {}
        // @SuppressWarnings("implicit-truthiness")
        if (baseStyle) {
            appendDefinedStyle(s, baseStyle)
        }
        // @SuppressWarnings("implicit-truthiness")
        if (style) {
            // @SuppressWarnings("redundant-non-null-assertion")
            appendDefinedStyle(s, style!)
        }
        return s
    })

    Container(composed, () => {
        UseComponentInfo({ name: "ComboBoxEditable" })
        OnBoundsChange((event: ComponentBoundsChangedEvent) => {
            comboBoxRect.value = Rectangle.makeXYWH(
                event.globalX.toFloat(),
                event.globalY.toFloat(),
                event.width.toFloat(),
                event.height.toFloat()
            )
        })
        OnClick(() => {
            state.expanded = !state.expanded
            state.expanded ? style?.onOpen?.() : style?.onClose?.()
        })

        Container({ color: Color.Transparent, clippable: true }, () => {
            const iconVisible = style?.iconOptions?.visible ?? true
            if (iconVisible) {
                UseStyle({
                    padding: indents(0, 0, 24, 0),
                })
            }
            TextField(state, {
                sizePolicy: SizePolicy.Stretched,
                color: Color.Transparent,
                stroke: stroke(0),
                onValueChanged: (value) => {
                    state.expanded = true
                    items.value = comboBoxItems.filter(item => {
                        return item.toLowerCase().indexOf(value.toLowerCase()) > -1
                    })
                },
                onKeyDown: (event) => {
                    // @SuppressWarnings("non-exhaustive-switch")
                    switch (event.key) {
                        case Key.Down:
                            selectedItem.value < items.value.length - 1 ? selectedItem.value++ : selectedItem.value = 0
                            break
                        case Key.Up:
                            selectedItem.value > 0 ? selectedItem.value-- : selectedItem.value = items.value.length - 1
                            break
                        case Key.Enter:
                            style?.onSubmit?.(state.text)
                            state.text = items.value[selectedItem.value]
                            state.expanded = false
                            break
                    }
                },
            })

        })

        if (style?.iconOptions?.visible ?? true) {
            ComboBoxArrowIcon(state.expanded, style?.iconOptions)
        }

        Component({
            hoverable: false,
            focusable: false,
            width: style?.underlineOptions?.width ?? ThemeStyle("ComboBox")?.width ?? 0,
            height: style?.underlineOptions?.height ?? ThemeStyle("ComboBox", "Underline").height ?? 0,
            alignment: Alignment.CenterBottom,
            color: style?.underlineOptions?.color ?? ThemeStyle("ComboBox", "Underline")?.color ?? Color.Black,
        })

        DropdownStyled(
            state,
            comboBoxRect,
            style,
            style?.dropdownStyle,
            () => {
                Repeat(items.value.length, (index: int) => {
                    if (index == selectedItem.value) {
                        content?.(items.value[index], true)
                    } else {
                        content?.(items.value[index], false)
                    }
                })
            }
        )
    })
}

export interface SelectStyle extends Style {
    items: string[]
    selectedIndex: MutableState<int>
}

@memo
export function SelectItem(item: string, index: int, isSelected: boolean, onSelect: (i: int) => void): void {
    Container({
        padding: indents(10, 6),
        backgroundColor: isSelected ? Color.rgb(33, 150, 243) : Color.rgb(240, 240, 240),
        corners: roundedCorners(6),
    }) {
        Text(item, {
            fontSize: 13,
            foreground: isSelected ? Color.White : Color.rgb(80, 80, 80),
        })
        OnClick((): void => { onSelect(index) })
    }
}

@memo
export function Select(style: SelectStyle): void {
    Row({ contentGap: 4, contentAlignment: Alignment.Center }) {
        UseComponentInfo({ name: "Select" })
        Repeat(style.items.length, (i: int) => {
            SelectItem(style.items[i], i, i === style.selectedIndex.value, (idx: int): void => { style.selectedIndex.value = idx })
        })
    }
}
