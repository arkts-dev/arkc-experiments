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
    GetRadioValueFunction, GetSelectValueFunction, GetToggleValueFunction, GetCheckboxGroupValuesFunction,
    ScrollToFunction
} from "../lib/extensionFunctions"
import { MockResolver, DynamicValue, DynamicValueResolver, DynamicPrimitiveValue, DynamicType, DataBinding, DynamicTypeChecker, DynamicString, DynamicBoolean, DynamicStringList } from "../lib/types"

const TEST_SURFACE_ID = "test-surface"

/** Test resolver with a simple data model that Get* functions can read from. */
class TestResolver extends MockResolver {
    private _surfaceId: string
    private _data: Map<string, DynamicPrimitiveValue> = new Map<string, DynamicPrimitiveValue>()

    constructor(surfaceId: string) { super(); this._surfaceId = surfaceId }

    getSurfaceId(): string { return this._surfaceId }

    resolveDynamicValueNonMemo(value: DynamicValue, type: DynamicType): DynamicPrimitiveValue | undefined {
        if (DynamicTypeChecker.isDataBinding(value)) {
            return this._data.get((value as DataBinding).path)
        }
        return DynamicTypeChecker.asPrimitiveWithType(value, type)
    }

    updateDynamicString(value: DynamicString, newValue: string): void {
        if (DynamicTypeChecker.isDataBinding(value)) {
            this._data.set((value as DataBinding).path, newValue)
        }
    }
    updateDynamicBoolean(value: DynamicBoolean, newValue: boolean): void {
        if (DynamicTypeChecker.isDataBinding(value)) {
            this._data.set((value as DataBinding).path, newValue)
        }
    }
    updateDynamicStringList(value: DynamicStringList, newValue: string[]): void {
        if (DynamicTypeChecker.isDataBinding(value)) {
            this._data.set((value as DataBinding).path, newValue)
        }
    }
}

function createResolver(): TestResolver { return new TestResolver(TEST_SURFACE_ID) }

export function testRegistryRadio(): void {
    const resolver = createResolver()
    // Radio selected value stored at /@component/radio/<group>
    resolver.updateDynamicString(new DataBinding("/@component/radio/g1"), "opt_a")
    let args = new Map<string, DynamicValue>()
    args.set("group", "g1" as DynamicValue)
    let result = new GetRadioValueFunction().call(resolver, args)
    if (result !== "opt_a") throw new Error("radio group value")

    // Another radio in the same group — should NOT overwrite unless checked
    if (resolver.resolveDynamicValueNonMemo(
        new DataBinding("/@component/radio/g1"), DynamicType.StringType) !== "opt_a") {
        throw new Error("radio should stay on opt_a")
    }

    console.log("[TEST] Registry: radio passed")
}

export function testRegistryToggle(): void {
    const resolver = createResolver()
    // Toggle state stored at /@component/<id>/isOn
    resolver.updateDynamicBoolean(new DataBinding("/@component/toggle1/isOn"), true)
    let args = new Map<string, DynamicValue>()
    args.set("componentId", "toggle1" as DynamicValue)
    let result = new GetToggleValueFunction().call(resolver, args)
    if (result !== "true") throw new Error("toggle state")

    console.log("[TEST] Registry: toggle passed")
}

export function testRegistrySelect(): void {
    const resolver = createResolver()
    // Select value stored at /@component/<id>/value
    resolver.updateDynamicString(new DataBinding("/@component/sel1/value"), "option_b")
    let args = new Map<string, DynamicValue>()
    args.set("componentId", "sel1" as DynamicValue)
    let result = new GetSelectValueFunction().call(resolver, args)
    if (result !== "option_b") throw new Error("select value")

    console.log("[TEST] Registry: select passed")
}

export function testRegistryCheckbox(): void {
    const resolver = createResolver()
    // Checkbox group stored at /@component/checkbox/<group>
    resolver.updateDynamicStringList(new DataBinding("/@component/checkbox/group1"), ["cb1", "cb2"])
    let args = new Map<string, DynamicValue>()
    args.set("group", "group1" as DynamicValue)
    const result = new GetCheckboxGroupValuesFunction().call(resolver, args)
    if (!(result instanceof Array)) throw new Error("checkbox group should be array")
    const values = result as string[]
    if (values.length !== 2) throw new Error("checkbox group should have 2")
    if (values.indexOf("cb1") < 0) throw new Error("cb1 should be in group")

    // Uncheck one
    resolver.updateDynamicStringList(new DataBinding("/@component/checkbox/group1"), ["cb2"])
    const result2 = new GetCheckboxGroupValuesFunction().call(resolver, args)
    if (!(result2 instanceof Array) || (result2 as string[]).length !== 1) {
        throw new Error("should have 1 after uncheck")
    }

    console.log("[TEST] Registry: checkbox passed")
}

export function testRegistryGetFunctions(): void {
    const resolver = createResolver()

    // getRadioValue
    resolver.updateDynamicString(new DataBinding("/@component/radio/poll"), "yes")
    let args = new Map<string, DynamicValue>()
    args.set("group", "poll" as DynamicValue)
    let result = new GetRadioValueFunction().call(resolver, args)
    if (result !== "yes") throw new Error("getRadioValue")

    // getSelectValue
    resolver.updateDynamicString(new DataBinding("/@component/sel/value"), "chosen")
    args = new Map<string, DynamicValue>()
    args.set("componentId", "sel" as DynamicValue)
    result = new GetSelectValueFunction().call(resolver, args)
    if (result !== "chosen") throw new Error("getSelectValue")

    // getToggleValue
    resolver.updateDynamicBoolean(new DataBinding("/@component/tg/isOn"), true)
    args = new Map<string, DynamicValue>()
    args.set("componentId", "tg" as DynamicValue)
    result = new GetToggleValueFunction().call(resolver, args)
    if (result !== "true") throw new Error("getToggleValue")

    // getCheckboxGroupValues
    resolver.updateDynamicStringList(new DataBinding("/@component/checkbox/g"), ["c1", "c2"])
    args = new Map<string, DynamicValue>()
    args.set("group", "g" as DynamicValue)
    const gv = new GetCheckboxGroupValuesFunction().call(resolver, args)
    if (!(gv instanceof Array) || (gv as string[]).length !== 2) throw new Error("checkbox group should have 2")

    console.log("[TEST] Registry: get* functions passed")
}

export function testRegistryScrollTo(): void {
    const resolver = createResolver()
    let args = new Map<string, DynamicValue>()
    args.set("componentId", "my-list-item" as DynamicValue)
    // ScrollTo writes to /@scroll/target
    new ScrollToFunction().call(resolver, args)
    const target = resolver.resolveDynamicValueNonMemo(
        new DataBinding("/@scroll/target"), DynamicType.StringType)
    if (target !== "my-list-item") throw new Error("scrollTo target")

    console.log("[TEST] Registry: scrollTo passed")
}

export function main(): void {
    testRegistryRadio()
    testRegistryToggle()
    testRegistrySelect()
    testRegistryCheckbox()
    testRegistryGetFunctions()
    testRegistryScrollTo()
    console.log("[TEST] All component registry tests completed successfully")
}
