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

// The cardkit slider on the wire: a cell-filling slider that orients itself to
// its box (vertical in a tall cell, horizontal in a wide one).

import { memo } from 'arkui.incremental.runtime.annotations'
import { UseComponentInfo } from "arktsx.ui"
import {
    a2uiIdProps,
    Action,
    ActionParser,
    CatalogComponentCommonOptions,
    DynamicNumber,
    DynamicParser,
    DynamicString,
} from "../types"
import { currentDynamicValueResolver } from "../state"
import { CardSlider as KitCardSlider, CardSliderStyle } from "./cardkit"

export class CardSliderOptions extends CatalogComponentCommonOptions {
    /** Required: the bound value. Written back as the user drags. */
    value: DynamicNumber = 0
    /** Required: minimum allowed value. */
    min: DynamicNumber = 0
    /** Required: maximum allowed value. */
    max: DynamicNumber = 100
    /** Optional: label drawn beside the track. */
    label?: DynamicString
    /** Fired on every change, with the value in the context. */
    action?: Action

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): CardSliderOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const common = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (common === undefined) return undefined
        const options = new CardSliderOptions(common.id)
        options.accessibility = common.accessibility
        options.weight = common.weight
        options.columnSpan = common.columnSpan
        options.rowSpan = common.rowSpan

        const value = jsonElement.tryGetElement("value")
        if (value === undefined) return undefined
        const parsedValue = DynamicParser.parseDynamicNumber(value)
        if (parsedValue === undefined) return undefined
        options.value = parsedValue

        const min = jsonElement.tryGetElement("min")
        if (min === undefined) return undefined
        const parsedMin = DynamicParser.parseDynamicNumber(min)
        if (parsedMin === undefined) return undefined
        options.min = parsedMin

        const max = jsonElement.tryGetElement("max")
        if (max === undefined) return undefined
        const parsedMax = DynamicParser.parseDynamicNumber(max)
        if (parsedMax === undefined) return undefined
        options.max = parsedMax

        const label = jsonElement.tryGetElement("label")
        if (label !== undefined) {
            const parsedLabel = DynamicParser.parseDynamicString(label)
            if (parsedLabel !== undefined) {
                options.label = parsedLabel
            }
        }

        const action = jsonElement.tryGetElement("action")
        if (action !== undefined) {
            options.action = ActionParser.parseAction(action)
        }
        return options
    }
}

@memo
export function CardSlider(options: CardSliderOptions): void {
    const resolver = currentDynamicValueResolver()
    const label: string | undefined = options.label !== undefined
        ? resolver.resolveDynamicString(options.label!)
        : undefined
    UseComponentInfo({ name: "CardSlider", properties: a2uiIdProps(options.id) })
    KitCardSlider({
        value: resolver.resolveDynamicNumber(options.value) ?? 0,
        min: resolver.resolveDynamicNumber(options.min) ?? 0,
        max: resolver.resolveDynamicNumber(options.max) ?? 100,
        label: label,
        onValueChanged: (value: number): void => {
            resolver.updateDynamicNumber(options.value, value)
            const action: Action | undefined = options.action
            if (action !== undefined) {
                action.invoke(resolver)
            }
        },
    } as CardSliderStyle)
}
