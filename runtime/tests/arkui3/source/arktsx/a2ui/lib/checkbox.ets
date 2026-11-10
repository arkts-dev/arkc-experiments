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
    ThemeStyle,
    SizePolicy,
    CheckBox as ArkCheckBox,
    RadioButton as ArkRadioButton,
    CheckedButtonStyle
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DynamicBoolean,
    DataBinding,
    DynamicTypeChecker,
    UseA2UIStyle
} from "./types"
import {
    rememberMutableState
} from "arkui.incremental.runtime"
import {
    PointerEvent,
} from "arktsx.graphics"
import {
    currentDynamicValueResolver
} from "./state"

export enum CheckBoxDisplayStyle {
    Checkbox,
    RadioButton
}

export function parseCheckBoxDisplayStyle(value: string): CheckBoxDisplayStyle | undefined {
    switch (value.toLowerCase()) {
        case "checkbox": return CheckBoxDisplayStyle.Checkbox
        case "radiobutton": return CheckBoxDisplayStyle.RadioButton
        default: return undefined
    }
}

export class CheckBoxOptions extends CatalogComponentCommonOptions {
    /** Required: Label for the checkbox */
    label: DynamicString
    /** Required: Current checked state */
    value: DynamicBoolean
    /** Optional: Visual display style */
    displayStyle?: CheckBoxDisplayStyle = CheckBoxDisplayStyle.Checkbox

    constructor() {
        super()
        this.label = "checkbox"
        this.value = false
    }

    constructor(id: string, label: DynamicString, value: DynamicBoolean) {
        super(id)
        this.label = label
        this.value = value
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): CheckBoxOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Extract required label field - DynamicString
        const labelElem = jsonElement.tryGetElement("label")
        if (labelElem === undefined) {
            return undefined
        }
        const label = DynamicParser.parseDynamicString(labelElem)
        if (label === undefined) {
            return undefined
        }

        // Extract required value field - DynamicBoolean
        const valueElem = jsonElement.tryGetElement("value")
        if (valueElem === undefined) {
            return undefined
        }
        const value = DynamicParser.parseDynamicBoolean(valueElem)
        if (value === undefined) {
            return undefined
        }

        const options = new CheckBoxOptions(commonOptions.id, label, value)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional displayStyle field
        const displayStyleElem = jsonElement.tryGetElement("displayStyle")
        if (displayStyleElem !== undefined && displayStyleElem.jsonType === jsonx.JsonType.JsonString) {
            options.displayStyle = parseCheckBoxDisplayStyle(displayStyleElem.asString())
        }

        return options
    }
}

@memo
export function CheckBox(options: CheckBoxOptions): void {
    let resolver = currentDynamicValueResolver()
    let checkBoxLabelStr: string = resolver.resolveDynamicString(options.label) ?? "value"
    let checkBoxValueBool: boolean = resolver.resolveDynamicBoolean(options.value) ?? false
    const displayStyle = options.displayStyle ?? CheckBoxDisplayStyle.Checkbox
    const checkBoxChecked = rememberMutableState(checkBoxValueBool)
    Component({}) {
        // ArkCheckBox and ArkRadioButton have internal logic that inherits standard themed style for CheckBox and RadioButton
        UseA2UIStyle(options)
        UseStyle({ sizePolicy: SizePolicy.Wrapped })
        switch (displayStyle) {
            case CheckBoxDisplayStyle.Checkbox:
                ArkCheckBox(checkBoxChecked.value, {
                    onClick: (event: PointerEvent) => {
                        resolver.updateDynamicBoolean(options.value, !checkBoxChecked.value)
                        checkBoxChecked.value = !checkBoxChecked.value
                    },
                    text: checkBoxLabelStr
                } as CheckedButtonStyle)
                break;
            case CheckBoxDisplayStyle.RadioButton:
                ArkRadioButton(checkBoxChecked.value, {
                    onClick: (event: PointerEvent) => {
                        resolver.updateDynamicBoolean(options.value, !checkBoxChecked.value)
                        checkBoxChecked.value = !checkBoxChecked.value
                    },
                    text: checkBoxLabelStr
                } as CheckedButtonStyle)
                break;
            default:
                break;
        }
    }
}
