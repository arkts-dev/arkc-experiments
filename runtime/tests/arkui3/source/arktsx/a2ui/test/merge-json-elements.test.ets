/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License")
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

import { mergeJsonElements } from "arktsx.a2ui"
import { JSON } from "std/core"

export function main(): void {
    console.log("[TEST] Testing mergeJsonElements...")

    // Test 1: Merge two objects
    const parent1 = JSON.parseJsonElement('{"a": 1, "b": 2, "c": {"x": 10, "y": 20}}')
    const child1 = JSON.parseJsonElement('{"b": 3, "d": 4, "c": {"y": 30, "z": 40}}')
    const merged1 = mergeJsonElements(parent1, child1)

    console.log("[TEST] Test 1: Merge two objects")
    console.log("[TEST] Merged type: " + merged1.jsonType)
    console.log("[TEST] Merged.a: " + merged1.getElement("a").asLong())
    console.log("[TEST] Merged.b: " + merged1.getElement("b").asLong())
    console.log("[TEST] Merged.d: " + merged1.getElement("d").asLong())
    console.log("[TEST] Merged.c.x: " + merged1.getElement("c").getElement("x").asLong())
    console.log("[TEST] Merged.c.y: " + merged1.getElement("c").getElement("y").asLong())
    console.log("[TEST] Merged.c.z: " + merged1.getElement("c").getElement("z").asLong())
    console.log("[TEST] Expected: a=1 (parent), b=3 (child), d=4 (child), c.x=10 (parent), c.y=30 (child), c.z=40 (child)")

    // Test 2: Child is null
    const parent2 = JSON.parseJsonElement('{"a": 1, "b": 2}')
    const child2 = JSON.parseJsonElement('null')
    const merged2 = mergeJsonElements(parent2, child2)

    console.log("[TEST] Test 2: Child is null")
    console.log("[TEST] Merged type: " + merged2.jsonType)
    console.log("[TEST] Merged.a: " + merged2.getElement("a").asLong())
    console.log("[TEST] Merged.b: " + merged2.getElement("b").asLong())
    console.log("[TEST] Expected: Same as parent (a=1, b=2)")

    // Test 3: Parent is null
    const parent3 = JSON.parseJsonElement('null')
    const child3 = JSON.parseJsonElement('{"a": 1, "b": 2}')
    const merged3 = mergeJsonElements(parent3, child3)

    console.log("[TEST] Test 3: Parent is null")
    console.log("[TEST] Merged type: " + merged3.jsonType)
    console.log("[TEST] Merged.a: " + merged3.getElement("a").asLong())
    console.log("[TEST] Merged.b: " + merged3.getElement("b").asLong())
    console.log("[TEST] Expected: Same as child (a=1, b=2)")

    // Test 4: Merge nested objects (theme-like structure)
    const parent4 = JSON.parseJsonElement('{"colors": {"primary": "#ff0000", "secondary": "#00ff00"}}')
    const child4 = JSON.parseJsonElement('{"colors": {"primary": "#0000ff", "tertiary": "#0000ff"}}')
    const merged4 = mergeJsonElements(parent4, child4)

    console.log("[TEST] Test 4: Merge nested theme objects")
    console.log("[TEST] Merged colors.primary: " + merged4.getElement("colors").getElement("primary").asString())
    console.log("[TEST] Merged colors.secondary: " + merged4.getElement("colors").getElement("secondary").asString())
    console.log("[TEST] Merged colors.tertiary: " + merged4.getElement("colors").tryGetElement("tertiary")?.asString())
    console.log("[TEST] Expected: primary=#0000ff (child), secondary=#00ff00 (parent), tertiary=#0000ff (child)")

    console.log("[TEST] All mergeJsonElements tests completed!")
}
