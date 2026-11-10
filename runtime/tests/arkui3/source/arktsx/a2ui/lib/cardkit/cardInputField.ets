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

/*
The cardkit input, on the wire.

[CardInputField] is to [TextField] what [CardText] is to [Text]: the same control
with the cell as its box. The catalog's field stretches its width and wraps its
height, with the text on one line and at a fixed size, so a field dropped into a
grid cell neither fills it nor fits its text to it — which is the whole point of
a cell.

The value keeps the catalog's data binding: the field writes through
`updateDynamicString` and fires the component's action, so a submit button
reading the same `$path` sees what was typed.
*/

import { memo } from 'arkui.incremental.runtime.annotations'
import { UseComponentInfo } from "arktsx.ui"
import {
    a2uiIdProps,
    ActionParser,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    Action,
} from "../types"
import { currentDynamicValueResolver } from "../state"
import { CardTextField as KitCardTextField, CardTextFieldStyle } from "./cardkit"

export class CardInputFieldOptions extends CatalogComponentCommonOptions {
    /** Required: the bound value. Written back as the user types. */
    value: DynamicString = ""
    /** Placeholder shown while the field is empty. */
    label?: DynamicString
    /** Smallest size the text may shrink to. Default 8. */
    minFontSize?: number
    /** Largest size the text may grow to. Default 96. */
    maxFontSize?: number
    /** Fired on every change, with the typed text in the context. */
    action?: Action

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): CardInputFieldOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const common = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (common === undefined) return undefined
        const options = new CardInputFieldOptions(common.id)
        options.accessibility = common.accessibility
        options.weight = common.weight
        options.columnSpan = common.columnSpan
        options.rowSpan = common.rowSpan

        const value = jsonElement.tryGetElement("value")
        if (value === undefined) return undefined
        const parsed = DynamicParser.parseDynamicString(value)
        if (parsed === undefined) return undefined
        options.value = parsed

        const label = jsonElement.tryGetElement("label")
        if (label !== undefined) {
            options.label = DynamicParser.parseDynamicString(label)
        }
        const minFont = jsonElement.tryGetElement("minFontSize")
        if (minFont !== undefined && minFont.jsonType === jsonx.JsonType.JsonNumber) {
            const value = minFont.asDouble()
            if (value > 0) options.minFontSize = value
        }
        const maxFont = jsonElement.tryGetElement("maxFontSize")
        if (maxFont !== undefined && maxFont.jsonType === jsonx.JsonType.JsonNumber) {
            const value = maxFont.asDouble()
            if (value > 0) options.maxFontSize = value
        }
        const action = jsonElement.tryGetElement("action")
        if (action !== undefined) {
            options.action = ActionParser.parseAction(action)
        }
        return options
    }
}

@memo
export function CardInputField(options: CardInputFieldOptions): void {
    const resolver = currentDynamicValueResolver()
    const label: DynamicString | undefined = options.label
    const placeholder: string = label === undefined ? "" : (resolver.resolveDynamicString(label) ?? "")
    UseComponentInfo({ name: "CardInputField", properties: a2uiIdProps(options.id) })
    KitCardTextField({
        value: resolver.resolveDynamicString(options.value) ?? "",
        placeholder: placeholder,
        minFontSize: options.minFontSize,
        maxFontSize: options.maxFontSize,
        onValueChanged: (newValue: string): void => {
            resolver.updateDynamicString(options.value, newValue)
            const action: Action | undefined = options.action
            if (action !== undefined) {
                action.invoke(resolver)
            }
        },
    } as CardTextFieldStyle)
}
