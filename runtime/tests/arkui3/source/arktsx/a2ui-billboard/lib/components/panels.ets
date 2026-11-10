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
import { memoBind } from 'arkui.incremental.runtime'
import {
    ComponentCommonOptions,
    DynamicParser,
    DynamicString,
    parseContentText,
    renderChild,
} from "arktsx.a2ui"
import { Card, Callout as PresoCallout, Panels, Panel as PresoPanel } from "arktsx.preso"
import { resolveStringField } from "./dynamicValue"

// Themed surfaces: Panel (preso Card), PanelRow (preso Panels — N equal panels),
// Callout (accent-edged note). Titles resolve dynamically so a surface's panels
// retitle from updateDataModel pushes.

function parseDynamicStringField(jsonElement: jsonx.JsonElement, key: string): DynamicString | undefined {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined) return undefined
    return DynamicParser.parseDynamicString(elem)
}

export class BillboardPanelOptions extends ComponentCommonOptions {
    title?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardPanelOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardPanelOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.title = parseDynamicStringField(jsonElement, "title")
        return options
    }
}

@memo
export function BillboardPanel(options: BillboardPanelOptions, @memo content?: () => void): void {
    const title = resolveStringField(options.title)
    Card(title, content ?? @memo () => {})
}

export class BillboardPanelRowOptions extends ComponentCommonOptions {
    children: string[] = []
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardPanelRowOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardPanelRowOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const childrenElem = jsonElement.tryGetElement("children")
        if (childrenElem !== undefined && childrenElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = childrenElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                if (arr[i].jsonType === jsonx.JsonType.JsonString) options.children.push(arr[i].asString())
            }
        }
        return options
    }
}

@memo
export function BillboardPanelRow(options: BillboardPanelRowOptions): void {
    const panels: PresoPanel[] = []
    for (let i = 0; i < options.children.length; i++) {
        panels.push({ title: "", content: memoBind(renderChild, options.children[i]) })
    }
    if (panels.length === 0) return
    Panels(panels)
}

export class BillboardCalloutOptions extends ComponentCommonOptions {
    content?: DynamicString
    title?: DynamicString
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardCalloutOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardCalloutOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        options.content = parseContentText(jsonElement)
        options.title = parseDynamicStringField(jsonElement, "title")
        return options
    }
}

@memo
export function BillboardCallout(options: BillboardCalloutOptions): void {
    const text = resolveStringField(options.content)
    const title = resolveStringField(options.title)
    PresoCallout(text, title)
}
