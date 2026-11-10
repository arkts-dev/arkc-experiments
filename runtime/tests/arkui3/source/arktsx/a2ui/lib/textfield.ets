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
    TextField as ArkTextField,
    rememberTextFieldState,
    UseComponentInfo,
    PASSWORD_TRANSFORM
} from "arktsx.ui"
import { currentDynamicValueResolver } from "./state"
import {
    a2uiIdProps,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DynamicValue,
    DataBinding,
    DynamicTypeChecker,
    UseA2UIStyle,
    Action,
    ActionParser,
    ServerAction,
} from "./types"

export enum TextFieldVariant {
    LongText,
    Numeric,
    ShortText,
    Obscured
}

/** Standalone enum parsing function */
export function parseTextFieldVariant(value: string): TextFieldVariant | undefined {
    switch (value.toLowerCase()) {
        case "longtext": return TextFieldVariant.LongText
        case "number": return TextFieldVariant.Numeric
        case "shorttext": return TextFieldVariant.ShortText
        case "obscured": return TextFieldVariant.Obscured
        default: return undefined
    }
}

export class TextFieldOptions extends CatalogComponentCommonOptions {
    /** Required: Label for the text field */
    label: DynamicString
    /** Optional: Current value of the text field */
    value: DynamicString = ""
    /** Optional: Type of text field */
    variant: TextFieldVariant = TextFieldVariant.ShortText
    /** Optional: Validation regular expression pattern */
    validationRegexp?: string
    /** Optional: Action to invoke on each keystroke (e.g. OnTextUpdate handler) */
    action: Action | undefined

    constructor() {
        super()
        this.label = "Enter text"
        this.action = undefined
    }

    constructor(id: string, label: DynamicString) {
        super(id)
        this.label = label
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): TextFieldOptions | undefined {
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

        const options = new TextFieldOptions(commonOptions.id, label)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional value field - DynamicString
        const valueElem = jsonElement.tryGetElement("value")
        if (valueElem !== undefined) {
            const value = DynamicParser.parseDynamicString(valueElem)
            if (value !== undefined) {
                options.value = value
            }
        }

        // Parse optional variant field
        const variantElem = jsonElement.tryGetElement("variant")
        if (variantElem !== undefined && variantElem.jsonType === jsonx.JsonType.JsonString) {
            options.variant = parseTextFieldVariant(variantElem.asString()) ?? TextFieldVariant.ShortText
        }

        // Parse optional validationRegexp field
        const validationRegexpElem = jsonElement.tryGetElement("validationRegexp")
        if (validationRegexpElem !== undefined && validationRegexpElem.jsonType === jsonx.JsonType.JsonString) {
            options.validationRegexp = validationRegexpElem.asString()
        }

        // Parse optional action field (OnTextUpdate handler)
        const actionElem = jsonElement.tryGetElement("action")
        if (actionElem !== undefined) {
            options.action = ActionParser.parseAction(actionElem)
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

@memo
export function TextField(options: TextFieldOptions): void {
    const resolver = currentDynamicValueResolver()
    const input = rememberTextFieldState(resolver.resolveDynamicString(options.value) ?? "")
    const placeholderText = resolver.resolveDynamicString(options.label) ?? ""
    const variant = options.variant

    UseA2UIStyle(options)
    ArkTextField(input, {
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        copyable: true,
        pasteable: true,
        oneline: variant != TextFieldVariant.LongText,
        blinkPeriod: 1000,
        textTransform: variant == TextFieldVariant.Obscured
            ? PASSWORD_TRANSFORM
            : undefined,
        onValueChanged: (newValue: string) => {
            resolver.updateDynamicString(options.value, newValue)
            // Fire OnTextUpdate action with the current text value.
            // Clone the ServerAction context and add `text` so the
            // server handler receives the typed value directly.
            if (options.action !== undefined) {
                const sa = options.action as ServerAction
                const ctx = new Map<string, DynamicValue>(sa.context)
                ctx.set("text", newValue)
                const action = new ServerAction(sa.name, ctx)
                action.invoke(resolver)
            }
        },
        placeholderText: placeholderText
    }) {
        // Stamp the jsonx id on the field's core node (runs inside its
        // NodeAttach builder) so contrast violations cite it.
        UseComponentInfo({ name: "TextField", properties: a2uiIdProps(options.id) })
    }
}