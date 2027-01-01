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
    CdpClient,
    CdpDebugger,
    CdpDiscovery,
    CdpHeapProfiler,
    CdpProfiler,
    NodeDebuggee,
    optParams,
    optString,
    readInt,
    readString,
    standardWorkloadScript
} from "arktsx.cdp"
import { ensureDirSync, existsSync, readFileBinarySync } from "arktsx.io"
import { OutI32 } from "arktsx.utils"

// End-to-end inspector tests against a real child: node --inspect=:3929.
// The suite order matters — the debugger tests run LAST so a stuck pause
// cannot starve the other suites, and everything tears down in the outer
// finally even when an individual test fails.

const debugPort: int = 3929
const commandTimeoutMs: int = 10000

function evaluateParams(expression: string, returnByValue: boolean, awaitPromise: boolean): jsonx.JsonElement {
    const params = new jsonx.JsonElement()
    params.setElement("expression", jsonx.JsonElement.createString(expression))
    params.setElement("returnByValue", jsonx.JsonElement.createBoolean(returnByValue))
    params.setElement("awaitPromise", jsonx.JsonElement.createBoolean(awaitPromise))
    return params
}

export async function main(): Promise<void> {
    const debuggee = new NodeDebuggee(debugPort)
    const discovery = new CdpDiscovery()
    let client: CdpClient | undefined = undefined
    try {
        await debuggee.start(standardWorkloadScript())
        client = await discovery.connect(debugPort)
        const cdp: CdpClient = client
        cdp.pollLoop()  // fire-and-forget drain, as the webview consumer does
        const debuggerDomain = new CdpDebugger(cdp)
        const profiler = new CdpProfiler(cdp)
        const heapProfiler = new CdpHeapProfiler(cdp)
        ensureDirSync("build")

        await Async.suite("CDP node inspector", async (): Promise<void> => {
            await Async.test("discovery /json/version reports node", async (): Promise<void> => {
                const version = await discovery.version(debugPort)
                const browser = readString(version, "Browser")
                Assert.isTrue(browser.includes("node"), `Browser should mention node, got '${browser}'`)
            })

            await Async.test("discovery lists a connectable node target", async (): Promise<void> => {
                const targets = await discovery.listTargets(debugPort)
                Assert.isTrue(targets.length >= 1, "at least one target expected")
                const nodeTarget = await discovery.nodeTargetInfo(debugPort)
                Assert.equal(nodeTarget.type, "node")
                Assert.isTrue(nodeTarget.webSocketDebuggerUrl.includes(`:${debugPort}/`), `unexpected ws url ${nodeTarget.webSocketDebuggerUrl}`)
            })

            await Async.test("Runtime.evaluate computes 6*7", async (): Promise<void> => {
                const response = await cdp.call("Runtime.evaluate", evaluateParams("6*7", true, false), commandTimeoutMs)
                Assert.isUndefined(response.tryGetElement("exceptionDetails"))
                Assert.equal(readInt(response.getElement("result"), "value"), 42)
            })

            await Async.test("framing reassembles a 250 KB response", async (): Promise<void> => {
                const response = await cdp.call("Runtime.evaluate", evaluateParams("'x'.repeat(250000)", true, false), commandTimeoutMs)
                const value = readString(response.getElement("result"), "value")
                Assert.equal(value.length, 250000)
            })

            await Async.test("Runtime.evaluate awaits promises", async (): Promise<void> => {
                // The inspector holds a weak reference. Keep the promise alive in the
                // debuggee while its allocation loop runs and the inspector awaits it.
                const expression = "globalThis.testPromise = new Promise(resolve => setImmediate(() => resolve(99)))"
                try {
                    const response = await cdp.call("Runtime.evaluate", evaluateParams(expression, true, true), commandTimeoutMs)
                    Assert.equal(readInt(response.getElement("result"), "value"), 99)
                } finally {
                    const cleanup = evaluateParams("delete globalThis.testPromise", true, false)
                    await cdp.call("Runtime.evaluate", cleanup, commandTimeoutMs)
                }
            })

            await Async.test("Runtime.getProperties walks an object", async (): Promise<void> => {
                const evaluateResponse = await cdp.call("Runtime.evaluate", evaluateParams("({a: 1})", false, false), commandTimeoutMs)
                const objectId = readString(evaluateResponse.getElement("result"), "objectId")
                const params = new jsonx.JsonElement()
                params.setElement("objectId", jsonx.JsonElement.createString(objectId))
                params.setElement("ownProperties", jsonx.JsonElement.createBoolean(true))
                const properties = await cdp.call("Runtime.getProperties", params, commandTimeoutMs)
                const entries = properties.getElement("result").asArray()
                let foundA = false
                for (const entry of entries) {
                    if (optString(entry, "name") == "a") {
                        foundA = true
                    }
                }
                Assert.isTrue(foundA, "property 'a' expected")
            })

            await Async.test("executionContextCreated fires on Runtime.enable", async (): Promise<void> => {
                // Subscribe before enabling: the event fires while the enable
                // response is being dispatched.
                const contextPromise = cdp.waitForEvent("Runtime.executionContextCreated", 5000)
                await cdp.call("Runtime.enable", undefined, commandTimeoutMs)
                const contextEvent = await contextPromise
                Assert.isDefined(contextEvent)
                Assert.isDefined(optParams(contextEvent).tryGetElement("context"))
            })

            await Async.test("consoleAPICalled delivers console.log", async (): Promise<void> => {
                const consoleEvents = new Array<jsonx.JsonElement>()
                const handler = (event: jsonx.JsonElement): void => {
                    consoleEvents.push(event)
                }
                cdp.on("Runtime.consoleAPICalled", handler)
                try {
                    await cdp.call("Runtime.evaluate", evaluateParams("console.log('hello-cdp')", true, false), commandTimeoutMs)
                    let captured: jsonx.JsonElement | undefined = undefined
                    // Bounded capture loop: the debuggee logs its own ticks,
                    // so scan for OUR entry instead of taking the first event.
                    for (let attempt = 0; attempt < 10 && captured === undefined; attempt++) {
                        for (const event of consoleEvents) {
                            const args = optParams(event).tryGetElement("args")?.tryAsArray()
                            if (args !== undefined && args.length > 0 && optString(args[0], "value") == "hello-cdp") {
                                captured = event
                            }
                        }
                        if (captured === undefined) {
                            await cdp.delay(200)
                        }
                    }
                    Assert.isDefined(captured, "consoleAPICalled for 'hello-cdp' not seen")
                    if (captured !== undefined) {
                        Assert.equal(optParams(captured).tryGetString("type", ""), "log")
                    }
                } finally {
                    cdp.off("Runtime.consoleAPICalled", handler)
                }
            })

            await Async.test("Profiler.stop returns a loadable profile", async (): Promise<void> => {
                await profiler.enable()
                const profile = await profiler.capture("build/test.cpuprofile", 1500)
                const nodes = profile.getElement("nodes").asArray()
                Assert.isTrue(nodes.length > 0, "profile should have nodes")
                Assert.isTrue(profile.tryGetElement("samples") !== undefined, "profile should have samples")
                Assert.isTrue(existsSync("build/test.cpuprofile"), "cpuprofile file should exist")
                const reread = JSON.parseJsonElement(JSON.stringifyJsonElement(profile))
                Assert.isTrue(reread.getElement("nodes").asArray().length == nodes.length)
            })

            await Async.test("HeapProfiler streams a snapshot to file", async (): Promise<void> => {
                let sawFinished = false
                let sawDoneEqualTotal = false
                const written = await heapProfiler.takeHeapSnapshotToFile("build/test.heapsnapshot", (done: int, total: int, finished: boolean): void => {
                    if (finished) sawFinished = true
                    if (done == total) sawDoneEqualTotal = true
                })
                Assert.isTrue(written > 100000, `snapshot suspiciously small: ${written} chars`)
                Assert.isTrue(sawFinished, "final progress report expected")
                Assert.isTrue(sawDoneEqualTotal, "done == total expected at least once")
                Assert.isTrue(existsSync("build/test.heapsnapshot"))
                // Cheap parseability probe: the meta section sits at the head
                // of the file (never parse the whole multi-MB snapshot).
                const buffer = readFileBinarySync("build/test.heapsnapshot")
                const headLength = Math.min(4096, buffer.length()).toInt()
                const head = buffer.decodeToString(0, headLength, new OutI32())
                Assert.isTrue(head.includes("node_count"), "meta node_count expected near the head")
            })

            await Async.test("heap sampling reports allocations", async (): Promise<void> => {
                await heapProfiler.startSampling(65536)
                await cdp.delay(1200)
                const sampling = await heapProfiler.stopSampling()
                // SamplingHeapProfile is {head, samples}: samples sits beside
                // head, not under it.
                const samples = sampling.tryGetElement("samples")?.tryAsArray()
                Assert.isDefined(samples)
                let sampledBytes: int = 0
                if (samples !== undefined) {
                    for (const sample of samples) {
                        sampledBytes += readInt(sample, "size")
                    }
                }
                Assert.isTrue(sampledBytes > 0, "sampled size should be positive (workload churns allocations)")
            })

            await Async.test("debugger builds a script registry", async (): Promise<void> => {
                await debuggerDomain.enable()
                // scriptParsed events replay during enable; wait for the
                // main script to show up (bounded, no busy-wait).
                for (let attempt = 0; attempt < 50 && debuggerDomain.scriptCount() == 0; attempt++) {
                    await cdp.delay(100)
                }
                Assert.isTrue(debuggerDomain.scriptCount() > 0, "scriptParsed events expected")
                const scriptId = debuggerDomain.scriptIdForUrl(debuggee.getScriptPath())
                Assert.isDefined(scriptId, `main script ${debuggee.getScriptPath()} expected in registry`)
                if (scriptId !== undefined) {
                    const source = await debuggerDomain.getScriptSource(scriptId)
                    Assert.isTrue(source.length > 0, "script source expected")
                }
            })

            await Async.test("breakpoint pauses in work() and resumes", async (): Promise<void> => {
                // Register the waits BEFORE setting the breakpoint / resuming:
                // the pause can fire while setBreakpointByUrl's response is
                // still in flight, and waitForEvent only sees future events.
                const scriptUrl = debuggerDomain.scriptUrlFor(debuggee.getScriptPath())
                Assert.isDefined(scriptUrl, `no registered script url for ${debuggee.getScriptPath()}`)
                const breakpointUrl = scriptUrl ?? debuggee.getScriptPath()
                const pausedPromise = debuggerDomain.waitForPaused(10000)
                const breakpoint = await debuggerDomain.setBreakpointByUrl(breakpointUrl, 0)
                Assert.isTrue(readString(breakpoint, "breakpointId").length > 0)
                const pausedEvent = await pausedPromise
                const frames = optParams(pausedEvent).getElement("callFrames").asArray()
                Assert.isTrue(frames.length > 0, "paused event should carry call frames")
                Assert.equal(optString(frames[0], "functionName"), "work")
                const resumedPromise = debuggerDomain.waitForResumed(5000)
                await debuggerDomain.resume()
                await resumedPromise
                await debuggerDomain.removeKnownBreakpoints()
                await debuggerDomain.setSkipAllPauses(true)
            })
        })
    } finally {
        if (client !== undefined) {
            await client.close()
        }
        await debuggee.close()
    }
}
