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
import { rememberMutableState, RepeatByArray } from 'arkui.incremental.runtime'
import { FontStyle } from 'arktsx.graphics'
import {
    OnClick,
    AmbientTheme,
    UseStyle,
    Container,
    SizePolicy,
    indents,
    Color,
    roundedCorners,
    RoundedCorners,
    Text as ArkText,
    Flow,
    Column as ArkColumn,
    Alignment
} from "arktsx.ui"
import { CatalogComponentCommonOptions, UseA2UIStyle } from "./types"
import { renderChild } from "./renderer"
import { currentSurfaceState } from "./state"

// ─── Parse helpers ─────────────────────────────────────────────

/** Validate a metric value: must be >= 0 and finite. Returns undefined on invalid input. */
function normalizeTabMetric(value: number): number | undefined {
    if (Number.isFinite(value) && value >= 0) return value
    return undefined
}

/** Validate a font-weight value: numeric string (100-900, step 100) or named weight. */
function normalizeTabFontWeight(value: string): string | undefined {
    if (value.length === 0) return undefined
    // Try numeric first: "400", "700", etc.
    const num = Number.parseFloat(value)
    if (!Number.isNaN(num) && Number.isFinite(num) && Number.isInteger(num) &&
        num >= 100 && num <= 900 && num % 100 === 0) {
        return num.toString()
    }
    // Named weights
    const normalized = value.trim().toLowerCase()
    switch (normalized) {
        case "lighter":
        case "normal":
        case "regular":
        case "medium":
        case "bold":
        case "bolder":
            return normalized
        default:
            return undefined
    }
}

/** Map a fontWeight string to FontStyle for rendering. */
function fontWeightToFontStyle(fw: string | undefined, isSelected: boolean): FontStyle {
    if (fw !== undefined) {
        switch (fw) {
            case "bold":
            case "bolder":
            case "700":
            case "800":
            case "900":
                return FontStyle.BOLD
            case "normal":
            case "regular":
            case "medium":
            case "lighter":
            case "100":
            case "200":
            case "300":
            case "400":
            case "500":
            case "600":
                return FontStyle.NORMAL
        }
    }
    return isSelected ? FontStyle.BOLD : FontStyle.NORMAL
}

// ─── Default colors ────────────────────────────────────────────

const DEFAULT_ACTIVE_COLOR = Color.rgb(0x00, 0xB4, 0xF9)
const DEFAULT_ACTIVE_TEXT_COLOR = Color.White
const DEFAULT_INACTIVE_TEXT_COLOR = Color.DarkGray
const DEFAULT_TAB_BAR_BG = Color.gray(230)
const DEFAULT_FONT_SIZE: number = 13
const CAPSULE_BORDER_RADIUS: int = 18
const CAPSULE_CORNERS: RoundedCorners = roundedCorners(CAPSULE_BORDER_RADIUS)
const UNDERLINE_CORNERS: RoundedCorners = roundedCorners(8, 8, 0, 0)

// ─── TabItem ───────────────────────────────────────────────────

export class TabItem {
    /** Required: Title of the tab */
    title: string
    /** Required: Child component ID (reference to component) */
    child: string
    /** Optional: Text color when selected (hex string) */
    selectedColor?: Color
    /** Optional: Text color when not selected (hex string) */
    unSelectedColor?: Color
    /** Optional: Background color when selected (hex string) */
    selectedBackgroundColor?: Color
    /** Optional: Background color when not selected (hex string) */
    defaultBackgroundColor?: Color
    /** Optional: Border color when selected (hex string) */
    selectedBorderColor?: Color
    /** Optional: Border color when not selected (hex string) */
    defaultBorderColor?: Color
    /** Optional: Font size (must be >=0, finite). Default 13. */
    fontSize?: number
    /** Optional: Font weight (named or 100-900 steps). */
    fontWeight?: string

    constructor() {
        this.title = "main"
        this.child = ""
    }

    constructor(title: string, child: string) {
        this.title = title
        this.child = child
    }

    /** Resolve background color based on selection state. */
    resolveBackground(isSelected: boolean): Color {
        if (isSelected) return this.selectedBackgroundColor ?? DEFAULT_ACTIVE_COLOR
        return this.defaultBackgroundColor ?? Color.Transparent
    }

    /** Resolve text color based on selection state. */
    resolveTextColor(isSelected: boolean): Color {
        if (isSelected) return this.selectedColor ?? DEFAULT_ACTIVE_TEXT_COLOR
        return this.unSelectedColor ?? DEFAULT_INACTIVE_TEXT_COLOR
    }

    /** Resolve font style. */
    resolveFontStyle(isSelected: boolean): FontStyle {
        return fontWeightToFontStyle(this.fontWeight, isSelected)
    }

    /** Parse a single TabItem from JSON element */
    static fromJSON(jsonElement: jsonx.JsonElement): TabItem | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined

        const titleElem = jsonElement.tryGetElement("title")
        if (titleElem === undefined || titleElem.jsonType !== jsonx.JsonType.JsonString) return undefined
        const title = titleElem.asString()

        const childElem = jsonElement.tryGetElement("child")
        if (childElem === undefined || childElem.jsonType !== jsonx.JsonType.JsonString) return undefined
        const child = childElem.asString()

        const tabItem = new TabItem(title, child)

        // Parse optional style properties from "styles" object (per extended schema).
        const stylesElem = jsonElement.tryGetElement("styles")
        if (stylesElem !== undefined && stylesElem.jsonType === jsonx.JsonType.JsonObject) {
            tabItem.selectedColor = Color.parseSafely(stylesElem.tryGetString("selectedColor"))
            tabItem.unSelectedColor = Color.parseSafely(stylesElem.tryGetString("unSelectedColor"))
            tabItem.selectedBackgroundColor = Color.parseSafely(stylesElem.tryGetString("selectedBackgroundColor"))
            tabItem.defaultBackgroundColor = Color.parseSafely(stylesElem.tryGetString("defaultBackgroundColor"))
            tabItem.selectedBorderColor = Color.parseSafely(stylesElem.tryGetString("selectedBorderColor"))
            tabItem.defaultBorderColor = Color.parseSafely(stylesElem.tryGetString("defaultBorderColor"))

            const fsElem = stylesElem.tryGetElement("fontSize")
            if (fsElem !== undefined && fsElem.jsonType === jsonx.JsonType.JsonNumber) {
                const fs = normalizeTabMetric(fsElem.asDouble())
                if (fs !== undefined) tabItem.fontSize = fs
            }
            tabItem.fontWeight = normalizeTabFontWeight(stylesElem.tryGetString("fontWeight"))
        }

        return tabItem
    }
}

// ─── TabsOptions ───────────────────────────────────────────────

export class TabsOptions extends CatalogComponentCommonOptions {
    /** Required: Array of tab definitions */
    tabs: TabItem[]
    /** Optional: Initial tab index (0-based). Validated against tab count. */
    tabIndex?: number
    /** Optional: Tab visual style ("capsule" or "underline"). Affects border radius. */
    tabType?: string

    constructor() {
        super()
        this.tabs = []
    }
    constructor(id: string, tabs: TabItem[]) {
        super(id)
        this.tabs = tabs
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): TabsOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined

        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) return undefined

        // tabs is optional — children can arrive incrementally via children/pushStreamedChild
        let tabs: TabItem[] = []
        const tabsElem = jsonElement.tryGetElement("tabs")
        if (tabsElem !== undefined && tabsElem.jsonType === jsonx.JsonType.JsonArray) {
            const tabsArray = tabsElem.asArray()
            for (let i = 0; i < tabsArray.length; i++) {
                const tabItem = TabItem.fromJSON(tabsArray[i])
                if (tabItem !== undefined) {
                    tabs.push(tabItem)
                }
            }
        }

        const options = new TabsOptions(commonOptions.id, tabs)
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional tabIndex (initial selected tab). Validated in render.
        const tiElem = jsonElement.tryGetElement("tabIndex")
        if (tiElem !== undefined && tiElem.jsonType === jsonx.JsonType.JsonNumber) {
            const raw = tiElem.asDouble()
            if (Number.isFinite(raw) && Number.isInteger(raw) && raw >= 0) {
                options.tabIndex = raw.toInt()
            }
        }

        // Parse optional tabType ("capsule" or "underline").
        const ttElem = jsonElement.tryGetElement("tabType")
        if (ttElem !== undefined && ttElem.jsonType === jsonx.JsonType.JsonString) {
            const tt = ttElem.asString().trim().toLowerCase()
            if (tt === "capsule" || tt === "underline") options.tabType = tt
        }

        return options
    }

    pushStreamedChild(childId: string): void {
        // Skip if this child is already a tab (e.g. from initial JSON parse)
        for (let i = 0; i < this.tabs.length; i++) {
            if (this.tabs[i].child === childId) return
        }
        this.tabs.push(new TabItem(`Tab ${this.tabs.length + 1}`, childId))
    }

    /** Create a shallow copy so @memo detects the mutation. */
    clone(): TabsOptions {
        const tabsCopy: TabItem[] = []
        for (let i = 0; i < this.tabs.length; i++) {
            tabsCopy.push(this.tabs[i])
        }
        const copy = new TabsOptions(this.id, tabsCopy)
        copy.accessibility = this.accessibility
        copy.weight = this.weight
        copy.columnSpan = this.columnSpan
        copy.rowSpan = this.rowSpan
        copy.tabIndex = this.tabIndex
        copy.tabType = this.tabType
        return copy
    }
}

/** Clamp a tabIndex to the valid range [0, tabCount-1]. Returns clamped value. */
function clampTabIndex(tabIndex: number, tabCount: int): int {
    if (tabIndex < 0) return 0
    if (tabIndex >= tabCount) return (tabCount - 1).toInt()
    return tabIndex.toInt()
}

/** Get the border radius for the tab type. Capsule: 18, underline/default: 8/8/0/0. */
function tabCornerRadius(tabType: string | undefined): RoundedCorners {
    if (tabType === "capsule") return CAPSULE_CORNERS
    return UNDERLINE_CORNERS
}

// ─── TabsHeaderBar component ────────────────────────────────────

/**
 * Render the tab header bar as a separate @memo function so that
 * currentIndex is an explicit value argument. When it changes the
 * function re-executes, and Repeat inside it re-renders each tab slot.
 */
@memo
function TabsHeaderBar(
    tabs: TabItem[],
    currentIndex: int,
    tabType: string | undefined,
    onSelect: (idx: int) => void,
): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        backgroundColor: AmbientTheme().colors.background.secondary,
        padding: indents(6, 4, 0, 4),
    }) {
        Flow({
            contentGap: AmbientTheme().spacing.sm,
        }) {
            UseStyle({ heightPolicy: SizePolicy.Wrapped })
            // Key includes currentIndex so the selected tab slot changes identity,
            // forcing RepeatByArray to recreate it (and the deselected one) with
            // the correct background color.
            RepeatByArray<TabItem>(tabs,
                (_tab: TabItem, idx: int): int => idx === currentIndex ? -1 : idx,
                (tab: TabItem, idx: int) => {
                const isSelected = currentIndex === idx
                const bgColor = tab.resolveBackground(isSelected)
                const txtColor = tab.resolveTextColor(isSelected)
                Container({
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                    padding: indents(10, 8),
                    backgroundColor: bgColor,
                    corners: tabCornerRadius(tabType),
                }) {
                    OnClick(() => { onSelect(idx) })
                    ArkText(tab.title, {
                        fontSize: tab.fontSize ?? DEFAULT_FONT_SIZE,
                        fontStyle: tab.resolveFontStyle(isSelected),
                        color: txtColor,
                    })
                }
            })
        }
    }
}

// ─── Tabs component ────────────────────────────────────────────

@memo
export function Tabs(
    options: TabsOptions,
    @memo
    content?: (tabId: string) => void
): void {
    UseA2UIStyle(options)

    // Resolve initial index: saved > tabIndex option > 0. Clamp to valid range.
    const surfaceState = currentSurfaceState()
    const savedIndex = surfaceState.getTabIndex(options.id)
    let initialIndex: int = savedIndex !== undefined ? savedIndex : 0
    const explicitIndex = options.tabIndex
    if (explicitIndex !== undefined && savedIndex === undefined) {
        initialIndex = clampTabIndex(explicitIndex, options.tabs.length)
    }
    const currentIndex = rememberMutableState<int>(initialIndex)
    const isCapsule = options.tabType === "capsule"

    ArkColumn({
        contentAlignment: Alignment.CenterTop,
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
    }, () => {
        // Tab header bar — TabsHeaderBar is a separate @memo with
        // currentIndex.value as an explicit argument, so it re-executes
        // on selection changes.
        TabsHeaderBar(options.tabs, currentIndex.value, options.tabType, (idx: int) => {
            currentIndex.value = idx
            surfaceState.setTabIndex(options.id, idx)
        })
        // Accent underline (hidden for capsule since the capsule shape is enough).
        if (!isCapsule) {
            const activeTab = options.tabs[currentIndex.value]
            const underlineColor = activeTab.selectedBackgroundColor ?? AmbientTheme().colors.base.primary
            Container({
                widthPolicy: SizePolicy.Stretched,
                height: 2,
                backgroundColor: underlineColor,
            })
        }
        // Tab content
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            if (content !== undefined) {
                content(options.tabs[currentIndex.value].child)
            } else {
                renderChild(options.tabs[currentIndex.value].child)
            }
        }
    })
}
