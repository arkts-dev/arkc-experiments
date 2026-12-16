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

import { Assert } from "@koalaui/harness"
import { getCurrentStateManager } from "arkui.incremental.runtime"
import { CatalogType, SurfaceState } from "../lib/state"
import { DynamicType, Expression } from "../lib/types"
import { ExtendedTickerOptions } from "../lib/extended/ticker"
import { EventHandlerChain } from "../lib/extended/common"
import { readFileSync } from "arktsx.io"

export function main(): void {
    testTickerOptionsParse()
    testTickerOnTickAdvancesState()
    testGameJsonlHasWiredTicker()
    testSurfaceDisposeStopsTicker()
    testDinoAutoRunSurvives()
    console.log("[TEST] ticker tests passed")
}

function testTickerOptionsParse(): void {
    const raw = '{"id":"t1","component":"Ticker","intervalMs":500,"repeat":true,"onTick":[{"call":"setDataModel","args":{"path":"{{ \'/x\' }}","value":1}}]}'
    const elem = JSON.parseJsonElement(raw)
    const opts = ExtendedTickerOptions.fromJSON(elem)
    Assert.notEqual(opts, undefined)
    Assert.equal(opts!.id, "t1")
    Assert.equal(opts.intervalMs, 500)
    Assert.equal(opts.repeat, true)
    Assert.notEqual(opts.onTick, undefined)

    const raw2 = '{"id":"t2","component":"Ticker","intervalMs":200}'
    const elem2 = JSON.parseJsonElement(raw2)
    const opts2 = ExtendedTickerOptions.fromJSON(elem2)
    Assert.notEqual(opts2, undefined)
    Assert.equal(opts2!.intervalMs, 200)
    Assert.equal(opts2.repeat, undefined)
    Assert.equal(opts2.onTick, undefined)

    const raw3 = '{"id":"t3","component":"Ticker","intervalMs":1000,"repeat":false}'
    const elem3 = JSON.parseJsonElement(raw3)
    const opts3 = ExtendedTickerOptions.fromJSON(elem3)
    Assert.equal(opts3!.repeat, false)

    console.log("[TEST] testTickerOptionsParse passed")
}

function evalNum(s: SurfaceState, src: string): number {
    const e = Expression.parse(src)
    if (e === undefined) return -999
    const r = s.resolveDynamicValueNonMemo(e, DynamicType.NumberType)
    return r === undefined ? -999 : (r as number)
}

function testTickerOnTickAdvancesState(): void {
    getCurrentStateManager(true)
    const s = new SurfaceState()
    s.catalogType = CatalogType.Extended

    const kf: number[] = []
    for (let i = 0; i < 224; i++) kf.push(0)
    kf[32] = 1
    kf[34] = 2
    for (let i = 0; i < 224; i++) s.setDynamicNumberValue(`/kf/${i}`, kf[i])

    for (let i = 0; i < 100; i++) s.setDynamicNumberValue(`/b/${i}`, 0)
    s.setDynamicNumberValue("/p", 2)
    s.setDynamicNumberValue("/r", 0)
    s.setDynamicNumberValue("/x", 3)
    s.setDynamicNumberValue("/y", 0)
    s.setDynamicBooleanValue("/over", false)

    const yBefore = evalNum(s, "{{ $__dataModel.y }}")
    Assert.equal(yBefore, 0)

    // Minimal sanity: setDataModel dispatch must advance y
    const minimal = JSON.parseJsonElement('[{"call":"setDataModel","args":{"path":"{{ \'/y\' }}","value":"{{ $__dataModel.y + 1 }}"}}]')
    const minimalChain = EventHandlerChain.parse(minimal)
    Assert.notEqual(minimalChain, undefined)
    minimalChain!.wire(s, s)()
    const ySanity = evalNum(s, "{{ $__dataModel.y }}")
    Assert.equal(ySanity, 1)

    // Reset y, then run the REAL ticker onTick chain from the JSONL
    s.setDynamicNumberValue("/y", 0)
    const chain = extractTickerOnTickFromJsonl()
    chain.wire(s, s)()

    const yAfter = evalNum(s, "{{ $__dataModel.y }}")
    Assert.equal(yAfter, 1)

    console.log("[TEST] testTickerOnTickAdvancesState passed (y: 0 -> " + yAfter + ")")
}

function extractTickerOnTickFromJsonl(): EventHandlerChain {
    const jsonl = readFileSync("./resources/a2ui_blocks.jsonl")
    const lines = jsonl.split('\n')
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i]
        if (line.length === 0) continue
        if (line.indexOf("Ticker") < 0) continue
        const msg = JSON.parseJsonElement(line)
        const uc = msg.tryGetElement("updateComponents")
        if (uc === undefined) continue
        const comps = uc.tryGetElement("components")
        if (comps === undefined) continue
        const arr = comps.asArray()
        for (let j = 0; j < arr.length; j++) {
            const c = arr[j]
            // @SuppressWarnings("constant-condition")
            if (c === undefined) continue
            const comp = c.tryGetElement("component")
            if (comp !== undefined && comp.asString() === "Ticker") {
                const ot = c.tryGetElement("onTick")
                if (ot !== undefined) {
                    const chain = EventHandlerChain.parse(ot)
                    if (chain !== undefined) return chain
                }
            }
        }
    }
    Assert.isTrue(false, "Could not find Ticker onTick in JSONL")
    return new EventHandlerChain([])
}

function testGameJsonlHasWiredTicker(): void {
    const jsonl = readFileSync("./resources/a2ui_blocks.jsonl")
    const lines = jsonl.split('\n')
    let rootChildren: string[] = []
    let hasTicker = false
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i]
        if (line.length === 0) continue
        const elem = JSON.parseJsonElement(line)
        const uc = elem.tryGetElement("updateComponents")
        if (uc === undefined) continue
        const comps = uc.tryGetElement("components")
        if (comps === undefined) continue
        const arr = comps.asArray()
        for (let j = 0; j < arr.length; j++) {
            const c = arr[j]
            // @SuppressWarnings("constant-condition")
            if (c === undefined) continue
            const idElem = c.tryGetElement("id")
            if (idElem === undefined) continue
            const id = idElem.asString()
            if (id === "root") {
                const ch = c.tryGetElement("children")
                if (ch !== undefined) {
                    const chArr = ch.asArray()
                    rootChildren = []
                    for (let k = 0; k < chArr.length; k++) {
                        const sv = chArr[k]
                        // @SuppressWarnings("constant-condition")
                        if (sv !== undefined) rootChildren.push(sv.asString())
                    }
                }
            }
            const comp = c.tryGetElement("component")
            if (comp !== undefined && comp.asString() === "Ticker") {
                hasTicker = true
            }
        }
    }
    Assert.isTrue(hasTicker, "JSONL must contain a Ticker component")
    let tickerInRoot = false
    for (let i = 0; i < rootChildren.length; i++) {
        if (rootChildren[i] === "gravityTicker") {
            tickerInRoot = true
            break
        }
    }
    Assert.isTrue(tickerInRoot, "gravityTicker must be in root children: " + rootChildren.join(","))

    console.log("[TEST] testGameJsonlHasWiredTicker passed (root children: " + rootChildren.join(",") + ")")
}

/** After dispose() the Ticker interval must stop: isDisposed gates every tick. */
function testSurfaceDisposeStopsTicker(): void {
    getCurrentStateManager(true)
    const s = new SurfaceState()
    Assert.isFalse(s.isDisposed)
    s.dispose()
    Assert.isTrue(s.isDisposed)
    // shallowClone must carry the flag (updateSurface clones before executing commands)
    const c = s.shallowClone()
    Assert.isTrue(c.isDisposed)
    console.log("[TEST] testSurfaceDisposeStopsTicker passed")
}

/** Dino auto-run (Ticker onTick) must never crash into the cactus: simulate
 *  300 ticks of the generated dy/ox expressions from the JSONL fixture. */
function testDinoAutoRunSurvives(): void {
    getCurrentStateManager(true)
    const s = new SurfaceState()
    s.catalogType = CatalogType.Extended
    s.setDynamicNumberValue("/dy", 3)
    s.setDynamicNumberValue("/ox", 8)
    s.setDynamicNumberValue("/score", 0)
    s.setDynamicBooleanValue("/over", false)

    const chain = extractDinoTickerOnTickFromJsonl()
    for (let tick = 0; tick < 300; tick++) {
        chain.wire(s, s)()
        const dy = evalNum(s, "{{ $__dataModel.dy }}")
        const ox = evalNum(s, "{{ $__dataModel.ox }}")
        const over = s.resolveDynamicValueNonMemo(Expression.parse("{{ !$__dataModel.over }}")!, DynamicType.BooleanType)
        if (over === false) {
            Assert.isTrue(false, "dino died at tick " + tick + " (dy=" + dy + " ox=" + ox + ")")
            return
        }
    }
    const score = evalNum(s, "{{ $__dataModel.score }}")
    Assert.equal(score, 300)
    console.log("[TEST] testDinoAutoRunSurvives passed (score " + score + " after 300 ticks)")
}

function extractDinoTickerOnTickFromJsonl(): EventHandlerChain {
    const jsonl = readFileSync("./resources/a2ui_dino.jsonl")
    const lines = jsonl.split('\n')
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i]
        if (line.length === 0) continue
        if (line.indexOf("Ticker") < 0) continue
        const msg = JSON.parseJsonElement(line)
        const uc = msg.tryGetElement("updateComponents")
        if (uc === undefined) continue
        const comps = uc.tryGetElement("components")
        if (comps === undefined) continue
        const arr = comps.asArray()
        for (let j = 0; j < arr.length; j++) {
            const c = arr[j]
            // @SuppressWarnings("constant-condition")
            if (c === undefined) continue
            const idElem = c.tryGetElement("id")
            if (idElem === undefined || idElem.asString() !== "runTicker") continue
            const ot = c.tryGetElement("onTick")
            if (ot !== undefined) {
                const chain = EventHandlerChain.parse(ot)
                if (chain !== undefined) return chain
            }
        }
    }
    Assert.isTrue(false, "Could not find runTicker onTick in a2ui_dino.jsonl")
    return new EventHandlerChain([])
}