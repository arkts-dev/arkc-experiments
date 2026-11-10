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

import { DynamicParser, DynamicString, DynamicType, DynamicValue, DynamicValueResolver, DynamicPrimitiveValue, Expression, FunctionCall } from "../types"
import { SurfaceState } from "../state"
import { memo } from 'arkui.incremental.runtime.annotations'
import { Color, Container, ImageByPathSVG, UseStyle, Indents, SizePolicy, ImageFit } from "arktsx.ui"
import { applyStylesFromJson } from "../styles/styleApplier"
import { StyleProperties, PerSideLengths, parseStyles } from "../styles/styleParser"

const HEX_COLOR_PATTERN = new RegExp(`#([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})?`)

/**
 * Parse a hex color string into a Color object using per-component parsing.
 * Supports #RRGGBB (6 hex digits) and #AARRGGBB (8 hex digits) formats.
 * Uses regex to capture each component separately to avoid integer overflow issues.
 */
export function parseHexColor(colorStr: string): Color | undefined {
    const hex = colorStr.trim()
    if (!hex.startsWith("#")) return undefined

    const match = HEX_COLOR_PATTERN.exec(hex)
    if (match === null) return undefined

    // The regex captures differently for 6-digit vs 8-digit formats:
    // #RRGGBB:      match[1]=RR, [2]=GG, [3]=BB, [4]=undefined
    // #AARRGGBB:    match[1]=AA, [2]=RR, [3]=GG, [4]=BB
    let a: int, r: int, g: int, b: int
    if (match[4] !== undefined) {
        // #AARRGGBB format
        a = Number.parseInt(match[1]!, 16).toInt()
        r = Number.parseInt(match[2]!, 16).toInt()
        g = Number.parseInt(match[3]!, 16).toInt()
        b = Number.parseInt(match[4]!, 16).toInt()
    } else {
        // #RRGGBB format
        a = 0xFF
        r = Number.parseInt(match[1]!, 16).toInt()
        g = Number.parseInt(match[2]!, 16).toInt()
        b = Number.parseInt(match[3]!, 16).toInt()
    }

    // Combine components: AABBGGRR
    return Color.rgba(r, g, b, a)
}

export class EventHandler {
    call: string
    asVar: string = ""
    condition: string = ""
    argPath?: DynamicValue
    argValue?: DynamicValue
    /** Full args map for dispatching to local functions (e.g. setAttributes). */
    args: Map<string, DynamicValue> = new Map<string, DynamicValue>()
    constructor(call: string) { this.call = call }
}

/**
 * Event context with $context.* variables injected at runtime.
 * Passed through the wire() method to populate $context.componentId
 * and $context.eventData.* for condition evaluation.
 */
export interface EventContext {
    componentId: string
    eventData?: Map<string, DynamicPrimitiveValue>
}

export class EventHandlerChain {
    handlers: EventHandler[] = []
    constructor(handlers: EventHandler[]) { this.handlers = handlers }

    wire(resolver: DynamicValueResolver, state: SurfaceState, context?: EventContext): () => void {
        const handlers = this.handlers
        return () => {
            // Create a new local variables context for this event chain execution
            const localVarsMap = new Map<string, DynamicPrimitiveValue>()
            state.setLocalVariables(localVarsMap)

            for (let i = 0; i < handlers.length; i++) {
                const h = handlers[i]
                if (h.condition.length > 0 && !evalConditionNonMemo(h.condition, resolver, context)) continue
                if (h.call === "break") break

                // Dispatch calls like setAttributes via the local-function
                // mechanism registered on the SurfaceState.
                const fc = new FunctionCall(h.call, h.args, undefined)

                // Execute the function call and capture result for `as` binding
                const result = state.callLocalFunction(fc, DynamicType.AnyType)

                // If `as` is specified, store the result in local variables
                if (h.asVar.length > 0 && result !== undefined) {
                    localVarsMap.set(h.asVar, result)
                }
            }

            state.clearLocalVariables()
        }
    }

    static parse(jsonElement: jsonx.JsonElement): EventHandlerChain | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonArray) return undefined
        const arr = jsonElement.asArray()
        const handlers: EventHandler[] = []
        for (let i = 0; i < arr.length; i++) {
            const h = parseEventHandler(arr[i])
            if (h !== undefined) handlers.push(h)
        }
        if (handlers.length === 0) return undefined
        return new EventHandlerChain(handlers)
    }
}

export function parseEventHandler(jsonElement: jsonx.JsonElement): EventHandler | undefined {
    if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
    const callElem = jsonElement.tryGetElement("call")
    if (callElem === undefined || callElem.jsonType !== jsonx.JsonType.JsonString) return undefined
    const handler = new EventHandler(callElem.asString())
    const asElem = jsonElement.tryGetElement("as")
    if (asElem !== undefined && asElem.jsonType === jsonx.JsonType.JsonString) handler.asVar = asElem.asString()
    const condElem = jsonElement.tryGetElement("condition")
    if (condElem !== undefined && condElem.jsonType === jsonx.JsonType.JsonString) handler.condition = condElem.asString()
    const argsElem = jsonElement.tryGetElement("args")
    if (argsElem !== undefined && argsElem.jsonType === jsonx.JsonType.JsonObject) {
        // Capture path/value for setDataModel compatibility
        const pathElem = argsElem.tryGetElement("path")
        if (pathElem !== undefined) {
            const parsed = DynamicParser.parseDynamicValue(pathElem)
            if (parsed !== undefined) handler.argPath = parsed
        }
        const valueElem = argsElem.tryGetElement("value")
        if (valueElem !== undefined) {
            const parsed = DynamicParser.parseDynamicValue(valueElem)
            if (parsed !== undefined) handler.argValue = parsed
        }
        // Capture ALL args for local-function dispatch (e.g. setAttributes
        // needs componentId + value). Skip entries that fail to parse rather
        // than discarding the entire handler.
        for (const entry of argsElem) {
            const key = entry[0]
            const valElem = entry[1]
            const parsed = DynamicParser.parseDynamicValue(valElem)
            if (parsed !== undefined) {
                handler.args.set(key, parsed)
            }
        }
    }
    return handler
}

export function parseStylesField(jsonElement: jsonx.JsonElement): jsonx.JsonElement | undefined {
    const stylesElem = jsonElement.tryGetElement("styles")
    if (stylesElem !== undefined && stylesElem.jsonType === jsonx.JsonType.JsonObject) return stylesElem
    return undefined
}

export function parseEventHandlers(jsonElement: jsonx.JsonElement, key: string): EventHandlerChain | undefined {
    const elem = jsonElement.tryGetElement(key)
    if (elem === undefined) return undefined
    return EventHandlerChain.parse(elem)
}

export function parseContentText(jsonElement: jsonx.JsonElement): DynamicString | undefined {
    const contentElem = jsonElement.tryGetElement("content")
    if (contentElem !== undefined) return DynamicParser.parseDynamicString(contentElem)
    const textElem = jsonElement.tryGetElement("text")
    if (textElem !== undefined) return DynamicParser.parseDynamicString(textElem)
    return undefined
}

export function parseSrcUrl(jsonElement: jsonx.JsonElement): DynamicString | undefined {
    const srcElem = jsonElement.tryGetElement("src")
    if (srcElem !== undefined) return DynamicParser.parseDynamicString(srcElem)
    const urlElem = jsonElement.tryGetElement("url")
    if (urlElem !== undefined) return DynamicParser.parseDynamicString(urlElem)
    return undefined
}

// ─── Non-memo helpers ─────────────────────────────────────────

/**
 * Evaluate a condition expression with optional $context.* variable injection.
 * Before parsing, replaces $context.* references with their runtime values.
 */
function evalConditionNonMemo(condition: string, resolver: DynamicValueResolver, context?: EventContext): boolean {
    const trimmed = condition.trim()
    if (trimmed === "{{ false }}" || trimmed === "{{false}}") return false
    if (trimmed === "{{ true }}" || trimmed === "{{true}}") return true

    // Inject $context.* variables into the expression if present
    let processed = condition
    if (context !== undefined) {
        processed = injectContextVars(processed, context)
    }

    const expr = Expression.parse(processed)
    if (expr === undefined) return false
    const result = resolver.resolveDynamicValueNonMemo(expr, DynamicType.BooleanType)
    return result === true
}

/**
 * Replace $context.* references in an expression string with their runtime values.
 * Handles:
 *   $context.componentId → "the-component-id"
 *   $context.eventData.value → "the-value"
 *   $context.eventData.x → 123
 *   $context.eventData.y → 456
 */
function injectContextVars(expr: string, context: EventContext): string {
    let result = expr
    // $context.componentId — escape single quotes to prevent expression injection
    const escapedCid = context.componentId.split("'").join("\\'")
    const cidStr = "'" + escapedCid + "'"
    result = result.split("$context.componentId").join(cidStr)

    // $context.eventData.*
    const ed = context.eventData
    if (ed !== undefined) {
        const keyArr = Array.from(ed.keys())
        for (let i = 0; i < keyArr.length; i++) {
            const key = keyArr[i]
            const val = ed.get(key)
            if (val !== undefined) {
                if (typeof val === "string") {
                    // Escape single quotes in string values to prevent expression injection
                    const escapedVal = (val as string).split("'").join("\\'")
                    result = result.split("$context.eventData." + key).join("'" + escapedVal + "'")
                } else if (typeof val === "number") {
                    result = result.split("$context.eventData." + key).join(val.toString())
                } else if (typeof val === "boolean") {
                    result = result.split("$context.eventData." + key).join(val ? "true" : "false")
                }
            }
        }
    }
    return result
}

/**
 * Parse a hex color string from a JSON styles object property.
 * Supports #RRGGBB and #RRGGBBAA / #AARRGGBB formats.
 * Delegates to parseHexColor for the actual parsing.
 */
export function getHexColor(obj: jsonx.JsonElement, key: string): Color | undefined {
    const e = obj.tryGetElement(key)
    if (e === undefined || e.jsonType !== jsonx.JsonType.JsonString) return undefined
    return parseHexColor(e.asString())
}

/**
 * Convert margin value to padding Indents.
 * Margin is translated to padding because ArkUI doesn't support margin the same way.
 */
function marginToPadding(m: PerSideLengths | number): Indents {
    if (typeof m === "number") {
        const val = m as number
        return Indents.dp(val, val, val, val)
    }
    const sides = m as PerSideLengths
    return Indents.dp(sides.left, sides.top, sides.right, sides.bottom)
}

/** Map backgroundImageSizeWithStyle ("cover"/"contain"/"fill"/"auto"/...) to ImageFit. */
function mapBackgroundImageFit(sizeStyle: string | undefined): ImageFit {
    if (sizeStyle === undefined) return ImageFit.Cover
    switch (sizeStyle.toLowerCase().trim()) {
        case "cover": return ImageFit.Cover
        case "contain": return ImageFit.Contain
        case "fill":
        case "stretch": return ImageFit.Fill
        case "auto":
        case "none": return ImageFit.None
        case "scaledown": return ImageFit.ScaleDown
        default: return ImageFit.Cover
    }
}

/**
 * Utility wrapper for extended catalog components that handles special style properties:
 * - margin: Translated to padding on a wrapper Container
 * - backgroundImage: Creates a Container with Image as background layer
 *
 * @param styles - The styles JSON element (may be undefined)
 * @param renderContent - Function that renders the actual component content
 * @param parsedProps - Pre-parsed StyleProperties for `styles`, when the caller
 *   already parsed them (e.g. to apply them in the content). Avoids the second
 *   parseStyles walk on the same JSON.
 */
@memo
export function ExtendedRegistryComponent(
    styles: jsonx.JsonElement | undefined,
    @memo renderContent: () => void,
    parsedProps?: StyleProperties,
): void {
    // Parse styles to extract margin and backgroundImage
    const props = parsedProps !== undefined ? parsedProps : (styles !== undefined ? parseStyles(styles) : undefined)
    const margin = props?.margin
    const backgroundImage = props?.backgroundImage

    // No special handling needed - render directly
    if (margin === undefined && backgroundImage === undefined) {
        renderContent()
        return
    }

    // Has backgroundImage - create Container with Image as background
    if (backgroundImage !== undefined) {
        // Outer Container handles margin (as padding) if present
        const outerPadding = margin !== undefined ? marginToPadding(margin) : Indents.Zero
        const fit = mapBackgroundImageFit(props?.backgroundImageSizeWithStyle)

        Container({}) {
            // Apply margin as padding to outer container
            if (margin !== undefined) {
                UseStyle({ padding: outerPadding })
            }

            // Inner Container stacks background image and content
            Container({}) {
                // Background image layer (fills the container)
                ImageByPathSVG(backgroundImage, { widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched, imageFit: fit }) {}

                // Content layer (rendered on top of background)
                renderContent()
            }
        }
        return
    }

    // Has margin but no backgroundImage - wrap with Container for padding
    Container({ sizePolicy: SizePolicy.Wrapped}) {
        UseStyle({ padding: marginToPadding(margin as PerSideLengths | number) })
        renderContent()
    }
}

