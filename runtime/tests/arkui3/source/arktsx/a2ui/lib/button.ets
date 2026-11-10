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
import { contextLocalScope } from "arkui.incremental.runtime"
import {
    Component,
    UseStyle,
    ThemeStyle,
    AmbientTheme,
    Text as ArkText,
    SizePolicy,
    Button as ArkButton,
    ButtonStyle,
    Container,
    UseComponentInfo,
    appendDefinedStyle,
    Color,
    ButtonCornersType,
} from "arktsx.ui"
import {
    a2uiIdProps,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DynamicNumber,
    DynamicValueResolver,
    DataBinding,
    Action,
    ActionParser,
    ServerAction,
    LocalAction,
    UseA2UIStyle
} from "./types"
import { PointerEvent } from 'arktsx.graphics'
import { currentDynamicValueResolver } from "./state"

/*
The button variants this scheme can express.

Four of Material's five, named here as Material names them, plus the borderless
box this codebase already had. `Elevated` is deliberately absent: an elevated
button is defined by its shadow, and nothing in this scheme varies elevation
between components, so a fifth name would be a lie.

- `Filled` (`Primary`) — the accent fill with its own ink. The highest emphasis,
  and the one a surface should have at most one of.
- `Tonal` — a container fill with its own ink. The mid emphasis, for the second
  and third actions on a surface.
- `Outlined` — no fill, a hairline border, the label in the accent.
- `Text` (`Default`) — no fill, no border, the label in the accent. The lowest.
*/
export enum ButtonVariant {
    Primary,
    Borderless, // TODO: currently it is just clickable container. Refactor!
    Default,
    Tonal,
    Outlined,
}

/** Standalone enum parsing function. Accepts both the Material names and the older ones. */
export function parseButtonVariant(value: string): ButtonVariant | undefined {
    switch (value.toLowerCase()) {
        case "primary": return ButtonVariant.Primary
        case "filled": return ButtonVariant.Primary
        case "borderless": return ButtonVariant.Borderless
        case "default": return ButtonVariant.Default
        case "text": return ButtonVariant.Default
        case "tonal": return ButtonVariant.Tonal
        case "outlined": return ButtonVariant.Outlined
        default: return ButtonVariant.Default
    }
}

export function parseFromButtonVariant(value: ButtonVariant): string {
    switch (value) {
        case ButtonVariant.Primary: return "primary"
        case ButtonVariant.Borderless: return "borderless"
        case ButtonVariant.Default: return "default"
        case ButtonVariant.Tonal: return "tonal"
        case ButtonVariant.Outlined: return "outlined"
        default: return "default"
    }
}

export class ButtonOptions extends CatalogComponentCommonOptions {
    /** Optional: Action (server-side event or local function call) */
    action: Action | undefined
    /** Optional: Visual variant of the button */
    variant?: ButtonVariant
    /** Optional: Width in pixels (DynamicNumber) */
    width?: DynamicNumber
    /** Optional: Fallback text/label shown inside the button when no child content is provided */
    label?: DynamicString
    /** Optional: Background color override (e.g. "#FF6B6B") */
    backgroundColor?: DynamicString
    /**
     * Optional: corner rounding. [ButtonCornersType.Full] is a percentage of the
     * shorter side, so a button that has grown into a large cell becomes a
     * stadium; [ButtonCornersType.Rounded] is the theme's fixed radius and stays
     * put at any size. Unset keeps the themed default.
     */
    corners?: ButtonCornersType
    /**
     * Optional: take the whole box offered instead of sizing to the label.
     * A button in a grid cell *is* the cell, so it fills it; a button in flowing
     * content sizes to its label. Default false.
     */
    fill?: boolean

    // Note: child handled via content lambda, not in options
    constructor() {
        super()
        this.action = undefined
    }

    constructor(id: string, action: Action) {
        super(id)
        this.action = action
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): ButtonOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }


        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Parse optional action field — a button without an action is valid (it
        // just won't fire events). A MALFORMED action (present but fails to parse)
        // is still rejected.
        const actionElem = jsonElement.tryGetElement("action")
        let action: Action | undefined = undefined
        if (actionElem !== undefined) {
            action = ActionParser.parseAction(actionElem)
            if (action === undefined) {
                return undefined
            }
        }

        const options = new ButtonOptions()
        options.id = commonOptions.id
        options.action = action
        if (action instanceof ServerAction) {
            action.sourceComponentId = options.id
        }
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional variant field
        const variantElem = jsonElement.tryGetElement("variant")
        if (variantElem !== undefined && variantElem.jsonType === jsonx.JsonType.JsonString) {
            options.variant = parseButtonVariant(variantElem.asString())
        }

        // Parse optional width field - DynamicNumber
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined) {
            const width = DynamicParser.parseDynamicNumber(widthElem)
            if (width !== undefined) {
                options.width = width
            }
        }

        // Parse optional label/text — used as fallback content when no child
        // component is attached (the extended catalog uses "label", but many
        // case files use "text" on a standard-catalog Button).
        const labelElem = jsonElement.tryGetElement("label")
        if (labelElem !== undefined) {
            options.label = DynamicParser.parseDynamicString(labelElem)
        }
        if (options.label === undefined) {
            const textElem = jsonElement.tryGetElement("text")
            if (textElem !== undefined) {
                options.label = DynamicParser.parseDynamicString(textElem)
            }
        }

        // Parse optional backgroundColor
        const bgElem = jsonElement.tryGetElement("backgroundColor")
        if (bgElem !== undefined && bgElem.jsonType === jsonx.JsonType.JsonString) {
            options.backgroundColor = DynamicParser.parseDynamicString(bgElem)
        }

        // Extra fields are ignored as per A2UI schema
        return options
        const fill = jsonElement.tryGetElement("fill")
        if (fill !== undefined) {
            // Booleans arrive as one of two element types, not a single "boolean".
            if (fill.jsonType === jsonx.JsonType.JsonTrue || fill.jsonType === jsonx.JsonType.JsonFalse) {
                options.fill = fill.asBoolean()
            }
        }
    }
}

function copyButtonProps(target: ButtonStyle, source: ButtonStyle): void {
    if (source.buttonView !== undefined) target.buttonView = source.buttonView
    if (source.buttonShape !== undefined) target.buttonShape = source.buttonShape
    if (source.buttonCorners !== undefined) target.buttonCorners = source.buttonCorners
    if (source.buttonSize !== undefined) target.buttonSize = source.buttonSize
    if (source.text !== undefined) target.text = source.text
    if (source.textStyle !== undefined) target.textStyle = source.textStyle
    if (source.disabled !== undefined) target.disabled = source.disabled
}

/**
 * Create button style with respect to current button variant value and
 * default button style based on current scope theme.
 *
 * @param variant - user input ButtonVariant value. Default - ButtonVariant.Default
 * @param style - additional styling (e.g. events, size policy)
 * @returns button style
 */
@memo
function withButtonStyle(
    variant: ButtonVariant = ButtonVariant.Default,
    style: ButtonStyle = {}
): ButtonStyle {
    const result: ButtonStyle = {}
    const variantStr = parseFromButtonVariant(variant)
    let themed: ButtonStyle
    try {
        themed = ThemeStyle("Button", variantStr) as ButtonStyle
    } catch (e) {
        themed = {} as ButtonStyle
    }
    // appendDefinedStyle copies generic Style fields (color, foreground, stroke, corners, etc.)
    appendDefinedStyle(result, themed)
    // copyButtonProps copies Button-specific fields that appendDefinedStyle doesn't know about
    copyButtonProps(result, themed)
    // User-provided style overrides themed generics on top (sizePolicy, onClick, etc.)
    appendDefinedStyle(result, style)
    // ...and its button-specific fields have to be copied the same way. Without
    // this line the caller's `buttonCorners` was dropped on the floor and the
    // button fell back to the themed `Full` — a percentage radius, which is a
    // pill on a small button and a stadium on a cell-filling one.
    copyButtonProps(result, style)
    return result
}

@memo
export function Button(
    options: ButtonOptions,
    @memo
    content?: () => void
): void {
    let resolver = currentDynamicValueResolver()
    let variant = options.variant ?? ButtonVariant.Default

    // Resolve optional width
    let widthSpec: string | undefined = undefined
    if (options.width !== undefined) {
        const width = resolver.resolveDynamicNumber(options.width!)
        if (width !== undefined && width > 0) {
            widthSpec = width.toString()
        }
    }

    if (variant === ButtonVariant.Borderless) {
        // TODO: currently it is just clickable container. Refactor this button!
        Container(
            withButtonStyle(variant, {
                sizePolicy: SizePolicy.Wrapped,
                onClick: (event: PointerEvent) => {
                    options.action?.invoke(resolver);
                }
            })
        ) {
            UseA2UIStyle(options)
            // jsonx id on the button's own box (spacing/alignment geometry)
            UseComponentInfo({ name: "Button", properties: a2uiIdProps(options.id) })
            ButtonLabel(options, resolver)
            content?.()
        }
    } else {
        ArkButton(
            withButtonStyle(variant, {
                buttonCorners: options.corners,
                heightPolicy: options.fill === true ? SizePolicy.Stretched : SizePolicy.Wrapped,
                widthPolicy: options.fill === true ? SizePolicy.Stretched : SizePolicy.Wrapped,
                onClick: (event: PointerEvent) => {
                    options.action?.invoke(resolver);
                }
            })
        ) {
            UseA2UIStyle(options)
            // jsonx id on the button's own box (spacing/alignment geometry)
            UseComponentInfo({ name: "Button", properties: a2uiIdProps(options.id) })
            // Apply explicit backgroundColor if provided
            if (options.backgroundColor !== undefined) {
                const bgColorStr = resolver.resolveDynamicString(options.backgroundColor!)
                if (bgColorStr !== undefined) {
                    const bgColor = Color.parseSafely(bgColorStr)
                    if (bgColor !== undefined) {
                        UseStyle({ backgroundColor: bgColor })
                    }
                }
            }
            contextLocalScope<string>("arktsx.a2ui.componentScope", "button") {
                // Get foreground color from themed button style
                const themedBtn = ThemeStyle("Button", parseFromButtonVariant(variant))
                const fg = themedBtn.foreground ?? AmbientTheme().colors.foreground.button
                // Children are not responsive to foreground changes, considering context local as a workaround
                // TODO fix foreground behavior
                contextLocalScope<Color>("arktsx.a2ui.componentScopeForeground", fg) {
                    ButtonLabel(options, resolver)
                    content?.()
                }
            }
        }
    }

}

/**
 * Renders the optional label/text as fallback content when the button has no
 * child component. If options.label is undefined, this is a no-op.
 */
@memo
function ButtonLabel(options: ButtonOptions, resolver: DynamicValueResolver): void {
    if (options.label !== undefined) {
        const labelText: string = resolver.resolveDynamicString(options.label!) ?? ""
        if (labelText.length > 0) {
            // Stamp the button's jsonx id on the label text node so contrast
            // violations cite the id the generator knows.
            ArkText(labelText) {
                UseComponentInfo({ name: "Text", properties: a2uiIdProps(options.id) })
            }
        }
    }
}
