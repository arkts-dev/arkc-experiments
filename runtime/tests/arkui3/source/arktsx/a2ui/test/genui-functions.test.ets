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
 * specific language governing permissions and limitations under the License.
 */
import { Assert } from "@koalaui/harness"
import { LogicalNotFunction, LogicalAndFunction, LogicalOrFunction, FormatStringFunction } from "../lib/localFunctions"
import { DynamicValue, DataBinding, DynamicPrimitiveValue, DynamicType } from "../lib/types"
import { MockResolver } from "../lib/types"
import { Parser as ExprParser } from "../lib/expression/parser"
import { Evaluator, EvalResult, VariableResolver, Value } from "../lib/expression/evaluator"
import { RequiredFunction, LengthFunction, SetDataModelFunction } from "../lib/extensionFunctions"

class TestResolver extends MockResolver {
    resolveDynamicValueNonMemo(value: DynamicValue, type: DynamicType): DynamicPrimitiveValue | undefined {
        if (value instanceof DataBinding) {
            const b = value as DataBinding
            if (b.path === "/user/name") return "Alice"
            if (b.path === "/isActive") return true
        }
        if (typeof value === "string") return value as string
        if (typeof value === "number") return value as number
        if (typeof value === "boolean") return value as boolean
        return undefined
    }
}

class CaptureResolver extends MockResolver {
    capturedPath: string = ""
    capturedValue: string = ""

    updateDynamicString(value: DynamicValue, newValue: string): void {
        if (value instanceof DataBinding) {
            this.capturedPath = (value as DataBinding).path
        } else {
            this.capturedPath = value as string
        }
        this.capturedValue = newValue
    }
}

class TestDataResolver implements VariableResolver {
    resolveVariable(name: string): Value | undefined { return undefined }
    resolveJsonPointer(path: string): Value | undefined {
        const parts = path.split("/")
        if (parts.length >= 3 && parts[1] === "user") {
            const idx = parseInt(parts[2]).toInt()
            const names = ["Alice", "Bob", "Charlie"]
            if (idx >= 0 && idx < names.length) return Value.str(names[idx])
        }
        return undefined
    }
    callFunction(name: string, args: Value[]): EvalResult { return EvalResult.fail("unknown") }
}

// ───── and (GenUI static_logic.json) ────────────────────────

export function testAndLogic(): void {
    const r = new TestResolver()
    let args: Map<string, DynamicValue>
    let result: DynamicPrimitiveValue | undefined

    args = new Map<string, DynamicValue>(); args.set("a", true as DynamicValue); args.set("b", true as DynamicValue)
    result = new LogicalAndFunction().call(r, args)
    if (result !== true) throw new Error("and(true,true)")

    args = new Map<string, DynamicValue>(); args.set("a", true as DynamicValue); args.set("b", false as DynamicValue)
    result = new LogicalAndFunction().call(r, args)
    if (result !== false) throw new Error("and(true,false)")

    args = new Map<string, DynamicValue>(); args.set("a", false as DynamicValue); args.set("b", false as DynamicValue)
    result = new LogicalAndFunction().call(r, args)
    if (result !== false) throw new Error("and(false,false)")

    args = new Map<string, DynamicValue>(); args.set("a", true as DynamicValue)
    result = new LogicalAndFunction().call(r, args)
    if (result !== undefined) throw new Error("and(single) should be undefined")

    args = new Map<string, DynamicValue>()
    args.set("x", new DataBinding("/isActive"))
    args.set("y", new DataBinding("/isActive"))
    result = new LogicalAndFunction().call(r, args)
    if (result !== true) throw new Error("and(DataBinding)")

    console.log("[TEST] GenUI: and passed")
}

export function testOrLogic(): void {
    const r = new TestResolver()
    let args: Map<string, DynamicValue>
    let result: DynamicPrimitiveValue | undefined

    args = new Map<string, DynamicValue>(); args.set("a", false as DynamicValue); args.set("b", true as DynamicValue)
    result = new LogicalOrFunction().call(r, args)
    if (result !== true) throw new Error("or(false,true)")

    args = new Map<string, DynamicValue>(); args.set("a", false as DynamicValue); args.set("b", false as DynamicValue)
    result = new LogicalOrFunction().call(r, args)
    if (result !== false) throw new Error("or(false,false)")

    args = new Map<string, DynamicValue>(); args.set("a", true as DynamicValue); args.set("b", true as DynamicValue)
    result = new LogicalOrFunction().call(r, args)
    if (result !== true) throw new Error("or(true,true)")

    args = new Map<string, DynamicValue>(); args.set("a", true as DynamicValue)
    result = new LogicalOrFunction().call(r, args)
    if (result !== undefined) throw new Error("or(single) should be undefined")

    console.log("[TEST] GenUI: or passed")
}

export function testNotLogic(): void {
    const r = new TestResolver()
    let args: Map<string, DynamicValue>
    let result: DynamicPrimitiveValue | undefined

    args = new Map<string, DynamicValue>(); args.set("value", true as DynamicValue)
    result = new LogicalNotFunction().call(r, args)
    if (result !== false) throw new Error("not(true)")

    args = new Map<string, DynamicValue>(); args.set("value", false as DynamicValue)
    result = new LogicalNotFunction().call(r, args)
    if (result !== true) throw new Error("not(false)")

    console.log("[TEST] GenUI: not passed")
}

export function testFormatString(): void {
    const r = new TestResolver()
    let args: Map<string, DynamicValue>
    let result: DynamicPrimitiveValue | undefined

    args = new Map<string, DynamicValue>(); args.set("value", "Hello" as DynamicValue)
    result = new FormatStringFunction().call(r, args)
    if (result !== "Hello") throw new Error("formatString failed")

    args = new Map<string, DynamicValue>(); args.set("value", "" as DynamicValue)
    result = new FormatStringFunction().call(r, args)
    if (result !== "") throw new Error("formatString empty")

    args = new Map<string, DynamicValue>(); args.set("value", new DataBinding("/user/name"))
    result = new FormatStringFunction().call(r, args)
    if (result !== "Alice") throw new Error("formatString path")

    console.log("[TEST] GenUI: formatString passed")
}

// ───── required (GenUI static_validation_required.json) ─────

export function testRequired(): void {
    const r = new TestResolver()
    let args: Map<string, DynamicValue>
    let result: DynamicPrimitiveValue | undefined

    args = new Map<string, DynamicValue>(); args.set("value", "hello" as DynamicValue)
    result = new RequiredFunction().call(r, args)
    if (result !== true) throw new Error("required('hello')")

    args = new Map<string, DynamicValue>(); args.set("value", "" as DynamicValue)
    result = new RequiredFunction().call(r, args)
    if (result !== false) throw new Error("required('')")

    args = new Map<string, DynamicValue>(); args.set("value", 42 as DynamicValue)
    result = new RequiredFunction().call(r, args)
    if (result !== true) throw new Error("required(42)")

    args = new Map<string, DynamicValue>(); args.set("value", new DataBinding("/user/name"))
    result = new RequiredFunction().call(r, args)
    if (result !== true) throw new Error("required(DataBinding)")

    args = new Map<string, DynamicValue>()
    result = new RequiredFunction().call(r, args)
    if (result !== false) throw new Error("required(no args)")

    console.log("[TEST] GenUI: required passed")
}

export function testLength(): void {
    const r = new TestResolver()
    let args: Map<string, DynamicValue>
    let result: DynamicPrimitiveValue | undefined

    args = new Map<string, DynamicValue>(); args.set("value", "hello" as DynamicValue)
    result = new LengthFunction().call(r, args)
    if (result as number !== 5) throw new Error("length('hello')")

    args = new Map<string, DynamicValue>(); args.set("value", "" as DynamicValue)
    result = new LengthFunction().call(r, args)
    if (result as number !== 0) throw new Error("length('')")

    args = new Map<string, DynamicValue>(); args.set("value", new DataBinding("/user/name"))
    result = new LengthFunction().call(r, args)
    if (result as number !== 5) throw new Error("length(DataBinding)")

    args = new Map<string, DynamicValue>()
    result = new LengthFunction().call(r, args)
    if (result as number !== 0) throw new Error("length(no args)")

    console.log("[TEST] GenUI: length passed")
}

export function testSetDataModel(): void {
    let args: Map<string, DynamicValue>
    const cr = new CaptureResolver()

    args = new Map<string, DynamicValue>()
    args.set("path", "/name" as DynamicValue)
    args.set("value", "Alice" as DynamicValue)
    new SetDataModelFunction().call(cr, args)
    if (cr.capturedPath !== "/name") throw new Error("setDataModel path")
    if (cr.capturedValue !== "Alice") throw new Error("setDataModel value")

    console.log("[TEST] GenUI: setDataModel passed")
}

// ───── Expression array indexing (GenUI e2e_data_model_valid) ──

export function testExpressionIndexing(): void {
    const p = new ExprParser()
    const r = new TestDataResolver()

    let ast = p.parse("$__dataModel.user[0]")
    Assert.isDefined(ast)
    let result = new Evaluator(r).evaluate(ast!)
    Assert.isTrue(result.success)
    if (result.value!.value as string !== "Alice") throw new Error("user[0]")

    ast = p.parse("$__dataModel.user[1]")
    Assert.isDefined(ast)
    result = new Evaluator(r).evaluate(ast!)
    Assert.isTrue(result.success)
    if (result.value!.value as string !== "Bob") throw new Error("user[1]")

    ast = p.parse("$__dataModel.user[999]")
    Assert.isDefined(ast)
    result = new Evaluator(r).evaluate(ast!)
    Assert.isFalse(result.success)

    ast = p.parse("'X = ' + $__dataModel.user[0]")
    Assert.isDefined(ast)
    result = new Evaluator(r).evaluate(ast!)
    Assert.isTrue(result.success)

    ast = p.parse("$__dataModel.user[0].name")
    Assert.isDefined(ast)
    console.log("[TEST] GenUI: user[0].name parsed OK")

    console.log("[TEST] GenUI: data model indexing passed")
}

export function main(): void {
    testAndLogic()
    testOrLogic()
    testNotLogic()
    testFormatString()
    testRequired()
    testLength()
    testSetDataModel()
    testExpressionIndexing()
    console.log("[TEST] All GenUI function tests completed successfully")
}
