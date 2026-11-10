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

import {
    DynamicType,
    DynamicNumber,
    DynamicValue,
    DynamicTypeChecker,
    DynamicValueResolver,
    DynamicPrimitiveValue,
    DataBinding,
    FunctionCall,
} from "./types"

import {
    interpolateString,
} from "./strings"

export interface LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined
}

/** Get arg by name, falling back to positional index */
function getArg(args: Map<string, DynamicValue>, name: string, pos: int): DynamicValue | undefined {
    if (args.has(name)) return args.get(name)
    return args.get(pos.toString())
}

export class LogicalNotFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const arg = getArg(args, "value", 0)
        if (arg === undefined) return undefined
        let value = resolver.resolveDynamicValueNonMemo(arg, DynamicType.BooleanType)
        if (value === undefined) return undefined
        return !(value as boolean)
    }
}

export class LogicalAndFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const entries = args.entries()
        let result = true
        let count = 0
        for (const entry of entries) {
            count++
            let value = resolver.resolveDynamicValueNonMemo(entry[1], DynamicType.BooleanType)
            if (value === undefined) return undefined
            result = result && (value as boolean)
        }
        if (count < 2) return undefined
        return result
    }
}

export class LogicalOrFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const entries = args.entries()
        let result = false
        let count = 0
        for (const entry of entries) {
            count++
            let value = resolver.resolveDynamicValueNonMemo(entry[1], DynamicType.BooleanType)
            if (value === undefined) return undefined
            result = result || (value as boolean)
        }
        if (count < 2) return undefined
        return result
    }
}

export class FormatStringFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        // A2UI formatString passes the template under the "value" arg key
        // (e.g. {"call":"formatString","args":{"value":"Hello ${/name}!"}}).
        // Fall back to positional index 0 for callers that use that form.
        const arg = getArg(args, "value", 0)
        if (arg === undefined) return undefined
        let value = resolver.resolveDynamicValueNonMemo(arg, DynamicType.StringType)
        if (value === undefined) return undefined
        return interpolateString(resolver, value as string)
    }
}

// added for test purposes only
export class IncrementFunction implements LocalFunction {
    call(resolver: DynamicValueResolver, args: Map<string, DynamicValue>): DynamicPrimitiveValue | undefined {
        const arg = getArg(args, "value", 0)
        if (arg === undefined) return undefined
        if (!DynamicTypeChecker.isDataBinding(arg)) return undefined
        let value = resolver.resolveDynamicValueNonMemo(arg, DynamicType.NumberType)
        if (value === undefined) return undefined
        let current = value as number
        resolver.updateDynamicNumber(arg as DynamicNumber, current + 1)
        return undefined // void function
    }
}
