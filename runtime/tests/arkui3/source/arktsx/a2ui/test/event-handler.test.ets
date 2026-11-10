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
import { EventHandler, EventHandlerChain, parseEventHandlers, parseEventHandler } from "../lib/extended/common"
import { Expression } from "../lib/types"

function parseChain(jsonStr: string): EventHandlerChain | undefined {
    return EventHandlerChain.parse(JSON.parseJsonElement(jsonStr))
}

export function testEHParsesBasicChain(): void {
    const chain = parseChain(`[
        {"call":"a"}, {"call":"b"}, {"call":"c"}
    ]`)
    Assert.isDefined(chain)
    Assert.equal(chain!.handlers.length, 3)
    console.log("[TEST] EH: basic chain parsed")
}

export function testEHParsesBreak(): void {
    const chain = parseChain(`[
        {"call":"s1"}, {"call":"break"}, {"call":"s3"}
    ]`)
    Assert.isDefined(chain)
    Assert.equal(chain!.handlers.length, 3)
    console.log("[TEST] EH: break parsed")
}

export function testEHParsesCondition(): void {
    const chain = parseChain(`[
        {"call":"a","condition":"{{false}}"},
        {"call":"b"},
        {"call":"c"}
    ]`)
    Assert.isDefined(chain)
    Assert.equal(chain!.handlers.length, 3)
    console.log("[TEST] EH: condition parsed")
}

export function testEHParsesAsVariable(): void {
    const chain = parseChain(`[
        {"call":"getSelectValue","args":{"componentId":"sel1"},"as":"selected"},
        {"call":"setDataModel","args":{"path":"/x","value":"y"}}
    ]`)
    Assert.isDefined(chain)
    Assert.equal(chain!.handlers[0].asVar, "selected")
    console.log("[TEST] EH: as variable parsed")
}

export function testEHUnknownFunction(): void {
    const chain = parseChain(`[{"call":"nope"},{"call":"break"}]`)
    Assert.isDefined(chain)
    Assert.equal(chain!.handlers.length, 2)
    console.log("[TEST] EH: unknown function parsed")
}

export function testEHEmptyChain(): void {
    Assert.isUndefined(parseChain(`[]`))
    console.log("[TEST] EH: empty chain undefined")
}

export function testEHMissingCall(): void {
    const chain = parseChain(`[{"noCall":true},{"call":"break"}]`)
    Assert.isDefined(chain)
    Assert.equal(chain!.handlers.length, 1)
    console.log("[TEST] EH: missing call skipped")
}

export function testEHCallTypeError(): void {
    const chain = parseChain(`[{"call":42},{"call":"break"}]`)
    Assert.isDefined(chain)
    Assert.equal(chain!.handlers.length, 1)
    console.log("[TEST] EH: non-string call skipped")
}

export function testEHParsesOnClickFromButtonJson(): void {
    const json = JSON.parseJsonElement(`{
        "id":"b1", "component":"Button", "label":"Submit",
        "onClick":[
            {"call":"setDataModel","args":{"path":"/x","value":true}},
            {"call":"break","condition":"{{true}}"},
            {"call":"setAttributes","args":{"componentId":"s","value":{"content":"Done"}}}
        ]
    }`)
    const chain = parseEventHandlers(json, "onClick")
    Assert.isDefined(chain)
    Assert.equal(chain!.handlers.length, 3)
    console.log("[TEST] EH: from button JSON onClick")
}

export function testEHsetDataModelArgsParsed(): void {
    const chain = parseChain(`[{"call":"setDataModel","args":{"path":"/x","value":42}}]`)
    Assert.isDefined(chain)
    const h = chain!.handlers[0]
    Assert.isDefined(h.argPath)
    Assert.isDefined(h.argValue)
    console.log("[TEST] EH: setDataModel args parsed")
}

export function testEHOnClickTakesPriority(): void {
    const chain = parseEventHandlers(JSON.parseJsonElement(`{
        "id":"b1","component":"Button","label":"T",
        "action":{"event":{"name":"s"}},
        "onClick":[{"call":"setDataModel","args":{"path":"/x","value":1}}]
    }`), "onClick")
    Assert.isDefined(chain)
    Assert.equal(chain!.handlers.length, 1)
    console.log("[TEST] EH: onClick alongside action")
}

export function testEHContextVar(): void {
    const cond = "{{ $context.componentId == 'test-btn' }}"
    const expr = Expression.parse(cond)
    Assert.isDefined(expr)
    console.log("[TEST] EH: $context in condition parsed")
}

export function main(): void {
    testEHParsesBasicChain()
    testEHParsesBreak()
    testEHParsesCondition()
    testEHParsesAsVariable()
    testEHUnknownFunction()
    testEHEmptyChain()
    testEHMissingCall()
    testEHCallTypeError()
    testEHParsesOnClickFromButtonJson()
    testEHsetDataModelArgsParsed()
    testEHOnClickTakesPriority()
    testEHContextVar()
    console.log("[TEST] All event handler tests completed successfully")
}
