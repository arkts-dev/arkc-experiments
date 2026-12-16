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
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the License for the
 * specific language governing permissions and limitations under the License.
 */

import { DynamicType, DynamicValue, DynamicTypeChecker, DynamicValueResolver, DynamicPrimitiveValue, DataBinding, ServerAction, DynamicObjectValue } from "./types"
import { LocalFunction } from "./localFunctions"

function getArg(args: Map<string, DynamicValue>, name: string, pos: int): DynamicValue | undefined {
    if (args.has(name)) return args.get(name)
    return args.get(pos.toString())
}

function getStringArg(args: Map<string, DynamicValue>, name: string, pos: int): string | undefined {
    const arg = getArg(args, name, pos)
    if (arg === undefined) return undefined
    if (arg instanceof string) return arg
    return undefined
}

function sendAction(resolver: DynamicValueResolver, eventName: string, ctx: Map<string, DynamicValue>): void {
    const action = new ServerAction(eventName, ctx)
    resolver.invokeServerAction(action)
}

// ═══════════════════════════════════════════════════════════════
// setDataModel
// ═══════════════════════════════════════════════════════════════

/**
 * Helper function to recursively set data model values.
 * Handles nested objects and arrays by building paths like /rankings/rows/0/team
 */
function setDataModelValueRecursive(resolver: DynamicValueResolver, basePath: string, value: DynamicValue): void {
    // Handle DynamicObjectValue — recursively process each property
    if (DynamicTypeChecker.isObject(value)) {
        const obj = value as DynamicObjectValue
        const entries = obj.properties.entries()
        for (const entry of entries) {
            const key = entry[0]; const propVal = entry[1]
            const propPath = basePath + "/" + key
            setDataModelValueRecursive(resolver, propPath, propVal)
        }
        return
    }

    if (Array.isArray(value)) {
        // @SuppressWarnings("unchecked-cast")
        const arrayValue = value as DynamicValue[]
        // Empty arrays default to string array type
        if (arrayValue.length === 0) {
            resolver.updateDynamicValue(new DataBinding(basePath), [] as string[])
            return
        }

        // Check first element to determine array type
        const firstElement = arrayValue[0]
        if (DynamicTypeChecker.isObject(firstElement)) {
            // Array of objects — recursively process each element
            // @SuppressWarnings("unchecked-cast")
            const objArray = value as DynamicObjectValue[]
            for (let i = 0; i < objArray.length; i++) {
                const elementPath = basePath + "/" + i.toString()
                setDataModelValueRecursive(resolver, elementPath, objArray[i])
            }
            return
        }
    }

    // Handle primitive values directly (string, number, boolean, array)
    // These are already resolved literals from the parser
    if (DynamicTypeChecker.isPrimitiveType(value)) {
        // @SuppressWarnings("unchecked-cast")
        resolver.updateDynamicValue(new DataBinding(basePath), value as DynamicPrimitiveValue)
        return
    }

    // Handle unresolved values (DataBinding, FunctionCall, Expression)
    // Resolve them first, then set the resolved value
    let resolvedValue = resolver.resolveDynamicValueNonMemo(value, DynamicType.AnyType)
    if (resolvedValue !== undefined) {
        resolver.updateDynamicValue(new DataBinding(basePath), resolvedValue)
    }
}

export class SetDataModelFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const pathArg = getArg(args, "path", 0)
        const valueArg = getArg(args, "value", 1)

        if (pathArg === undefined || valueArg === undefined) return undefined

        let path = resolver.resolveDynamicValueNonMemo(pathArg, DynamicType.StringType) as string | undefined
        if (path === undefined) return undefined

        // Use recursive helper to handle nested objects and arrays
        setDataModelValueRecursive(resolver, path, valueArg)
        return undefined
    }
}

// ═══════════════════════════════════════════════════════════════
// Get*Value
// ═══════════════════════════════════════════════════════════════

export class GetRadioValueFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const group = getStringArg(args, "group", 0)
        if (group === undefined) return ""
        const val = resolver.resolveDynamicValueNonMemo(
            new DataBinding("/@component/radio/" + group), DynamicType.StringType)
        return (val instanceof string ? val : "")
    }
}

export class GetSelectValueFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const id = getStringArg(args, "componentId", 0)
        if (id === undefined) return ""
        const val = resolver.resolveDynamicValueNonMemo(
            new DataBinding("/@component/" + id + "/value"), DynamicType.StringType)
        return (val instanceof string ? val : "")
    }
}

export class GetToggleValueFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const id = getStringArg(args, "componentId", 0)
        if (id === undefined) return ""
        const val = resolver.resolveDynamicValueNonMemo(
            new DataBinding("/@component/" + id + "/isOn"), DynamicType.BooleanType)
        return (val === true) ? "true" : "false"
    }
}

export class GetCheckboxGroupValuesFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const group = getStringArg(args, "group", 0)
        if (group === undefined) return ([] as string[])
        const val = resolver.resolveDynamicValueNonMemo(
            new DataBinding("/@component/checkbox/" + group), DynamicType.StringListType)
        const list = DynamicTypeChecker.asStringArray(val as DynamicValue)
        return list !== undefined ? list : ([] as string[])
    }
}

// ═══════════════════════════════════════════════════════════════
// setAttributes — store overrides in DataModel
// ═══════════════════════════════════════════════════════════════

export class SetAttributesFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const idArg = getStringArg(args, "componentId", 0)
        const valueArg = getArg(args, "value", 1)
        if (idArg !== undefined && valueArg !== undefined) {
            const path = "/@attrs/" + idArg
            // Use recursive helper to handle nested objects and arrays
            setDataModelValueRecursive(resolver, path, valueArg)
        }
        return undefined
    }
}

// ═══════════════════════════════════════════════════════════════
// navigate — emit ServerAction "navigate" with url
// ═══════════════════════════════════════════════════════════════

export class NavigateFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const urlArg = getStringArg(args, "url", 0)
        if (urlArg !== undefined && urlArg.length > 0) {
            const ctx = new Map<string, DynamicValue>()
            ctx.set("url", urlArg)
            sendAction(resolver, "navigate", ctx)
        }
        return undefined
    }
}

// ═══════════════════════════════════════════════════════════════
// scrollTo — log (needs render tree refs)
// ═══════════════════════════════════════════════════════════════

export class ScrollToFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const idArg = getStringArg(args, "componentId", 0)
        if (idArg !== undefined) {
            resolver.updateDynamicString(new DataBinding("/@scroll/target"), idArg)
        }
        return undefined
    }
}

// ═══════════════════════════════════════════════════════════════
// sendToAssistant — emit ServerAction "sendToAssistant" to agent
// ═══════════════════════════════════════════════════════════════

export class SendToAssistantFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const msgArg = getStringArg(args, "message", 0)
        if (msgArg !== undefined && msgArg.length > 0) {
            const ctx = new Map<string, DynamicValue>()
            ctx.set("message", msgArg)
            sendAction(resolver, "sendToAssistant", ctx)
        }
        return undefined
    }
}

// ═══════════════════════════════════════════════════════════════
// required / length
// openUrl — logging stub (needs platform URL opener)

export class OpenUrlFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const urlArg = getStringArg(args, "url", 0)
        if (urlArg !== undefined) {
            console.log("[A2UI openUrl] url=" + urlArg + " — needs platform URL opener")
        }
        return undefined
    }
}

// ═══════════════════════════════════════════════════════════════

export class RequiredFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const arg = getArg(args, "value", 0)
        if (arg === undefined) return false
        if (arg instanceof string) return arg.length > 0
        if (arg instanceof number) return true
        if (arg instanceof boolean) return true
        const r = resolver.resolveDynamicValueNonMemo(arg, DynamicType.StringType)
        if (r instanceof string) return r.length > 0
        return true
    }
}

export class LengthFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const arg = getArg(args, "value", 0)
        if (arg === undefined) return 0.0
        // If arg is already a number (e.g., array length), return it directly
        if (arg instanceof number) return arg
        if (arg instanceof string) return arg.length.toDouble()
        const r = resolver.resolveDynamicValueNonMemo(arg, DynamicType.StringType)
        if (r instanceof string) return r.length.toDouble()
        // If resolved to a number, return it
        if (r instanceof number) return r
        return 0.0
    }
}
