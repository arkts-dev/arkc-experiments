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
    Component,
    UseStyle,
    Slider as ArkSlider,
    rememberSliderState,
    AmbientTheme,
    SizePolicy,
    Text as ArkText,
    Column as ArkColumn,
    Alignment,
    Color
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicNumber,
    DynamicString,
    DataBinding,
    DynamicTypeChecker,
    UseA2UIStyle
} from "./types"
import { currentDynamicValueResolver } from "./state"

export class SliderOptions extends CatalogComponentCommonOptions {
    /** Required: Current value of the slider */
    value: DynamicNumber
    /** Required: Minimum allowed value */
    min: DynamicNumber
    /** Required: Maximum allowed value */
    max: DynamicNumber
    /** Optional: Label for the slider */
    label?: DynamicString

    constructor() {
        super()
        this.value = 0
        this.min = 0
        this.max = 100
    }

    constructor(id: string, value: DynamicNumber, min: DynamicNumber, max: DynamicNumber, label?: DynamicString) {
        super(id)
        this.value = value
        this.min = min
        this.max = max
        if (label !== undefined) this.label = label
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): SliderOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Extract required value field - DynamicNumber
        const valueElem = jsonElement.tryGetElement("value")
        if (valueElem === undefined) {
            return undefined
        }
        const value = DynamicParser.parseDynamicNumber(valueElem)
        if (value === undefined) {
            return undefined
        }

        // Extract required min field - DynamicNumber
        const minElem = jsonElement.tryGetElement("min")
        if (minElem === undefined) {
            return undefined
        }
        const min = DynamicParser.parseDynamicNumber(minElem)
        if (min === undefined) {
            return undefined
        }

        // Extract required max field - DynamicNumber
        const maxElem = jsonElement.tryGetElement("max")
        if (maxElem === undefined) {
            return undefined
        }
        const max = DynamicParser.parseDynamicNumber(maxElem)
        if (max === undefined) {
            return undefined
        }

        // Validate that min <= value <= max (only when all are numbers)
        if (min instanceof number && value instanceof number && max instanceof number) {
            if (min > max || value < min || value > max) {
                return undefined
            }
        }

        const options = new SliderOptions(commonOptions.id, value, min, max)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional label field - DynamicString
        const labelElem = jsonElement.tryGetElement("label")
        if (labelElem !== undefined) {
            const label = DynamicParser.parseDynamicString(labelElem)
            if (label !== undefined) {
                options.label = label
            }
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

@memo
export function Slider(options: SliderOptions): void {
    let resolver = currentDynamicValueResolver()
    let sliderValue = resolver.resolveDynamicNumber(options.value) ?? 0
    let sliderMin = resolver.resolveDynamicNumber(options.min) ?? 0
    let sliderMax = resolver.resolveDynamicNumber(options.max) ?? 100
    // @SuppressWarnings("implicit-truthiness")
    let sliderLabel = options.label ? resolver.resolveDynamicString(options.label!) : undefined
    Component({}) {
        UseA2UIStyle(options)
        UseStyle({ sizePolicy: SizePolicy.Wrapped })
        ArkColumn({
            alignment: Alignment.CenterTop,
            backgroundColor: Color.Transparent,
            contentGap: AmbientTheme().spacing.sm,
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
        }) {
            const sliderState = rememberSliderState(sliderValue)
            ArkSlider(sliderState, {
                start: sliderMin,
                end: sliderMax,
                onValueChanged: (value: number) => {
                    resolver.updateDynamicNumber(options.value, value)
                }
                // todo: current Slider TRACK backgroundColor is colors.backgroundVariant. It disappeared on DARK theme :(
            })
            if (sliderLabel !== undefined && sliderLabel.length > 0) {
                ArkText(sliderLabel)
            }
        }
    }
}