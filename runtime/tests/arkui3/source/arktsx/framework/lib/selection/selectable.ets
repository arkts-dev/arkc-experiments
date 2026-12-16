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
    contextLocal,
    contextLocalScope,
    remember,
    rememberMutableState,
    RunEffect,
} from 'arkui.incremental.runtime'
import { InternalNamedStates } from '../utils/names'
import {
    ComponentBoundsChangedEvent,
    ComponentNode,
    OnBoundsChange,
    OnDoubleClick,
    OnKeyDown,
    OnPointerDown,
    OnPointerDrag,
    OnPointerLongPress,
    OnPointerUp,
    UseStyle,
} from '../components'
import { TextCoreNode } from '../components/text'
import {
    Key,
    KeyboardEvent,
    KeyboardModifiers,
    Platform,
    PointerEvent,
} from 'arktsx.graphics'
import { ComponentType } from '../components/types'
import { position, Position, ScrollAdapter, size, Size } from '../layout'
import { CurrentWindowWidth, systemClipboard } from '../window/appWindow'
import {
    AmbientSelection,
    SelectionContext,
    SelectionOptions,
    SelectionPosition,
    SELECTION_DISABLED,
} from './selectionContext'
import { SelectionMenu, SCROLL_TAP_WIDTH } from './menu'
import { Color } from '../graphics/color'
import { Platform } from 'arktsx.graphics'

const SCROLL_VS_SELECT_THRESHOLD: float = Platform.isMobile() ? 24.0 : 15.0

class SelectionCandidate {
    node: TextCoreNode
    position: SelectionPosition

    constructor(node: TextCoreNode, position: SelectionPosition) {
        this.node = node
        this.position = position
    }
}

class SelectionContextImpl implements SelectionContext {
    public readonly style: SelectionOptions
    private selectionManager: SelectionManager
    private _scrollClaimed: boolean = false

    constructor(style: SelectionOptions,
                selectionManager: SelectionManager) {
        this.selectionManager = selectionManager
        this.style = style
    }

    get selectable(): boolean { return true }

    get scrollClaimed(): boolean { return this._scrollClaimed }

    claimScroll(): void { this._scrollClaimed = true }

    resetClaim(): void { this._scrollClaimed = false }

    dropSelectionCache(): void {
        this.selectionManager.dropCache()
    }

    copy(): void {
        this.selectionManager.copy()
    }

    resetSelection(): void {
        this.selectionManager.resetSelection()
    }
}

/**
 * Marks selectable area. Selection becomes available for components supporting it.
 */
@memo
export function Selectable(
    @memo
    content?: () => void
): void {
    SelectableWithStyle({}, content)
}

/**
 * Marks selectable area with style options. On mobile platforms shows menu when selection ends.
 */
@memo
export function SelectableWithStyle(
    style: SelectionOptions,
    @memo
    content?: () => void
): void {
    if (Platform.isMobile()) {
        const menuPosition = rememberMutableState<Position>(Position.Zero)
        const showMenu = rememberMutableState<boolean>(false)
        SelectableArea({
            selectionBackground: style.selectionBackground,
            scrollAreaSize: style.scrollAreaSize,
            onSelectionChanged: (value: string): void => {
                if (value.length == 0) {
                    showMenu.value = false
                }
                if (style.onSelectionChanged) style.onSelectionChanged!(value)
            },
            onSelectionFinished: (event: PointerEvent): void => {
                menuPosition.value = position(event.x.toFloat(), event.y.toFloat())
                showMenu.value = true
                if (style.onSelectionFinished) style.onSelectionFinished!(event)
            },
        }, () => {
            if (showMenu.value) {
                const popupSize = rememberMutableState<Size>(size(0))
                const context = AmbientSelection()
                SelectionMenu({
                    showPaste: false,
                    showCopy: true,
                    showCut: false,
                    showSelectAll: false,
                    position: ComputeMenuPosition(menuPosition.value, popupSize.value, CurrentWindowWidth()),
                    onResize: (event: ComponentBoundsChangedEvent): void => {
                        popupSize.value = size(event.width, event.height)
                    },
                    onPaste: (): void => {},
                    onCopy: (): void => {
                        context.copy()
                        context.resetSelection()
                        showMenu.value = false
                    },
                    onCut: (): void => {},
                    onSelectAll: (): void => {},
                })
            }

            if (content) content()
        })

    } else {
        SelectableArea(style, content)
    }
}

/**
 * Disable selection within Selection area.
 */
@memo
export function DisableSelection(
    @memo
    content?: () => void
): void {
    if (content) contextLocalScope(InternalNamedStates.SELECTION_CONTEXT, SELECTION_DISABLED, content)
}

/**
 * General purpose SelectableArea.
 */
@memo
export function SelectableArea(
    style: SelectionOptions,
    @memo
    content?: () => void
): void {
    const container = ComponentNode.byContext('SelectableArea')
    const selectionManager = remember(() => new SelectionManager(container, style.onSelectionChanged))
    RunEffect(style.onSelectionChanged, (value: ((value: string) => void) | undefined): void => {
        selectionManager.onSelectionChanged = value
    })

    const scrollContext = contextLocal<ScrollAdapter>(InternalNamedStates.SCROLL_CONTEXT)?.value
    const state = remember(() => new SelectionContextImpl(style, selectionManager))
    RunEffect(style.selectionBackground, (value: Color | undefined): void => {
        if (value) state.style.selectionBackground = value
    })

    const start = rememberMutableState<Position>(Position.Zero)
    const startOffset = rememberMutableState<float>(0)
    const end = rememberMutableState<Position>(Position.Zero)
    // Track container bounds as separate values
    const boundsTop = rememberMutableState<float>(0)
    const boundsBottom = rememberMutableState<float>(0)
    const scrollDelta = rememberMutableState<float>(0)
    const selectionStarted = rememberMutableState<boolean>(false)

    OnBoundsChange((event: ComponentBoundsChangedEvent): void => {
        boundsTop.value = event.globalY.toFloat()
        boundsBottom.value = (event.globalY + event.height).toFloat()
    })

    if (Platform.isMobile()) {
        OnPointerLongPress((event: PointerEvent): void => {
            start.value = position(event.x.toFloat(), event.y.toFloat())
            startOffset.value = scrollContext?.contentOffset ?? 0
            selectionStarted.value = true

            state.resetClaim()
            selectionManager.dropCache()
            const pos = start.value.translate(0, startOffset.value)
            selectionManager.select(pos, pos, startOffset.value)
        })

        OnPointerDown((_event: PointerEvent): void => {
            selectionStarted.value = false
            selectionManager.resetSelection()
        })

        OnPointerUp((_event: PointerEvent): void => {
            if (state.scrollClaimed) {
                selectionManager.resetSelection()
            }
            state.resetClaim()
            selectionStarted.value = false
            scrollDelta.value = 0
            // @SuppressWarnings("implicit-truthiness")
            if (selectionManager.notEmpty && style.onSelectionFinished) {
                style.onSelectionFinished!(_event)
            }
        })
    } else {
        UseStyle({ focusable: true })
        OnPointerDown((event: PointerEvent): void => {
            start.value = position(event.x.toFloat(), event.y.toFloat())
            startOffset.value = scrollContext?.contentOffset ?? 0
            selectionStarted.value = true

            state.resetClaim()
            selectionManager.dropCache()
            // @SuppressWarnings("implicit-truthiness")
            if (!scrollContext) {
                const pos = start.value.translate(0, startOffset.value)
                selectionManager.select(pos, pos, startOffset.value)
            }
        })

        OnKeyDown((event: KeyboardEvent): void => {
            selectionManager.handleKeyboardEvent(event)
        })

        OnPointerUp((_event: PointerEvent): void => {
            if (state.scrollClaimed) {
                selectionManager.resetSelection()
            }
            state.resetClaim()
            selectionStarted.value = false
            scrollDelta.value = 0
            // @SuppressWarnings("implicit-truthiness")
            if (selectionManager.notEmpty && style.onSelectionFinished) {
                style.onSelectionFinished!(_event)
            }
        })

        OnDoubleClick((_event: PointerEvent): void => {
            selectionManager.resetSelection()
        })
    }

    OnPointerDrag((event: PointerEvent): void => {
        if (selectionStarted.value && !state.scrollClaimed) {
            const dx = Math.abs(event.x.toFloat() - start.value.x)
            const dy = Math.abs(event.y.toFloat() - start.value.y)

            // When inside a scroll context, a primarily vertical drag past
            // the threshold is a scroll gesture — claim it and skip selection.
            // @SuppressWarnings("implicit-truthiness")
            if (scrollContext && dy > dx && dy > SCROLL_VS_SELECT_THRESHOLD) {
                state.claimScroll()
                return
            }

            // When inside a scroll context, wait for the scroll-vs-select
            // threshold before starting text selection, so that scroll gestures
            // are not misinterpreted as selection.
            // @SuppressWarnings("implicit-truthiness")
            if (scrollContext && Math.max(dx, dy) < SCROLL_VS_SELECT_THRESHOLD) {
                return
            }

            // Claim scroll when dragging near screen boundaries
            // where auto-scroll is needed.
            if (dy > dx && dy > SCROLL_VS_SELECT_THRESHOLD) {
                const scrollAreaSize: float = (style.scrollAreaSize ?? SCROLL_TAP_WIDTH).toFloat()
                // @SuppressWarnings("mixed-numeric-comparison")
                const nearBottom = event.y > boundsBottom.value - scrollAreaSize
                // @SuppressWarnings("mixed-numeric-comparison")
                const nearTop = event.y < boundsTop.value + scrollAreaSize
                if (nearTop || nearBottom) {
                    state.claimScroll()
                    selectionManager.resetSelection()
                    return
                }
            }

            end.value = position(event.x.toFloat(), event.y.toFloat())

            const endOffset: float = scrollContext?.contentOffset ?? 0
            selectionManager.select(
                start.value.translate(0, startOffset.value),
                end.value.translate(0, endOffset),
                endOffset
            )

            // @SuppressWarnings("implicit-truthiness")
            if (scrollContext) {
                const scrollAreaSize: float = (style.scrollAreaSize ?? SCROLL_TAP_WIDTH).toFloat()
                if (start.value.y < end.value.y &&
                    start.value.y < boundsBottom.value - scrollAreaSize &&
                    end.value.y > boundsBottom.value - scrollAreaSize) {
                    const delta: float = Math.min(scrollAreaSize, end.value.y - (boundsBottom.value - scrollAreaSize)).toFloat()
                    scrollDelta.value = delta
                } else if (start.value.y > end.value.y &&
                            start.value.y > boundsTop.value + scrollAreaSize &&
                            end.value.y < boundsTop.value + scrollAreaSize) {
                    const delta: float = Math.min(
                        Math.max(0, boundsTop.value + scrollAreaSize - end.value.y),
                        scrollContext.contentOffset
                    ).toFloat()
                    scrollDelta.value = -delta
                } else {
                    scrollDelta.value = 0
                }
            }
        }
    })

    if (content) contextLocalScope(InternalNamedStates.SELECTION_CONTEXT, state, content)
}

@memo
function ComputeMenuPosition(menuPosition: Position,
                             popupSize: Size,
                             windowWidth: number): Position {
    if (popupSize.equals(size(0))) {
        return menuPosition
    }
    const x: float = Math.max(1, menuPosition.x - popupSize.width / 2).toFloat()
    const y: float = Math.max(1, menuPosition.y - popupSize.height * 1.5).toFloat()
    const rightBound = x + popupSize.width + 1
    if (rightBound > windowWidth) {
        return position((x - (rightBound - windowWidth)).toFloat(), y)
    }
    return position(x, y)
}

class SelectionManager {
    private selectableNodes: TextCoreNode[] | undefined = undefined
    private selectedNodes: TextCoreNode[] = []
    private selectionText = ""
    private readonly container: ComponentNode
    public onSelectionChanged: ((value: string) => void) | undefined

    constructor(container: ComponentNode,
                onSelectionChanged?: (value: string) => void) {
        this.onSelectionChanged = onSelectionChanged
        this.container = container
    }

    select(start: Position, end: Position, scrollOffset: float): void {
        if (!this.updateSelectableNodes()) return

        const emptySelection = start.x == end.x && start.y == end.y
        const candidates: SelectionCandidate[] = []

        if (!emptySelection) {
            // Normalize: ensure start is above-or-equal end in Y, left-or-equal in X
            if (start.y > end.y || (start.y == end.y && start.x > end.x)) {
                const tmp = start
                start = end
                end = tmp
            }

            const nodes = this.selectableNodes!
            for (let ni = 0; ni < nodes.length; ni++) {
                const node = nodes[ni]
                const top = node.globalY + scrollOffset
                const bottom = top + node.boxHeight

                const selectedByY = !(bottom < start.y || end.y < top)
                if (selectedByY) {
                    candidates.push(new SelectionCandidate(node, SelectionPosition.Inner))
                }
            }
        }

        if (candidates.length == 1) {
            candidates[0].position = SelectionPosition.SingleItem
        } else if (candidates.length > 1) {
            candidates[0].position = SelectionPosition.First
            candidates[candidates.length - 1].position = SelectionPosition.Last
        }

        for (let i = 0; i < candidates.length; i++) {
            candidates[i].node.updateSelection(start, end, scrollOffset, candidates[i].position)
        }

        const newSelectedSet = new Set<TextCoreNode>()
        for (let i = 0; i < candidates.length; i++) {
            newSelectedSet.add(candidates[i].node)
        }
        for (let i = 0; i < this.selectedNodes.length; i++) {
            if (!newSelectedSet.has(this.selectedNodes[i])) {
                this.selectedNodes[i].updateSelection()
            }
        }

        this.selectedNodes = []
        for (let i = 0; i < candidates.length; i++) {
            this.selectedNodes.push(candidates[i].node)
        }

        let result = ""
        for (let i = 0; i < this.selectedNodes.length; i++) {
            if (i > 0) result += "\n"
            result += this.selectedNodes[i].selectedText
        }
        if (result != this.selectionText) {
            this.selectionText = result
            if (this.onSelectionChanged) this.onSelectionChanged!(result)
        }
    }

    get notEmpty(): boolean {
        return this.selectionText.length > 0
    }

    public resetSelection(): void {
        for (let i = 0; i < this.selectedNodes.length; i++) {
            this.selectedNodes[i].updateSelection()
        }
        this.selectedNodes = []
        if (this.selectionText != "") {
            this.selectionText = ""
            if (this.onSelectionChanged) this.onSelectionChanged!("")
        }
    }

    private updateSelectableNodes(): boolean {
        if (this.selectableNodes === undefined) {
            const nodes: TextCoreNode[] = []
            const bfsQueue: ComponentNode[] = [this.container]
            while (bfsQueue.length > 0) {
                const topNode = bfsQueue.shift()!
                const childComponents: ReadonlyArray<ComponentNode> = topNode.components
                for (let i = 0; i < childComponents.length; i++) {
                    bfsQueue.push(childComponents[i])
                }
                for (let i = 0; i < childComponents.length; i++) {
                    const component = childComponents[i]
                    if (component.isKind(ComponentType.TextCoreNode) && (component as TextCoreNode).textOptions.selectable === true) {
                        nodes.push(component)
                    }
                }
            }

            nodes.sort((a: TextCoreNode, b: TextCoreNode): int => {
                const dY = (a.globalY - b.globalY).toInt()
                return dY != 0 ? dY : (a.globalX - b.globalX).toInt()
            })
            this.selectableNodes = nodes
        }

        return this.selectableNodes!.length > 0
    }

    public dropCache(): void {
        this.selectableNodes = undefined
    }

    public handleKeyboardEvent(event: KeyboardEvent): void {
        if ((event.key == Key.Insert || event.key == Key.C) && event.modifiers.has(KeyboardModifiers.Control)) {
            this.copy()
        }
    }

    public copy(): void {
        const result = this.selectionText
        if (result.length > 0) {
            systemClipboard().setText(result)
        }
    }
}
