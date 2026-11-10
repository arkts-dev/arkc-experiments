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

import { Assert, Async } from "@koalaui/harness"
import {
    BoundsMode,
    SelectorKind,
    andSelect,
    byBoundsXY,
    byRole,
    byTestId,
    byText,
    notSelect,
    orSelect,
    selectorFromJson,
    selectorToJson,
} from "arktsx.qa"

/**
 * Selector builders must produce exactly the wire format the framework
 * parser accepts — anything else breaks portability across the query and
 * grasp channels. Every test here round-trips through the wire JSON.
 */
export async function main(): Promise<void> {
    await Async.suite("qa selector builders", async () => {
        await Async.test("byTestId serializes to the wire format", async () => {
            Assert.equal(selectorToJson(byTestId("save-btn")), `{"kind":"testId","value":"save-btn"}`)
        })

        await Async.test("byRole and byText serialize to the wire format", async () => {
            Assert.equal(selectorToJson(byRole("button")), `{"kind":"role","value":"button"}`)
            Assert.equal(selectorToJson(byText("Inc")), `{"kind":"text","value":"Inc"}`)
            Assert.equal(selectorToJson(byText("Inc", true)), `{"kind":"text","value":"Inc","exact":true}`)
        })

        await Async.test("byBounds serializes rect and mode", async () => {
            Assert.equal(
                selectorToJson(byBoundsXY(1, 2, 3, 4)),
                `{"kind":"bounds","rect":{"x":1,"y":2,"width":3,"height":4},"boundsMode":"contains"}`
            )
            Assert.equal(
                selectorToJson(byBoundsXY(1, 2, 3, 4, BoundsMode.Center)),
                `{"kind":"bounds","rect":{"x":1,"y":2,"width":3,"height":4},"boundsMode":"center"}`
            )
        })

        await Async.test("combinators nest through the wire format", async () => {
            const combined = andSelect(byRole("button"), notSelect(byText("Delete", true)))
            Assert.equal(
                selectorToJson(combined),
                `{"kind":"and","children":[` +
                    `{"kind":"role","value":"button"},` +
                    `{"kind":"not","children":[{"kind":"text","value":"Delete","exact":true}]}]}`
            )
            const either = orSelect(byTestId("a"), byTestId("b"))
            const parsed = selectorFromJson(selectorToJson(either))
            Assert.equal(parsed.kind, SelectorKind.Or)
            Assert.isTrue(parsed.children !== undefined && parsed.children!.length === 2)
        })

        await Async.test("every builder output reparses to an equal filter", async () => {
            const builders: string[] = [
                selectorToJson(byTestId("x")),
                selectorToJson(byRole("text")),
                selectorToJson(byText("x", true)),
                selectorToJson(byBoundsXY(0, 0, 10, 10, BoundsMode.Intersects)),
                selectorToJson(andSelect(byTestId("x"), byRole("button"))),
                selectorToJson(orSelect(byTestId("x"), byTestId("y"))),
                selectorToJson(notSelect(byTestId("x"))),
            ]
            for (let i: int = 0; i < builders.length; i++) {
                const reparsed = selectorFromJson(builders[i])
                Assert.equal(selectorToJson(reparsed), builders[i], `round trip ${i} must be stable`)
            }
        })
    })
}
