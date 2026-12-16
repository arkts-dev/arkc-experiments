/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
    Component,
    ComponentNode,
    OnPointerDown,
    OnPointerDrag,
    OnResize,
    UseComponentInfo,
    UseLayout,
    UseStyle,
    rememberHoveredState,
} from "./component"
import { ScrollAdapter } from "../layout/scrollAdapter"
import { Orientation, SizePolicy } from "../layout/policy"
import { Alignment } from "../layout/alignment"
import { BoxLayout } from "../layout/layout"
import { UseWheelSupport } from "../layout/dragHelper"
import { LazyScrollAdapter } from "../layout/LazyScrollAdapter"
import { Style } from "./style"
import { ThemeStyle } from "../theme/theme"
import { AnimatedVisibility, AnimatedStyle } from "./animated/visibility"
import { Color } from "../graphics/color"
import {
    MutableState,
    rememberControlledScope,
    rememberMutableState,
} from "arkui.incremental.runtime"
import { PointerEvent } from "arktsx.graphics"
import { ComponentBoundsChangedEvent } from "./style"

/**
 * ScrollBar display parameter
 */
export enum ScrollBarDisplayMode {
    /** Not displayed */
    Off,
    /** Displayed when the screen is touched and hidden after 2s */
    Auto,
    /** Always displayed */
    On
}

/**
 * Class of ScrollBar options.
 */
export class ScrollBarOptions {
    /** Orientation for scrollBar */
    orientation: Orientation = Orientation.Vertical
    /** ScrollBar display parameter */
    displayMode: ScrollBarDisplayMode = ScrollBarDisplayMode.Auto
    /** Style for default scrollBar thumb */
    thumbStyle: Style = {} as Style
    /** Pointer interact only with thumb or both with scrollBar and thumb */
    onlyThumbInteraction: boolean = false

    static fromStyle(style: ScrollBarStyle): ScrollBarOptions {
        const options = new ScrollBarOptions()
        if (style.orientation != undefined) options.orientation = style.orientation!
        if (style.displayMode != undefined) options.displayMode = style.displayMode!
        if (style.thumbStyle != undefined) options.thumbStyle = style.thumbStyle!
        if (style.onlyThumbInteraction != undefined) options.onlyThumbInteraction = style.onlyThumbInteraction!
        return options
    }
}

/**
 * Style for ScrollBar component.
 */
export interface ScrollBarStyle extends Style {
    /** Orientation for scrollBar */
    // @SuppressWarnings("optional-interface-property")
    orientation?: Orientation
    /** ScrollBar display parameter */
    // @SuppressWarnings("optional-interface-property")
    displayMode?: ScrollBarDisplayMode
    /** Style for default scrollBar thumb */
    // @SuppressWarnings("optional-interface-property")
    thumbStyle?: Style
    /** Pointer interact only with thumb or both with scrollBar and thumb */
    // @SuppressWarnings("optional-interface-property")
    onlyThumbInteraction?: boolean
}

function isLazyAdapter(adapter: ScrollAdapter): LazyScrollAdapter | undefined {
    return adapter instanceof LazyScrollAdapter ? adapter : undefined
}

function calculateThumbLengthSpec(
    adapter: ScrollAdapter,
    scrollBarLength: MutableState<float>,
): string {
    const minThickness: float = 30f

    let relLength: float
    const lazy = isLazyAdapter(adapter)
    if (lazy)
        relLength = lazy.entireContentSize > 0f ? lazy.viewSize / lazy.entireContentSize : 0f
    else
        relLength = adapter.contentSize > 0f ? adapter.viewSize / adapter.contentSize : 0f

    if (relLength >= 1f) return "0%"

    if (scrollBarLength.value > 0f && scrollBarLength.value * relLength < minThickness) {
        relLength = Math.min(1f, minThickness / scrollBarLength.value).toFloat()
    }

    return `${relLength * 100}%`
}

function hasHeightProperties(style1?: Style, style2?: Style, style3?: Style, style4?: Style): boolean {
    if (style1 !== undefined) {
        if (style1.height !== undefined || style1.heightPolicy !== undefined || style1.heightSpec !== undefined || style1.size !== undefined || style1.sizePolicy !== undefined) return true
    }
    if (style2 !== undefined) {
        if (style2.height !== undefined || style2.heightPolicy !== undefined || style2.heightSpec !== undefined || style2.size !== undefined || style2.sizePolicy !== undefined) return true
    }
    if (style3 !== undefined) {
        if (style3.height !== undefined || style3.heightPolicy !== undefined || style3.heightSpec !== undefined || style3.size !== undefined || style3.sizePolicy !== undefined) return true
    }
    if (style4 !== undefined) {
        if (style4.height !== undefined || style4.heightPolicy !== undefined || style4.heightSpec !== undefined || style4.size !== undefined || style4.sizePolicy !== undefined) return true
    }
    return false
}

function hasWidthProperties(style1?: Style, style2?: Style, style3?: Style, style4?: Style): boolean {
    if (style1 !== undefined) {
        if (style1.width !== undefined || style1.widthPolicy !== undefined || style1.widthSpec !== undefined || style1.size !== undefined || style1.sizePolicy !== undefined) return true
    }
    if (style2 !== undefined) {
        if (style2.width !== undefined || style2.widthPolicy !== undefined || style2.widthSpec !== undefined || style2.size !== undefined || style2.sizePolicy !== undefined) return true
    }
    if (style3 !== undefined) {
        if (style3.width !== undefined || style3.widthPolicy !== undefined || style3.widthSpec !== undefined || style3.size !== undefined || style3.sizePolicy !== undefined) return true
    }
    if (style4 !== undefined) {
        if (style4.width !== undefined || style4.widthPolicy !== undefined || style4.widthSpec !== undefined || style4.size !== undefined || style4.sizePolicy !== undefined) return true
    }
    return false
}

/**
 * ScrollBar component bound to a scrollable content.
 *
 * @param adapter - ScrollAdapter is bound to scrollable content
 * @param contentOrientation - scroll orientation of the content
 * @param style - styling for Scrollbar component
 * @param thumbContent - memo component for Scrollbar thumb visualization
 */
@memo
export function ScrollBar(
    adapter: ScrollAdapter,
    contentOrientation: Orientation,
    style?: ScrollBarStyle,
    @memo
    thumbContent?: () => void
): void {
    adapter.contentOffset
    adapter.offsetAnimated
    // @SuppressWarnings("redundant-non-null-assertion")
    const isScrollBarVertical = (style !== undefined && style!.orientation !== undefined
        // @SuppressWarnings("redundant-non-null-assertion")
        ? style!.orientation! : contentOrientation) == Orientation.Vertical
    // @SuppressWarnings("redundant-non-null-assertion")
    const displayOff = style !== undefined && style!.displayMode == ScrollBarDisplayMode.Off

    if (displayOff) return

    const themeScrollBar = ThemeStyle("ScrollBar")
    // @SuppressWarnings("redundant-non-null-assertion")
    const alignment = style !== undefined && style!.alignment !== undefined
        // @SuppressWarnings("redundant-non-null-assertion")
        ? style!.alignment!
        : themeScrollBar.alignment

    ScrollBarImpl(adapter, isScrollBarVertical, style, thumbContent, alignment)
}

@memo
function ScrollBarImpl(
    adapter: ScrollAdapter,
    isScrollBarVertical: boolean,
    style: ScrollBarStyle | undefined,
    @memo
    thumbContent: (() => void) | undefined,
    alignment: Alignment | undefined,
): void {
    const lazy = isLazyAdapter(adapter)
    if (lazy !== undefined) {
        if (lazy.isFreeSizedLazyContent) {
            return
        }
    }

    // @SuppressWarnings("redundant-non-null-assertion")
    const useAutoMode = style !== undefined && style!.displayMode == ScrollBarDisplayMode.Auto
    // @SuppressWarnings("redundant-non-null-assertion")
    const thumbStyle = style !== undefined ? style!.thumbStyle : undefined
    // @SuppressWarnings("redundant-non-null-assertion")
    const onlyThumbInteraction = style !== undefined && style!.onlyThumbInteraction !== undefined
        // @SuppressWarnings("redundant-non-null-assertion")
        ? style!.onlyThumbInteraction! : false

    if (useAutoMode) {
        const avStyle: AnimatedStyle = {
            alignment: alignment,
            fadeTo: 0,
            animateWidth: isScrollBarVertical,
            animateHeight: !isScrollBarVertical,
            visibleOnAppear: true,
            onShow: { duration: 0 },
            onHide: { duration: 300, delay: 2000 },
        }
        AnimatedVisibility(isScrollBarVisible(adapter), avStyle) {
            ScrollBarContent(adapter, isScrollBarVertical, style, thumbStyle, onlyThumbInteraction, thumbContent, lazy)
        }
    } else {
        ScrollBarContent(adapter, isScrollBarVertical, style, thumbStyle, onlyThumbInteraction, thumbContent, lazy)
    }
}

@memo
function ScrollBarContent(
    adapter: ScrollAdapter,
    isScrollBarVertical: boolean,
    style: ScrollBarStyle | undefined,
    thumbStyle: Style | undefined,
    onlyThumbInteraction: boolean,
    @memo
    thumbContent: (() => void) | undefined,
    lazy: LazyScrollAdapter | undefined,
): void {
    Component({}) {
        UseScrollBarLayout(adapter, isScrollBarVertical)
        UseComponentInfo({ name: "ScrollBar" })
        const scrollBarTheme = ThemeStyle("ScrollBar")
        const scrollBarThemeOrientated = ThemeStyle("ScrollBar", isScrollBarVertical ? "Vertical" : "Horizontal")

        UseStyle(scrollBarTheme)
        UseStyle(scrollBarThemeOrientated)
        // Explicit style over the theme: a caller-supplied width/height (or any
        // other style property) wins over the themed defaults, matching how the
        // thumb applies thumbStyle after its own theme below.
        if (style !== undefined) UseStyle(style)

        let initialScrollBarLength: float = 0f
        if (isScrollBarVertical && !hasHeightProperties(style, thumbStyle, scrollBarTheme, scrollBarThemeOrientated)) {
            if (adapter.viewSize > 0f) {
                initialScrollBarLength = adapter.viewSize
                UseStyle({
                    height: adapter.viewSize,
                    heightPolicy: SizePolicy.Fixed,
                })
            } else {
                UseStyle({
                    heightPolicy: SizePolicy.Stretched,
                })
            }
        }
        if (!isScrollBarVertical && !hasWidthProperties(style, thumbStyle, scrollBarTheme, scrollBarThemeOrientated)) {
            if (adapter.viewSize > 0f) {
                initialScrollBarLength = adapter.viewSize
                UseStyle({
                    width: adapter.viewSize,
                    widthPolicy: SizePolicy.Fixed,
                })
            } else {
                UseStyle({
                    widthPolicy: SizePolicy.Stretched,
                })
            }
        }

        const scrollBarLength = rememberMutableState(initialScrollBarLength)
        OnResize((e: ComponentBoundsChangedEvent) => {
            scrollBarLength.value = isScrollBarVertical ? e.height.toFloat() : e.width.toFloat()
        })

        const thumbLength = rememberMutableState(0f)

        let scrollAmountLazyContent: float = 0f
        if (!onlyThumbInteraction) {
            UseWheelSupport(adapter, isScrollBarVertical ? Orientation.Vertical : Orientation.Horizontal)
            if (lazy !== undefined) {
                // @SuppressWarnings("redundant-non-null-assertion", "implicit-truthiness")
                scrollAmountLazyContent = lazy!.entireContentSize
                    // @SuppressWarnings("redundant-non-null-assertion")
                    ? lazy!.entireContentSize - lazy!.viewSize
                    : adapter.scrollAmount
                // @SuppressWarnings("redundant-non-null-assertion")
                OnLazyBarPointerInteract(lazy!, isScrollBarVertical, thumbLength, scrollBarLength, scrollAmountLazyContent)
            } else {
                OnBarPointerInteract(adapter, isScrollBarVertical, thumbLength, scrollBarLength)
            }
        }

        ScrollBarThumb(adapter, isScrollBarVertical, thumbContent, thumbStyle, thumbLength, scrollBarLength, lazy)
    }
}

@memo
function ThumbStyle(
    adapter: ScrollAdapter,
    isScrollBarVertical: boolean,
    thumbStyle: Style | undefined,
    thumbTheme: Style,
    scrollBarLength: MutableState<float>,
): Style {
    const hovered = rememberHoveredState()
    const style: Style = {
        backgroundColor: hovered.value ? Color.gray(0).withAlpha(160) : Color.gray(0).withAlpha(80),
    }
    if (isScrollBarVertical && !hasHeightProperties(thumbStyle, thumbTheme)) {
        style.heightSpec = calculateThumbLengthSpec(adapter, scrollBarLength)
    } else if (!isScrollBarVertical && !hasWidthProperties(thumbStyle, thumbTheme)) {
        style.widthSpec = calculateThumbLengthSpec(adapter, scrollBarLength)
    }
    return style
}

@memo
function ScrollBarThumb(
    adapter: ScrollAdapter,
    isScrollBarVertical: boolean,
    @memo
    thumbContent: (() => void) | undefined,
    thumbStyle: Style | undefined,
    thumbLength: MutableState<float>,
    scrollBarLength: MutableState<float>,
    lazy: LazyScrollAdapter | undefined,
): void {
    if (thumbContent !== undefined) {
        Component({ sizePolicy: SizePolicy.Wrapped }) {
            // @SuppressWarnings("redundant-non-null-assertion")
            thumbContent!()
        }
    } else {
        const crossAxisPolicy: Style = isScrollBarVertical
            ? { widthPolicy: SizePolicy.Stretched } as Style
            : { heightPolicy: SizePolicy.Stretched } as Style
        Component(crossAxisPolicy) {
            const thumbTheme = ThemeStyle("ScrollBar", "Thumb")
            UseStyle(thumbTheme)
            if (thumbStyle !== undefined)
                // @SuppressWarnings("redundant-non-null-assertion")
                UseStyle(thumbStyle!)

            UseStyle(ThumbStyle(adapter, isScrollBarVertical, thumbStyle, thumbTheme, scrollBarLength))

            OnResize((e: ComponentBoundsChangedEvent) => {
                thumbLength.value = isScrollBarVertical ? e.height.toFloat() : e.width.toFloat()
            })

            if (lazy === undefined) {
                OnThumbPointerInteract(adapter, isScrollBarVertical, thumbLength, scrollBarLength)
            }
        }
    }
}

@memo
function UseScrollBarLayout(adapter: ScrollAdapter, isScrollBarVertical: boolean) {
    const layout = new ScrollBarLayout(adapter, isScrollBarVertical)
    UseLayout(layout)
    const node = ComponentNode.byContext('UseScrollBarLayout')
    const geometryScope = rememberControlledScope(() => {
        node.markScrollDirty()
    })
    geometryScope.enter()
    adapter.contentOffset
    adapter.offsetAnimated
    geometryScope.leave()
}

class ScrollBarLayout extends BoxLayout {
    readonly adapter: ScrollAdapter
    readonly isScrollBarVertical: boolean
    constructor(adapter: ScrollAdapter, isScrollBarVertical: boolean) {
        super()
        this.adapter = adapter
        this.isScrollBarVertical = isScrollBarVertical
    }

    protected override layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number): void {
        let scrollOffset: number = this.adapter.state
        for (const child of children) {
            const availableScrollX = width - child.boxWidth
            const availableScrollY = height - child.boxHeight
            const newY = y + (this.isScrollBarVertical ? (scrollOffset * availableScrollY).toFloat() : 0f)
            child.layout.layout(
                child,
                x + (this.isScrollBarVertical ? 0f : (scrollOffset * availableScrollX).toFloat()),
                newY,
            )
        }
    }
}

@memo
export function isScrollBarVisible(adapter: ScrollAdapter): boolean {
    return adapter.scrollAmount > 0
}

@memo
function OnBarPointerInteract(
    adapter: ScrollAdapter,
    isVertical: boolean,
    thumbLength: MutableState<float>,
    scrollBarLength: MutableState<float>,
): void {
    OnPointerDown((e: PointerEvent) => {
        e.consume()

        const scrollAmountThumb = scrollBarLength.value - thumbLength.value
        if (scrollAmountThumb > 0f) {
            const position = isVertical
                ? (e.y - e.componentGlobalY).toFloat() - thumbLength.value / 2f
                : (e.x - e.componentGlobalX).toFloat() - thumbLength.value / 2f
            const contentOffset = Math.max(0, Math.min(adapter.scrollAmount, position * adapter.scrollAmount / scrollAmountThumb)).toFloat()
            adapter.forceOffset(contentOffset)
        }
    })

    OnPointerDrag((e: PointerEvent) => {
        e.consume()

        const scrollAmountThumb = scrollBarLength.value - thumbLength.value
        if (scrollAmountThumb > 0f) {
            const position = isVertical
                ? (e.y - e.componentGlobalY).toFloat() - thumbLength.value / 2f
                : (e.x - e.componentGlobalX).toFloat() - thumbLength.value / 2f
            const contentOffset = Math.max(0, Math.min(adapter.scrollAmount, position * adapter.scrollAmount / scrollAmountThumb)).toFloat()
            adapter.forceOffset(contentOffset)
        }
    })
}

@memo
function OnThumbPointerInteract(
    adapter: ScrollAdapter,
    isVertical: boolean,
    thumbLength: MutableState<float>,
    scrollBarLength: MutableState<float>,
): void {
    const initialDragPosition = rememberMutableState(0f)
    const initialDragOffset = rememberMutableState(0f)
    OnPointerDown((e: PointerEvent) => {
        e.consume()

        initialDragPosition.value = isVertical ? e.y.toFloat() : e.x.toFloat()
        initialDragOffset.value = adapter.contentOffset
        if (adapter.isAnimationRunning) {
            adapter.stopScrolling()
        }
    })

    OnPointerDrag((e: PointerEvent) => {
        e.consume()
        const scrollAmountThumb = scrollBarLength.value - thumbLength.value
        if (scrollAmountThumb > 0f) {
            const position: float = isVertical ? e.y.toFloat() : e.x.toFloat()
            const deltaOffset = (position - initialDragPosition.value) * adapter.scrollAmount / scrollAmountThumb
            const newOffset = Math.max(0, Math.min(adapter.scrollAmount, initialDragOffset.value + deltaOffset)).toFloat()
            adapter.forceOffset(newOffset, undefined, false)
        }
    })
}

@memo
function OnLazyBarPointerInteract(
    adapter: LazyScrollAdapter,
    isVertical: boolean,
    thumbLength: MutableState<float>,
    scrollBarLength: MutableState<float>,
    scrollAmountLazyContent: float
): void {
    const initialDragPosition = rememberMutableState(0f)

    OnPointerDown((e: PointerEvent) => {
        e.consume()
        adapter.stopScrolling()

        const scrollAmountThumb = scrollBarLength.value - thumbLength.value
        if (scrollAmountThumb > 0f) {
            const position = isVertical
                ? (e.y - e.componentGlobalY).toFloat() - thumbLength.value / 2f
                : (e.x - e.componentGlobalX).toFloat() - thumbLength.value / 2f
            initialDragPosition.value = isVertical
                ? e.y.toFloat() : e.x.toFloat()
            const offsetToScroll = (position / scrollAmountThumb) * scrollAmountLazyContent
            adapter.navigateOffset(offsetToScroll.toFloat())
        }
    })

    OnPointerDrag((e: PointerEvent) => {
        e.consume()
        const position: float = isVertical ? e.y.toFloat() : e.x.toFloat()
        const deltaPosition = position - initialDragPosition.value
        const scrollAmountThumb = scrollBarLength.value - thumbLength.value
        if (deltaPosition != 0f && scrollAmountThumb > 0f) {
            const localPosition = isVertical
                ? (e.y - e.componentGlobalY).toFloat() - thumbLength.value / 2f
                : (e.x - e.componentGlobalX).toFloat() - thumbLength.value / 2f
            const offsetToScroll = (localPosition / scrollAmountThumb) * scrollAmountLazyContent
            adapter.navigateOffset(offsetToScroll.toFloat())
        }
    })
}
