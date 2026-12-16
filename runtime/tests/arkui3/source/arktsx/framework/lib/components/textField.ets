/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
    Key,
    KeyboardEvent,
    RectHeightMode,
    RectWidthMode,
    Rect,
    FontStyle,
    Platform,
    Paragraph,
    TextBox,
    KeyboardModifiers,
    CursorPositionIgnoredFlag,
    InputTextEventType,
    PointerEvent,
    TextInputEvent,
    RectExt,
    MouseEventButton
} from "arktsx.graphics"
import { SelectionMenu } from "../selection/menu"
import { ContextMenuPopup, MenuItemDescriptor, IconPosition } from "../layer/contextMenu"
import { Placement } from "../layer/overlay"
import {
    rememberMutableState,
    blinkAnimation,
    constAnimation,
    MutableState,
    NodeAttach,
    remember,
    rememberAnimator,
    sampledValue,
} from "arkui.incremental.runtime"
import { CurrentWindowWidth } from "../window"
import {
    Component,
    ComponentNode,
    UseStyle,
    UseLayout,
    UseComponentInfo,
    OnPointerDown,
    OnPointerUp,
    OnKeyDown,
    OnKeyUp,
    OnTextInput,
    OnDoubleClick,
    OnPointerDrag,
    OnPointerLongPress,
} from "./component"

import {
    ComponentType
} from "./types"

import {
    UseTextOptions,
    TextOverflow,
    TextLayouterType
} from "./text"
import {
    Span,
    Layout,
    Alignment,
    Position,
    Constraints,
    BoxLayout,
    SizePolicy,
    Row,
    Size,
    size,
    indents,
    Indents,
} from "../layout"
import { Layer } from "../layer"
import {
    ComponentEvent,
    ComponentEventType,
    ComponentBoundsChangedEvent,
} from "./style"
import {
    TextDrawer,
    TextLayout,
    ParagraphHolder
} from "./text"
import {
    ThemeStyle,
    AmbientTheme,
} from "../theme"
import {
    CurrentWindow,
    focusBy,
} from "../window"
import {
    FontFamily,
    Color,
    stroke
} from "../graphics"
import { CursorIndex } from "./cursorIndex"
import { TextFieldState, rememberTextFieldState, DragDelta, GeometryController } from "./textFieldState"
import { TextFieldCoreNode, TextFieldParagraphHolder } from "./textFieldParagraphHolder"
import {
    TextFieldStyle, PASSWORD_TRANSFORM, SelectionStyle, MergeTextFieldStyles,
    TextCommitReason,
} from "./textFieldStyle"
import { Stripe, KnobSide, MenuController, KnobController, Knob, ComputeMenuPosition, StripeNode, KnobNode } from "./textFieldKnob"

// Re-export from split files
export { CursorIndex } from "./cursorIndex"
export { TextFieldState, rememberTextFieldState } from "./textFieldState"
export { DragDelta, GeometryController } from "./textFieldState"
export { TextFieldCoreNode, TextFieldParagraphHolder } from "./textFieldParagraphHolder"
export {
    TextCursorOptions, TextCursorStyle, TextCommitReason,
    TextFieldOptions, PlaceholderOptions, TextFieldStyle,
    MergeTextFieldStyles, PASSWORD_TRANSFORM, SelectionStyle
} from "./textFieldStyle"
export { Stripe, KnobSide, MenuController, KnobController, Knob, ComputeMenuPosition, StripeNode, KnobNode } from "./textFieldKnob"

const SCROLL_TAP_WIDTH = 48
const LINE_THRESHOLD = 2 / 3

class TextFieldCoreLayout extends TextLayout<TextFieldCoreNode> {
    protected override applyConstraints(node: ComponentNode, textSize: Size, constraints: Constraints, clampToConstraints: boolean, resolvedWidth?: double): Size {
        return textSize
    }

    protected override createParagraphHolder(textNode: TextFieldCoreNode): ParagraphHolder<TextFieldCoreNode> {
        return new TextFieldParagraphHolder(textNode)
    }
}

@memo
function ApplyCursor(
    geometry: GeometryController,
    cursorIndex: CursorIndex,
    _text: string,
    pagination: boolean,
    cursorWidth: number
) {
    geometry.cursorIndex = cursorIndex
    geometry.cursorWidth = cursorWidth.toFloat()
    geometry.pagination = pagination

    ComponentNode.byContext('ApplyCursor').requestRedraw()
}


@memo
function ApplyTextDrag(geometry: GeometryController,
    dragStart: Position,
    dragCurrent: Position) {

    geometry.setDragPosition(dragStart, dragCurrent)
    ComponentNode.byContext('ApplyTextDrag').requestRedraw()
}

class TextBoxLayout extends BoxLayout {
    private geometry: GeometryController

    constructor(geometry: GeometryController) {
        super()
        this.geometry = geometry
    }

    protected override layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number) {
        const parentX = node.parentComponent?.globalX ?? 0
        const parentY = node.parentComponent?.globalY ?? 0
        const parentWidth = node.parentComponent?.boxWidth ?? 0
        const parentHeight = node.parentComponent?.boxHeight ?? 0

        const boundX = node.globalX.toFloat() - parentX.toFloat()
        const boundY = node.globalY.toFloat() - parentY.toFloat()
        this.geometry.wrapperBounds = Rect.create(boundX, boundY, boundX + width.toFloat(), boundY + height.toFloat())

        const components = node.components
        const textComponent = components[0] as TextFieldCoreNode
        // @SuppressWarnings("unchecked-cast")
        const drawer = textComponent.drawer as TextDrawer
        const cursorComponent = components[1]

        const glyphIndex = this.geometry.cursorIndex.glyphIndex
        const forward = this.geometry.cursorIndex.forward
        if (glyphIndex >= 0) {
            const holder = drawer.paragraphHolder
            if (holder) {
                const paragraph = holder.paragraph
                const symbolBox: TextBox[] = paragraph.getRectsForRange(glyphIndex, glyphIndex + 1, RectHeightMode.TIGHT, RectWidthMode.TIGHT)
                if (symbolBox.length == 1) {
                    const symbolRect = symbolBox[0].rect

                    this.geometry.updateCursorPosition((forward ? symbolRect.right : symbolRect.left).toFloat(), Math.floor(symbolRect.top).toFloat())
                    cursorComponent.boxHeight = this.geometry.cursorHeight = Math.max(Math.ceil((symbolRect.bottom - symbolRect.top)), holder.defaultLineHeight).toFloat()

                    this.geometry.updateTextPosition(paragraph.longestLine)
                }
            }
        }

        this.geometry.textPosition = this.geometry.applyDragDelta(this.geometry.textPosition,
            Math.min(textComponent.boxWidth + cursorComponent.boxWidth, Math.max(0, textComponent.boxWidth + cursorComponent.boxWidth - node.boxWidth)).toFloat(),
            Math.min(textComponent.boxHeight, Math.max(0, textComponent.boxHeight - node.boxHeight)).toFloat())

        const textX = x + this.geometry.textPosition.x
        const textY = y + this.geometry.textPosition.y

        if (textComponent.style.visible) {
            super.layoutChild(textComponent, textX, textY)
        }

        if (cursorComponent.style.visible) {
            const cursorX = textX + this.geometry.cursorBounds.left
            const cursorY = textY + Math.ceil(this.geometry.cursorBounds.top)
            super.layoutChild(cursorComponent, cursorX, cursorY)
        }

        // Display selection stripes and knobs
        const layer = findFirstLayer(node)
        // @SuppressWarnings("implicit-truthiness")
        if (components.length >= 4 && layer &&
            components[2].isKind(ComponentType.StripeNode) &&
            components[3].isKind(ComponentType.StripeNode)
        ) {
            const layerComponents = layer.components[0].components
            if (layerComponents.length == 2 &&
                layerComponents[0].isKind(ComponentType.KnobNode) &&
                layerComponents[1].isKind(ComponentType.KnobNode)
            ) {
                // ################### Left ###################
                const leftStripe = components[2] as StripeNode
                const leftKnob = layerComponents[0] as KnobNode
                leftKnob.stripeSize = size(leftStripe.boxWidth, leftStripe.boxHeight)

                if (leftKnob.pressed) {
                    leftKnob.style.x = leftKnob.dragPosition.x - leftKnob.pressOffset.x
                    leftKnob.style.y = leftKnob.dragPosition.y - leftKnob.pressOffset.y

                    const leftX = leftKnob.style.x + leftKnob.style.width - leftStripe.boxWidth - node.globalX
                    const height = leftStripe.selectionRect.bottom - leftStripe.selectionRect.top
                    const selectionTop = y + this.geometry.textPosition.y + Math.ceil(leftStripe.selectionRect.top)
                    let leftY = leftKnob.style.y - leftStripe.boxHeight - node.globalY
                    leftY = leftY > selectionTop + height * LINE_THRESHOLD.toFloat() || leftY < selectionTop - height * LINE_THRESHOLD.toFloat() ?
                        leftY : selectionTop
                    super.layoutChild(leftStripe, leftX, leftY)

                    let horizontalScroll = node.globalX + SCROLL_TAP_WIDTH.toFloat() - (leftX + leftStripe.boxWidth)
                    if (horizontalScroll >= 0) {
                        horizontalScroll = Math.min(horizontalScroll, SCROLL_TAP_WIDTH)
                    } else {
                        horizontalScroll = leftX + leftStripe.boxWidth - (node.globalX + node.boxWidth - SCROLL_TAP_WIDTH.toFloat())
                        if (horizontalScroll >= 0) {
                            horizontalScroll = -Math.min(horizontalScroll, SCROLL_TAP_WIDTH)
                        } else {
                            horizontalScroll = 0
                        }
                    }

                    let verticalScroll = leftKnob.style.y - (node.globalY + node.boxHeight - leftKnob.boxHeight)
                    if (verticalScroll >= 0) {
                        verticalScroll = -Math.min(verticalScroll, leftKnob.boxHeight)
                    } else {
                        verticalScroll = leftKnob.boxHeight + node.globalY - leftKnob.style.y
                        if (verticalScroll >= 0) {
                            verticalScroll = Math.min(verticalScroll, leftKnob.boxHeight)
                        } else {
                            verticalScroll = 0
                        }
                    }
                    leftKnob.applyDragScroll(horizontalScroll.toFloat(), verticalScroll.toFloat())
                } else {
                    const leftX = this.geometry.textPosition.x + leftStripe.selectionRect.left - leftStripe.boxWidth
                    const leftY = this.geometry.textPosition.y + Math.ceil(leftStripe.selectionRect.top)
                    super.layoutChild(leftStripe, x + leftX, y + leftY)

                    leftKnob.style.x = node.globalX + x + leftX - leftKnob.style.width + leftStripe.boxWidth
                    leftKnob.style.y = node.globalY + y + leftY + leftStripe.boxHeight
                    leftKnob.applyDragScroll(0, 0)
                }

                const leftVM = leftKnob.visibilityMargins
                leftKnob.style.visible = !(leftKnob.style.x + leftKnob.style.width < parentX.toFloat() - leftVM.start ||
                    leftKnob.style.x > parentX.toFloat() + parentWidth.toFloat() + leftVM.end ||
                    leftKnob.style.y + leftKnob.style.height < parentY.toFloat() - leftVM.top ||
                    leftKnob.style.y > parentY.toFloat() + parentHeight.toFloat() + leftVM.bottom)
                // style.x/y are plain fields (no dirty side effect), and the
                // knob lives inside a Layer/Surface with FreeLayout, which only
                // repositions children when the whole ancestor chain is dirty.
                // requestRedraw() marks the knob alone, so the knob would keep
                // its mount-time position and its stale bounds would fail the
                // hit test. markScrollDirty() dirties the chain without forcing
                // a re-measure of the fixed-size knob.
                leftKnob.markScrollDirty()

                // ################### Right ###################
                const rightStripe = components[3] as StripeNode
                const rightKnob = layerComponents[1] as KnobNode
                rightKnob.stripeSize = size(rightStripe.boxWidth, rightStripe.boxHeight)

                if (rightKnob.pressed) {
                    rightKnob.style.x = rightKnob.dragPosition.x - rightKnob.pressOffset.x
                    rightKnob.style.y = rightKnob.dragPosition.y - rightKnob.pressOffset.y

                    const rightX = rightKnob.style.x - node.globalX
                    const height = rightStripe.selectionRect.bottom - rightStripe.selectionRect.top
                    const selectionTop = y + this.geometry.textPosition.y + Math.ceil(rightStripe.selectionRect.top)
                    let rightY = rightKnob.style.y - rightStripe.boxHeight - node.globalY
                    rightY = rightY > selectionTop + height * LINE_THRESHOLD.toFloat() || rightY < selectionTop - height * LINE_THRESHOLD.toFloat() ?
                        rightY : selectionTop
                    super.layoutChild(rightStripe, rightX, rightY)

                    let horizontalScroll = rightX - (node.globalX + node.boxWidth - SCROLL_TAP_WIDTH.toFloat())
                    if (horizontalScroll >= 0) {
                        horizontalScroll = -Math.min(horizontalScroll, SCROLL_TAP_WIDTH)
                    } else {
                        horizontalScroll = node.globalX + SCROLL_TAP_WIDTH.toFloat() - rightX
                        if (horizontalScroll >= 0) {
                            horizontalScroll = Math.min(horizontalScroll, SCROLL_TAP_WIDTH)
                        } else {
                            horizontalScroll = 0
                        }
                    }

                    let verticalScroll = rightKnob.style.y - (node.globalY + node.boxHeight - rightStripe.boxHeight)
                    if (verticalScroll >= 0) {
                        verticalScroll = -Math.min(verticalScroll, rightStripe.boxHeight)
                    } else {
                        verticalScroll = rightStripe.boxHeight + node.globalY - rightKnob.style.y
                        if (verticalScroll >= 0) {
                            verticalScroll = Math.min(verticalScroll, rightStripe.boxHeight)
                        } else {
                            verticalScroll = 0
                        }
                    }
                    rightKnob.applyDragScroll(horizontalScroll.toFloat(), verticalScroll.toFloat())
                } else {
                    const rightX: number = this.geometry.textPosition.x + rightStripe.selectionRect.right // Explicit type for Panda TS linter
                    const rightY: number = this.geometry.textPosition.y + Math.ceil(rightStripe.selectionRect.top)
                    super.layoutChild(rightStripe, x + rightX, y + rightY)

                    rightKnob.style.x = node.globalX + x + rightX
                    rightKnob.style.y = node.globalY + y + rightY + rightStripe.boxHeight
                    rightKnob.applyDragScroll(0, 0)
                }

                const rightVM = rightKnob.visibilityMargins
                rightKnob.style.visible = !(rightKnob.style.x + rightKnob.style.width < parentX.toFloat() - rightVM.start ||
                    rightKnob.style.x > parentX.toFloat() + parentWidth.toFloat() + rightVM.end ||
                    rightKnob.style.y + rightKnob.style.height < parentY.toFloat() - rightVM.top ||
                    rightKnob.style.y > parentY.toFloat() + parentHeight.toFloat() + rightVM.bottom)
                rightKnob.markScrollDirty()
            }
        }
    }
}

function findFirstLayer(node: ComponentNode): ComponentNode | undefined {
    if (node.hasChildLayers) {
        // @SuppressWarnings("redundant-non-null-assertion")
        for (let child = node.firstChild; child; child = child!.nextSibling) {
            // @SuppressWarnings("redundant-non-null-assertion")
            if (child!.isKind(ComponentType.LayeredPaneNode)) return child as ComponentNode
        }
    }
    return undefined
}

@memo
function TextFieldCore(
    text: string,
    selection: Span,
    selectionBackground: Color,
    selectionForeground: Color,
    textStyle?: TextFieldStyle,
): void {
    NodeAttach(() => new TextFieldCoreNode(), (node: TextFieldCoreNode) => {
        UseLayout(remember<Layout>(() => new TextFieldCoreLayout()))
        UseStyle({
            hoverable: false,
            focusable: false,
            gradient: textStyle?.textForegroundGradient,
        })
        UseComponentInfo({name: "TextFieldCore"})
        UseStyle(ThemeStyle("Text"))
        UseStyle({ gradient: textStyle?.textForegroundGradient })
        UseStyle(textStyle)

        // @SuppressWarnings("redundant-non-null-assertion", "implicit-truthiness")
        if (textStyle) UseTextOptions(textStyle!)

        node.text = text
        node.applyTextFieldCoreOptions(
            selection,
            selectionBackground,
            selectionForeground,
            textStyle
        )
    })
}

@memo
function ResolveText(text: string, focused: boolean, style?: TextFieldStyle): string {
    const placeholderText = style?.placeholderText
    if (text.length > 0 || style === undefined || placeholderText === undefined) {
        return text
    }

    if (focused && style?.placeholderCloseOnFocus === true) {
        return text
    }

    // @SuppressWarnings("implicit-truthiness")
    return (placeholderText && (placeholderText.length > 0)) ? placeholderText : text
}

@memo
function ResolveForeground(text: string, focused: boolean, style?: TextFieldStyle): Color {
    const placeholderText = style?.placeholderText
    if (text.length > 0 || style === undefined || placeholderText === undefined) {
        return style?.foreground ?? ThemeStyle("TextField").foreground ?? Color.Black
    }

    if (focused && style?.placeholderCloseOnFocus === true) {
        return style?.foreground ?? ThemeStyle("TextField").foreground ?? Color.Black
    }

    if (placeholderText.length > 0) {
        return style?.placeholderTextStyle?.foreground ?? ThemeStyle("TextField", "Placeholder").foreground ?? Color.Gray
    }

    return style?.foreground ?? ThemeStyle("TextField").foreground ?? Color.Black
}

@memo
function ResolveFontSize(text: string, focused: boolean, style?: TextFieldStyle): number | undefined {
    const placeholderText = style?.placeholderText
    if (text.length > 0 || style === undefined || placeholderText === undefined) {
        return style?.fontSize
    } else if (focused && style?.placeholderCloseOnFocus === true) {
        return style?.fontSize
    // @SuppressWarnings("implicit-truthiness")
    } else if (placeholderText && placeholderText.length > 0) {
        return style?.placeholderTextStyle?.fontSize ?? style?.fontSize
    }

    return style?.fontSize

}

@memo
function ResolveFontStyle(text: string, focused: boolean, style?: TextFieldStyle): FontStyle | undefined {
    const placeholderText = style?.placeholderText
    if (text.length > 0 || style === undefined || placeholderText === undefined) {
        return style?.fontStyle
    } else if (focused && style?.placeholderCloseOnFocus === true) {
        return style?.fontStyle
    // @SuppressWarnings("implicit-truthiness")
    } else if (placeholderText && placeholderText.length > 0) {
        return style?.placeholderTextStyle?.fontStyle ?? style?.fontStyle
    }
    return style?.fontStyle
}

@memo
function ResolveFontFamily(text: string, focused: boolean, style?: TextFieldStyle): FontFamily | undefined {
    const placeholderText = style?.placeholderText
    if (text.length > 0 || style === undefined || placeholderText === undefined) {
        return style?.fontFamily
    } else if (focused && style?.placeholderCloseOnFocus === true) {
        return style?.fontFamily
    // @SuppressWarnings("implicit-truthiness")
    } else if (placeholderText && placeholderText.length > 0) {
        return style?.placeholderTextStyle?.fontFamily ?? style?.fontFamily
    }

    return style?.fontFamily
}

@memo
function IsCursorVisible(focused: boolean, alwaysShow: boolean, animation: boolean): boolean {
    return (focused || alwaysShow) && animation
}

@memo
export function TextField(
    state: TextFieldState,
    style?: TextFieldStyle,
    @memo
    content?: () => void,
): void {
    const focused = rememberMutableState<boolean>(false)

    const cursorAnimator = rememberAnimator<boolean, boolean>(
        false,
        (value: boolean) => value
            ? blinkAnimation(style?.blinkPeriod ?? 500, true)
            : constAnimation(true)
    )

    const composingText = rememberMutableState<string>("")
    const window = CurrentWindow()
    const leftKnobController = remember(() => new KnobController(KnobSide.Left))
    const rightKnobController = remember(() => new KnobController(KnobSide.Right))
    const menuController = remember(() => new MenuController())
    const selectionMode = rememberMutableState<boolean>(false)
    const doubleClickSelectedWord = rememberMutableState<boolean>(false)
    const controlPressed = rememberMutableState<boolean>(false)

    Row({}, () => {
        UseStyle(ThemeStyle("TextField"))
        UseStyle(style)
        UseStyle({
            focusable: true,
            hoverable: true,
            onClick: () => {
                if (style?.showScreenKeyboard ?? Platform.isMobile()) {
                    window.keyboard(!selectionMode.value)
                }
            },
            onFocus: (event: ComponentEvent) => {
                const focusGet = event.type === ComponentEventType.FocusGet
                focused.value = focusGet
                cursorAnimator.parameter = focusGet
                if (focusGet) {
                    controlPressed.value = false
                } else {
                    style?.onValueCommitted?.(state.text, TextCommitReason.OnFocusLost)
                    composingText.value = ""
                    selectionMode.value = menuController.visible = false
                    controlPressed.value = false
                    state.resetSelection()
                }
                if (style?.showScreenKeyboard ?? Platform.isMobile()) {
                    window.keyboard(focusGet && !selectionMode.value)
                }
                style?.onFocus?.(event)
            }
        })
        UseComponentInfo({ name: "TextField" })
        focusBy(state.focusable)

        const paragraph = rememberMutableState<Paragraph | undefined>(undefined)
        const geometry = remember(() => new GeometryController())
        const textBoxOrigin = rememberMutableState(Position.Zero)

        const dragStartPosition = rememberMutableState(Position.Zero)
        const dragCurrentPosition = rememberMutableState(Position.Zero)

        Component({
            focusable: false,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: style?.multiline === true ? SizePolicy.Stretched : SizePolicy.Wrapped,
            clippable: true
        }, () => {
            UseLayout(remember<Layout>(() => new TextBoxLayout(geometry)))

            ApplyCursor(geometry,
                state.cursorIndex, state.text, style?.pagination ?? false,
                ThemeStyle("TextField", "Cursor").width ?? 2)

            ApplyTextDrag(geometry, dragStartPosition.value, dragCurrentPosition.value)
            const diffStyle: TextFieldStyle = {
                color: ResolveForeground(state.text, focused.value, style),
                fontSize: ResolveFontSize(state.text, focused.value, style),
                fontStyle: ResolveFontStyle(state.text, focused.value, style),
                fontFamily: ResolveFontFamily(state.text, focused.value, style),
                // A field is one line unless its caller says otherwise, and a
                // one-line field scrolls sideways rather than wrapping. Saying
                // otherwise is what makes it wrap: the paragraph grows to as
                // many lines as the box needs, which is also what lets a cell
                // hold a paragraph rather than one long scrolling run.
                oneline: style?.oneline ?? true,
                focusable: false,
                // The padding belongs to the field, not to the text: the Row
                // above already lays the text area out inside it. Left to reach
                // the core text node (`undefined` here does not override the
                // field's own value in the merge), it applied a second time —
                // the node measured at (width - padding), painted its glyphs
                // translated by the padding inside a box that never included it,
                // and reported itself cropped, which is how an indent cut the
                // text it was meant to inset.
                padding: Indents.Zero,
                textOverflow: (style?.oneline ?? true) ? TextOverflow.Overflow : TextOverflow.WrappingOverflow,
                sizePolicy: SizePolicy.Stretched,
                layouter: TextLayouterType.LongestLine,
                onMove: (event: ComponentBoundsChangedEvent) => {
                    textBoxOrigin.value = new Position(event.globalX.toFloat(), event.globalY.toFloat())

                    if (menuController.visible) {
                        menuController.movePosition(
                            (event.globalX - event.prevGlobalX).toFloat(),
                            (event.globalY - event.prevGlobalY).toFloat()
                        )
                    }
                },
                onParagraphUpdated: (value: Paragraph) => { paragraph.value = value },
                onSelectionRectsChanged: value => {
                    if (value.length > 0) {
                        leftKnobController.checkAndSet(value[0].rect)
                        rightKnobController.checkAndSet(value[value.length - 1].rect)
                        menuController.position = textBoxOrigin.value.translate(value[0].rect.left, value[0].rect.top)
                        if (Platform.isMobile()) {
                            menuController.visible = selectionMode.value && (!leftKnobController.pressed && !rightKnobController.pressed)
                        }
                    } else {
                        if (Platform.isMobile()) {
                            menuController.visible = selectionMode.value = false
                        }
                    }
                }
            }
            // @SuppressWarnings("implicit-truthiness")
            const mergedStyle: TextFieldStyle = style ? MergeTextFieldStyles(style, diffStyle) : diffStyle
            TextFieldCore(ResolveText(state.text, focused.value, style),
                state.selection,
                SelectionStyle(focused.value).color ?? AmbientTheme().colors.foreground.select,
                SelectionStyle(focused.value).foreground ?? AmbientTheme().colors.foreground.button,
                mergedStyle
            )

            Component(ThemeStyle("TextField", "Cursor"), () => {
                UseStyle(style?.cursorStyle)
                UseStyle({
                    focusable: false,
                    hoverable: false,
                    visible: IsCursorVisible(focused.value, style?.cursorStyle?.alwaysShow ?? false, cursorAnimator.value),
                })
            })

            if (selectionMode.value) {
                Stripe(leftKnobController.selectionRect.value,
                    {
                        color: Color.Transparent,
                        width: StripeNode.WIDTH,
                        onBoundsChange: (event: ComponentBoundsChangedEvent) => {
                            leftKnobController.stripeBounds.value = Rect.create(
                                event.globalX.toFloat(),
                                event.globalY.toFloat(),
                                (event.globalX + event.width).toFloat(),
                                (event.globalY + event.height).toFloat(),
                            )

                            const curParagraph = paragraph.value
                            if (curParagraph !== undefined && (leftKnobController.pressed || rightKnobController.pressed)) {
                                // @SuppressWarnings("redundant-non-null-assertion")
                                let left: int = curParagraph!.getGlyphPositionAtCoordinate(
                                    event.globalX.toFloat() + event.width.toFloat() - textBoxOrigin.value.x,
                                    event.globalY.toFloat() + event.height.toFloat() / 2.0f - textBoxOrigin.value.y
                                )
                                left = left < 0 ? -left - 1 : left

                                const rightStripeBounds = rightKnobController.stripeBounds.value
                                // @SuppressWarnings("redundant-non-null-assertion")
                                let right: int = curParagraph!.getGlyphPositionAtCoordinate(
                                    rightStripeBounds.left - textBoxOrigin.value.x,
                                    rightStripeBounds.top + RectExt.height(rightStripeBounds) / 2.0f - textBoxOrigin.value.y
                                )
                                right = right < 0 ? -right : right

                                if (left < right) {
                                    state.selection = Span.createWithSpan(left, right)
                                }
                            }
                        }
                    })

                Stripe(rightKnobController.selectionRect.value,
                    {
                        color: Color.Transparent,
                        width: StripeNode.WIDTH,
                        onBoundsChange: (event: ComponentBoundsChangedEvent) => {
                            rightKnobController.stripeBounds.value = Rect.create(
                                event.globalX.toFloat(),
                                event.globalY.toFloat(),
                                (event.globalX + event.width).toFloat(),
                                (event.globalY + event.height).toFloat()
                            )

                            const curParagraph = paragraph.value
                            if (curParagraph !== undefined && (leftKnobController.pressed || rightKnobController.pressed)) {
                                const leftStripeBounds = leftKnobController.stripeBounds.value
                                // @SuppressWarnings("redundant-non-null-assertion")
                                let left: int = curParagraph!.getGlyphPositionAtCoordinate(
                                    leftStripeBounds.left + RectExt.width(leftStripeBounds) - textBoxOrigin.value.x,
                                    leftStripeBounds.top + RectExt.height(leftStripeBounds) / 2.0f - textBoxOrigin.value.y
                                )
                                left = left < 0 ? -left - 1 : left

                                // @SuppressWarnings("redundant-non-null-assertion")
                                let right: int = curParagraph!.getGlyphPositionAtCoordinate(
                                    (event.globalX.toFloat() - textBoxOrigin.value.x),
                                    (event.globalY.toFloat() + event.height.toFloat() / 2.0f - textBoxOrigin.value.y)
                                )
                                right = right < 0 ? -right : right

                                if (left < right) {
                                    state.selection = Span.createWithSpan(left, right)
                                }
                            }
                        }
                    })

                const wrapperNode = ComponentNode.byContext('TextField.Component')
                Layer({ modal: false }, () => {
                    const dragOffset: MutableState<DragDelta> = rememberMutableState<DragDelta>(DragDelta.Zero)
                    Knob(leftKnobController, state, menuController, {
                        color: AmbientTheme().colors.base.primary.desaturate(0.3),
                        focusable: false,
                        size: size(30),
                        visibilityMargins: indents(10, 15),
                        onDragScroll: (dx: float, dy: float) => {
                            dragOffset.value = new DragDelta(dx, dy)
                        }
                    }, textBoxOrigin.value)


                    Knob(rightKnobController, state, menuController, {
                        color: AmbientTheme().colors.base.primary.desaturate(0.3),
                        focusable: false,
                        size: size(30),
                        visibilityMargins: indents(10, 15),
                        onDragScroll: (dx: float, dy: float) => {
                            dragOffset.value = new DragDelta(dx, dy)
                        }
                    }, textBoxOrigin.value)

                    OnPointerLongPress((event: PointerEvent) => {
                        if (leftKnobController.pressed || rightKnobController.pressed) {
                            event.consume()
                        }
                    })

                    if (!dragOffset.value.equals(DragDelta.Zero)) {
                        sampledValue(100, (tick : Long) => {
                            geometry.dragDelta = dragOffset.value
                            wrapperNode.requestRedraw()
                            return tick
                        })
                    }
                })
            }
        })

        OnKeyDown((event: KeyboardEvent) => {
            const control = event.modifiers.has(KeyboardModifiers.Control)
            const shift = event.modifiers.has(KeyboardModifiers.Shift)
            const alt = event.modifiers.has(KeyboardModifiers.Alt)
            const selectMode = shift && (style?.copyable ?? true) && style?.password !== true

            controlPressed.value = control
            switch (event.key) {
                case Key.Escape:
                    menuController.visible = false
                    break

                case Key.Right: {
                    let lineStop = style?.multiline ?? false
                    if (control || alt) {
                        state.moveToNextWord(lineStop, selectMode)
                    } else {
                        state.moveToNextSymbol(lineStop, selectMode)
                    }
                }
                    break

                case Key.Left: {
                    const lineStop = style?.multiline ?? false
                    if (control || alt) {
                        state.moveToPreviousWord(lineStop, selectMode)
                    } else {
                        state.moveToPreviousSymbol(lineStop, selectMode)
                    }
                }
                    break

                case Key.Down:
                    if (style?.multiline === true) {
                        if (control) {
                            state.moveToLastLine(selectMode)
                        } else if (alt) {
                            state.moveToLineEnd(selectMode)
                        } else {
                            state.moveToNextLine(selectMode)
                        }
                    } else {
                        return
                    }
                    break

                case Key.Up:
                    if (style?.multiline === true) {
                        if (control) {
                            state.moveToBeginning(selectMode)
                        } else if (alt) {
                            state.moveToLineStart(selectMode)
                        } else {
                            state.moveToPreviousLine(selectMode)
                        }
                    } else {
                        return
                    }
                    break

                case Key.Home: {
                    if (style?.multiline === true && control) {
                        state.moveToBeginning(selectMode)
                    } else {
                        state.moveToLineStart(selectMode)
                    }
                }
                    break

                case Key.End:
                    if (style?.multiline === true && control) {
                        state.moveToLastLine(selectMode)
                    } else {
                        state.moveToLineEnd(selectMode)
                    }
                    break

                case Key.Backspace:
                    if (control || alt) {
                        state.removeWord(true, style?.onValueChanged)
                    } else {
                        state.remove(true, style?.onValueChanged)
                    }
                    break

                case Key.Delete:
                    if (selectMode) {
                        state.copySelected(style?.onCut)
                        state.removeSelected(style?.onValueChanged)
                    } else if (control || alt) {
                        state.removeWord(false, style?.onValueChanged)
                    } else {
                        state.remove(false, style?.onValueChanged)
                    }
                    break

                case Key.A:
                    if (!control) return
                    state.selectAll()
                    break

                case Key.C:
                    if (!control) return
                    state.copySelected(style?.onCopy)
                    break

                case Key.Insert:
                    if (control) {
                        state.copySelected(style?.onCopy)
                    } else if (shift && (style?.pasteable ?? true)) {
                        state.pasteAtCursor(style?.multiline ?? false, style?.onValueChanged, style?.onPaste)
                    }
                    break

                case Key.X:
                    if (!control) return
                    state.copySelected(style?.onCut)
                    state.removeSelected(style?.onValueChanged)
                    break

                case Key.V:
                    if (!control) return
                    state.pasteAtCursor(style?.multiline ?? false, style?.onValueChanged, style?.onPaste)
                    break

                case Key.Enter:
                case Key.NumpadEnter:
                    if (control || shift) return
                    if (style?.multiline === true) {
                        state.insert("\n", style?.onValueChanged)
                    } else {
                        style?.onValueCommitted?.(state.text, TextCommitReason.OnEnter)
                    }
                    break

                default:
                    return
            }

            cursorAnimator.parameter = false
            event.consume()
        })

        OnKeyUp((event: KeyboardEvent) => {
            if (event.key == Key.LeftControl || event.key == Key.RightControl) {
                controlPressed.value = false
            }
            cursorAnimator.parameter = focused.value
        })
        OnTextInput((event: TextInputEvent) => {
            cursorAnimator.parameter = false
            const textInput = event.characters.replaceAll('\n', '')
            if (event.cursorPosition == CursorPositionIgnoredFlag) {
                if (textInput.length > 0 && !controlPressed.value) {
                    state.insert(textInput, style?.onValueChanged)
                }
            } else {
                // @SuppressWarnings("non-exhaustive-switch")
                switch (event.type) {
                    case InputTextEventType.Compose:
                        if (composingText.value.length > 0) {
                            state.removeAtCursor(composingText.value, style?.onValueChanged)
                        }
                        composingText.value = textInput
                        state.insert(textInput, style?.onValueChanged)
                        break

                    case InputTextEventType.Commit:
                        if (composingText.value.length > 0) {
                            state.removeAtCursor(composingText.value, style?.onValueChanged)
                            composingText.value = ""
                        }
                        state.insert(textInput, style?.onValueChanged)
                        break
                }
            }
        })

        /************* Click/ Tap events ***************/
        OnDoubleClick((event: PointerEvent) => {
            if ((style?.copyable ?? true) && style?.password !== true) {
                if (doubleClickSelectedWord.value) {
                    state.selectAll()
                    doubleClickSelectedWord.value = false
                } else {
                    doubleClickSelectedWord.value = state.selectWordAtCursor()
                }
                if (Platform.isMobile()) {
                    selectionMode.value = doubleClickSelectedWord.value || !state.selection.isEmpty()
                    if (selectionMode.value) {
                        menuController.position = new Position(event.x.toFloat(), event.y.toFloat() - geometry.cursorHeight/2)
                        menuController.visible = true
                    }
                }
                event.consume()
            }
        })

        OnPointerDown((event: PointerEvent) => {
            dragStartPosition.value = dragCurrentPosition.value = new Position(event.x.toFloat(), event.y.toFloat())

            if (Platform.isDesktop() && event.button == MouseEventButton.ButtonRight) {
                if ((style?.copyable ?? true) && style?.password !== true) {
                    const curParagraph = paragraph.value
                    if (curParagraph) {
                        const start = geometry.wrapperBounds.left
                        const top = geometry.wrapperBounds.top
                        const dx = (event.x - event.componentGlobalX).toFloat() - start - geometry.textPosition.x
                        const dy = (event.y - event.componentGlobalY).toFloat() - top - geometry.textPosition.y
                        const position = curParagraph.getGlyphPositionAtCoordinate(dx, dy)
                        const glyphIndex = (position >= 0) ? position : -position - 1
                        state.resetSelection()
                        state.selectWordAtGlyph(glyphIndex)
                        if (controlPressed.value) {
                            selectionMode.value = true
                        }
                    }
                }
                menuController.position = new Position(event.x.toFloat(), event.y.toFloat() - geometry.cursorHeight/2)
                menuController.visible = true
                return
            }

            const curParagraph = paragraph.value
            if (curParagraph) {
                const start = geometry.wrapperBounds.left
                const top = geometry.wrapperBounds.top
                const dx = (event.x - event.componentGlobalX).toFloat() - start - geometry.textPosition.x
                const dy = (event.y - event.componentGlobalY).toFloat() - top - geometry.textPosition.y
                const position = curParagraph.getGlyphPositionAtCoordinate(dx, dy)
                const cursorPosition = new CursorIndex((position >= 0) ? position : -position - 1, position < 0)
                // On mobile: if tapping inside an existing selection, show context menu
                if (Platform.isMobile() && !state.selection.isEmpty() && (style?.copyable ?? true) && style?.password !== true) {
                    const glyphIndex = cursorPosition.glyphIndex
                    if (glyphIndex >= state.selection.from && glyphIndex <= state.selection.to) {
                        selectionMode.value = true
                        menuController.position = new Position(event.x.toFloat(), event.y.toFloat() - geometry.cursorHeight/2)
                        menuController.visible = true
                        return
                    }
                }
                state.handleClick(cursorPosition, false)
            }
            composingText.value = ""
            window.commitInput()

            if (Platform.isDesktop()) {
                menuController.visible = false
            }
        })

        OnPointerUp((event: PointerEvent) => {
            dragStartPosition.value = Position.Zero
            dragCurrentPosition.value = Position.Zero
        })

        if (Platform.isMobile()) {
            OnPointerDrag((event: PointerEvent) => {
                dragCurrentPosition.value = new Position(event.x.toFloat(), event.y.toFloat())
                event.consume()
            })

            OnPointerLongPress((event: PointerEvent) => {
                if (!event.consumed && (style?.copyable ?? true) && style?.password !== true) {
                    const selected = state.selectWordAtCursor()
                    selectionMode.value = selected
                    menuController.position = new Position(event.x.toFloat(), event.y.toFloat() - geometry.cursorHeight/2)
                    menuController.visible = true
                }
            })
        } else {
            OnPointerDrag((event: PointerEvent) => {
                if ((style?.copyable ?? true) && style?.password !== true) {
                    const start = geometry.wrapperBounds.left
                    const top = geometry.wrapperBounds.top
                    const curParagraph = paragraph.value
                    if (curParagraph) {
                        const dx = (event.x - event.componentGlobalX).toFloat() - start - geometry.textPosition.x
                        const dy = (event.y - event.componentGlobalY).toFloat() - top - geometry.textPosition.y
                        const position = curParagraph.getGlyphPositionAtCoordinate(dx, dy)
                        const cursorPosition = new CursorIndex((position >= 0) ? position : -position - 1, position < 0)
                        state.handleClick(cursorPosition, true)
                    }
                }
                event.consume()
            })
        }

        if (menuController.visible) {
            if (Platform.isDesktop()) {
                const hasSelection = !state.selection.isEmpty()

                const items: MenuItemDescriptor[] = []
                items.push({
                    text: "Paste",
                    onClick: () => {
                        state.pasteAtCursor(style?.multiline ?? false, style?.onValueChanged, style?.onPaste)
                        selectionMode.value = false
                        menuController.visible = false
                    }
                })
                if (hasSelection) {
                    items.push({
                        text: "Copy",
                        onClick: () => {
                            state.copySelected(style?.onCopy)
                            state.resetSelection()
                            selectionMode.value = false
                            menuController.visible = false
                        }
                    })
                    items.push({
                        text: "Cut",
                        onClick: () => {
                            state.copySelected(style?.onCut)
                            state.removeSelected(style?.onValueChanged)
                            selectionMode.value = false
                            menuController.visible = false
                        }
                    })
                }
                items.push({ separatorLine: true, text: "", onClick: () => {} })
                items.push({
                    text: "Select All",
                    onClick: () => {
                        state.selectAll()
                        menuController.visible = false
                    }
                })

                ContextMenuPopup(menuController.position, {
                    placement: Placement.BottomStart,
                }, items, () => {
                    menuController.visible = false
                })
            } else {
                const popupSize = rememberMutableState(Size.Zero)
                SelectionMenu({
                    position: ComputeMenuPosition(menuController.position, popupSize.value, CurrentWindowWidth()),
                    showPaste: true,
                    showCopy: !state.selection.isEmpty(),
                    showCut: !state.selection.isEmpty(),
                    showSelectAll: true,
                    hidden: popupSize.value.equals(Size.Zero),
                    onResize: (event: ComponentBoundsChangedEvent) => {
                        popupSize.value = size(event.width, event.height)
                        return
                    },
                    // No onClose, as in the reference: the dismiss Click is
                    // dispatched before PointerUp, so an onClose here would
                    // tear down selectionMode right after a quick tap on a
                    // selection knob (before its OnPointerUp runs). The menu
                    // closes through onSelectionRectsChanged([]) when the tap
                    // clears the selection; Escape is handled by OnKeyDown.
                    onPaste: () => {
                        state.pasteAtCursor(style?.multiline ?? false, style?.onValueChanged, style?.onPaste)
                        selectionMode.value = false
                        menuController.visible = false
                    },
                    onCopy: () => {
                        state.copySelected(style?.onCopy)
                        state.resetSelection()
                        selectionMode.value = false
                        menuController.visible = false
                    },
                    onCut: () => {
                        state.copySelected(style?.onCut)
                        state.removeSelected(style?.onValueChanged)
                        selectionMode.value = false
                        menuController.visible = false
                    },
                    onSelectAll: () => {
                        state.selectAll()
                        menuController.visible = false
                    }
                })
            }
        }

        content?.()
    })
}
