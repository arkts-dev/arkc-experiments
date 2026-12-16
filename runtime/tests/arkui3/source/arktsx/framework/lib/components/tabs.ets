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

import { Runtime } from "arkruntime";

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    RepeatByArray,
    contextLocalScope,
    contextLocalValue,
    remember,
    rememberMutableState,
    scheduleCallback,
} from 'arkui.incremental.runtime'
import { FontStyle, PointerEvent } from 'arktsx.graphics'
import { Color, roundedCorners } from '../graphics'
import { clamp } from '../utils'
import {
    Alignment,
    Container,
    Flow,
    Orientation,
    OrientedFlowStyle,
    Scrollable,
    ScrollableFlowStyle,
    ScrollAdapter,
    SizePolicy,
    indents,
    rememberScrollAdapter,
    withOrientation,
} from '../layout'
import { AmbientTheme } from '../theme'
import { Button, ButtonCornersType, ButtonShapeType, ButtonViewType } from './button'
import { UseStyle } from './component'
import { SvgIcons } from './icons'
import { IconByPathSVG } from './image'
import { Swipe, SwipeController, SwipeOptions } from './swipe'
import { Text } from './text'

/**
 * Interface describing an individual tab,
 * essentially a pair of memo functions for header and content.
 * The header is always visible, while the content changes depending on the tab selection.
 */
export interface TabDescriptor {
    /** Name of the tab, shown always */
    @memo
    readonly header: () => void
    /** Content of the tab, shown when navigation happens. */
    @memo
    // @SuppressWarnings("optional-interface-property")
    readonly content?: () => void
}

/**
 * Tabs controller, keeping track of all tabs that could be shown.
 */
export class TabController extends SwipeController<TabDescriptor> {
    /**
     * Creates a new controller with the given initial tabs.
     * @param contents - tab descriptors representing all tabs initially available
     */
    static $_invoke(...contents: TabDescriptor[]): TabController {
        return new TabController(contents)
    }

    /**
     * Creates a new controller with the given initial tabs and optional behavior settings.
     * @param contents - an array of tab descriptors representing all tabs initially available
     * @param options - an optional options to configure various behavior aspects of the tab component.
     */
    constructor(contents: ReadonlyArray<TabDescriptor>, options?: SwipeOptions) {
        super(contents, options)
    }
}

function Hash<T>(element: T, index: int): int {
    return Runtime.getHashCodeByValue(element).toInt()
}

@memo
function TabHeader(tab: TabDescriptor, index: int): void {
    contextLocalScope<int>(CURRENT_TAB_INDEX, index, tab.header)
}

@memo
function TabHeaders(): void {
    const controller = CurrentTabController()
    RepeatByArray<TabDescriptor>(controller.views, Hash<TabDescriptor>, TabHeader)
}

@memo
function TabContent(): void {
    const controller = CurrentTabController()
    Swipe<TabDescriptor>(controller, (tab, current) => {
        tab.content?.()
    })
}

@memo
function defaultStyle(): ScrollableFlowStyle {
    return {
        contentGap: AmbientTheme().spacing.sm,
        backgroundColor: Color.gray(200),
        padding: indents(10),
    }
}

/**
 * Basic tab control mechanism with predefined tabs layed out by Flex layout.
 * @param controller of the tabs
 * @param style of tabs
 */
@memo
export function BasicFlowTabs(controller: TabController, style?: OrientedFlowStyle): void {
    contextLocalScope(CURRENT_TAB_CONTROLLER, controller) {
        FlowTabContent(style ?? defaultStyle(), controller.options?.slide === Orientation.Vertical)
    }
}

@memo
function FlowTabContent(style: OrientedFlowStyle, vertical: boolean) {
    Flow({
        contentAlignment: vertical ? Alignment.StartCenter : Alignment.CenterTop,
        orientation: vertical ? Orientation.Horizontal : Orientation.Vertical,
    }) {
        Flow(withOrientation(vertical ? Orientation.Vertical : Orientation.Horizontal, style)) {
            UseStyle({
                widthPolicy: vertical ? SizePolicy.Wrapped : undefined,
                heightPolicy: vertical ? undefined : SizePolicy.Wrapped,
            })
            TabHeaders()
        }
        TabContent()
    }
}

@memo
export function ScrollableBasicFlowTabs(controller: TabController, style?: ScrollableFlowStyle): void {
    contextLocalScope(CURRENT_TAB_CONTROLLER, controller) {
        ScrollableFlowTabContent(style ?? defaultStyle(), controller.options?.slide === Orientation.Vertical)
    }
}

/**
 * Keeps the selected tab's header in view: scrolls the header strip to center the selected tab
 * whenever the selection changes (and once on first layout, once sizes are known). Implemented
 * as a @memo hook called from the header builder — the memo plugin only preserves side-effects
 * that live inside a called @memo function, not free statements in a builder lambda.
 */
@memo
function UseTabHeaderAutoScroll(adapter: ScrollAdapter, controller: TabController): void {
    const selectedIndex: int = controller.selectedIndex
    const tabCount: int = controller.views.length
    const lastScrolled = rememberMutableState<int>(-1)
    const contentSize: float = adapter.contentSize
    const viewSize: float = adapter.viewSize
    const scrollAmount: float = adapter.scrollAmount
    if (selectedIndex != lastScrolled.value && tabCount > 1 && contentSize > 0) {
        // Proportional estimate of the selected tab's center (robust: half the viewport is far
        // wider than per-tab width variance), clamped to the scrollable range.
        const denom: float = (tabCount - 1).toFloat()
        const estimatedCenter: float = contentSize * selectedIndex.toFloat() / denom
        const target: float = clamp(estimatedCenter - viewSize / 2, 0, scrollAmount).toFloat()
        // Defer state writes (lastScrolled + scrollTo) — mutating MutableState during the
        // call-tree update throws "prohibited to modify a state when updating a call tree".
        scheduleCallback(() => {
            lastScrolled.value = selectedIndex
            adapter.scrollTo(target)
        })
    }
}

@memo
function ScrollableFlowTabContent(style: ScrollableFlowStyle, vertical: boolean) {
    Flow({
        contentAlignment: vertical ? Alignment.StartCenter : Alignment.CenterTop,
        orientation: vertical ? Orientation.Horizontal : Orientation.Vertical,
    }) {
        // Tab header bar — scrollable with overlay arrows
        Container({
            widthPolicy: vertical ? SizePolicy.Wrapped : undefined,
            heightPolicy: vertical ? undefined : SizePolicy.Wrapped,
            clippable: true,
            backgroundColor: style.backgroundColor ?? Color.gray(200),
        }) {
            const adapter = rememberScrollAdapter(style.initialOffset, style.autoScrollToEnd)
            UseTabHeaderAutoScroll(adapter, CurrentTabController())
            Scrollable(adapter, withOrientation(vertical ? Orientation.Vertical : Orientation.Horizontal, style)) {
                UseStyle({
                    widthPolicy: vertical ? SizePolicy.Wrapped : undefined,
                    heightPolicy: vertical ? undefined : SizePolicy.Wrapped,
                })
                TabHeaders()
            }

            // Left scroll arrow overlay
            if (adapter.contentOffset > 0) {
                Button({
                    buttonShape: ButtonShapeType.Equal,
                    buttonCorners: ButtonCornersType.Full,
                    buttonView: ButtonViewType.Outlined,
                    backgroundColor: Color.White,
                    alignment: vertical ? Alignment.CenterTop : Alignment.StartCenter,
                    onClick: () => { adapter.scrollBy(-120) },
                }) {
                    IconByPathSVG(12, SvgIcons.ArrowLeft, { foreground: Color.DarkGray })
                }
            }

            // Right scroll arrow overlay
            if (adapter.scrollAmount > 0 && adapter.contentOffset < adapter.scrollAmount) {
                Button({
                    buttonShape: ButtonShapeType.Equal,
                    buttonCorners: ButtonCornersType.Full,
                    buttonView: ButtonViewType.Outlined,
                    backgroundColor: Color.White,
                    alignment: vertical ? Alignment.CenterBottom : Alignment.EndCenter,
                    onClick: () => { adapter.scrollBy(120) },
                }) {
                    IconByPathSVG(12, SvgIcons.ArrowRight, { foreground: Color.DarkGray })
                }
            }
        }
        TabContent()
    }
}

/**
 * Basic tabs made from array of given descriptors. Ensure that array is stable, so that
 * function is not always recomputed.
 * @param tabs - array of tabs
 * @param style - style of tabs
 */
@memo
export function BasicTabsOf(tabs: ReadonlyArray<TabDescriptor>, style?: OrientedFlowStyle): void {
    let controller = remember(() => new TabController(tabs))
    BasicFlowTabs(controller, style)
}


const CURRENT_TAB_CONTROLLER = "ohos.koala.tab.controller"
const CURRENT_TAB_INDEX = "ohos.koala.tab.index"

/**
 * Read the current tab controller from the context.
 * Only valid within a tab component.
 */
@memo
export function CurrentTabController(): TabController {
    return contextLocalValue<TabController>(CURRENT_TAB_CONTROLLER)
}

/**
 * Read the current tab index from the context.
 * Only valid within a tab header function from the tab descriptor.
 */
@memo
export function CurrentTabIndex(): int {
    return contextLocalValue<int>(CURRENT_TAB_INDEX)
}

/**
 * Returns whether the current tab from the context is selected or not.
 * Only valid within a tab header function from the tab descriptor.
 */
@memo
export function CurrentTabSelected(): boolean {
    const controller = CurrentTabController()
    const index = CurrentTabIndex()
    return controller.selectedIndex === index
}

/**
 * Returns the click listener to select the current tab from the context.
 * Only valid within a tab header function from the tab descriptor.
 */
@memo
export function CurrentTabSelectOnClick(): (event: PointerEvent) => void {
    const controller = CurrentTabController()
    const index = CurrentTabIndex()
    return () => { controller.select(index) }
}

/**
 * A simple implementation of a tab header that renders a button.
 * The tab index is automatically read from the context,
 * so no manual index parameter is required.
 * @param name - The tab name to display on the button.
 */
@memo
export function BasicTabHeader(name: string): void {
    Button({
        widthPolicy: SizePolicy.Wrapped,
        height: 26,
        padding: indents(10, 0),
        corners: roundedCorners(10, 10, 0, 0),
        onClick: CurrentTabSelectOnClick(),
    }) {
        Text(name, {
            fontStyle: CurrentTabSelected() ? FontStyle.BOLD : FontStyle.NORMAL
        })
    }
}
