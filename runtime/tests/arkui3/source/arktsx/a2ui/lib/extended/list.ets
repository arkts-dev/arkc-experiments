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

/**
 * Extended list component for the HarmonyOS Extension Protocol.
 * Wraps ScrollableColumn / ScrollableRow with direction and spacing.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { Scrollable, ScrollBar, ScrollBarDisplayMode, Orientation, rememberScrollAdapter, ScrollAdapter, ScrollCondition, UseStyle, SizePolicy, OrientedFlowStyle } from "arktsx.ui"
import { ComponentCommonOptions } from "../types"
import { currentDynamicValueResolver, currentSurfaceState } from "../state"
import { parseStylesField, ExtendedRegistryComponent, EventHandlerChain, parseEventHandlers } from "./common"
import { applyStylesFromJson } from "../styles/styleApplier"
import { parseStyles } from "../styles/styleParser"

export class ExtendedListOptions extends ComponentCommonOptions {
    styles?: jsonx.JsonElement
    direction?: string
    space?: number
    scrollBar?: string
    onReachEnd?: EventHandlerChain
    onReachStart?: EventHandlerChain
    constructor() { super() }

    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedListOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedListOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.styles = parseStylesField(jsonElement)
        const dElem = options.styles?.tryGetElement("listDirection")
        if (dElem !== undefined && dElem.jsonType === jsonx.JsonType.JsonString) options.direction = dElem.asString()
        const sElem = jsonElement.tryGetElement("space")
        if (sElem !== undefined && sElem.jsonType === jsonx.JsonType.JsonNumber) {
            const space = sElem.asDouble()
            options.space = space >= 0 ? space : 0  // negative → 0 per spec
        }
        // Parse scrollBar from styles (spec: "off" | "auto" | "on", default "auto")
        const sbElem = options.styles?.tryGetElement("scrollBar")
        if (sbElem !== undefined && sbElem.jsonType === jsonx.JsonType.JsonString) {
            options.scrollBar = sbElem.asString().toLowerCase()
        }
        options.onReachEnd = parseEventHandlers(jsonElement, "onReachEnd")
        options.onReachStart = parseEventHandlers(jsonElement, "onReachStart")
        return options
    }
}

@memo
export function ExtendedList(options: ExtendedListOptions, @memo content?: () => void): void {
    let resolver = currentDynamicValueResolver()
    let surfaceState = currentSurfaceState()
    const isHorizontal = options.direction === "horizontal"
    const orientation = isHorizontal ? Orientation.Horizontal : Orientation.Vertical
    const styles = options.styles

    const adapter = rememberScrollAdapter()

    // Reach detection: fire onReachEnd/onReachStart once on the edge crossing.
    const onReachEnd = options.onReachEnd
    const onReachStart = options.onReachStart
    let firedReachEnd = false
    let firedReachStart = false
    adapter.onOffsetChanged = (condition: ScrollCondition): void => {
        const scrollable = condition.contentSize > condition.viewSize
        const atEnd = scrollable && condition.offset >= condition.contentSize - condition.viewSize
        const atStart = condition.offset <= 0f
        if (atEnd && !firedReachEnd) {
            firedReachEnd = true
            if (onReachEnd !== undefined) onReachEnd.wire(resolver, surfaceState)()
        }
        if (!atEnd) firedReachEnd = false
        if (atStart && !firedReachStart) {
            firedReachStart = true
            if (onReachStart !== undefined) onReachStart.wire(resolver, surfaceState)()
        }
        if (!atStart) firedReachStart = false
    }

    // scrollBar display mode: "off" | "auto" | "on" (default "auto" per spec).
    const displayMode = options.scrollBar === "off" ? ScrollBarDisplayMode.Off
        : options.scrollBar === "on" ? ScrollBarDisplayMode.On
        : ScrollBarDisplayMode.Auto

    ExtendedRegistryComponent(styles, () => {
        Scrollable(adapter, {
            orientation: orientation,
            contentGap: options.space ?? 0,
            widthPolicy: isHorizontal ? SizePolicy.Wrapped : SizePolicy.Stretched,
            heightPolicy: isHorizontal ? SizePolicy.Stretched : SizePolicy.Wrapped,
        } as OrientedFlowStyle) {
            if (styles !== undefined) applyStylesFromJson(styles, false)
            content?.()
        }
        ScrollBar(adapter, orientation, { displayMode: displayMode })
    })
}

