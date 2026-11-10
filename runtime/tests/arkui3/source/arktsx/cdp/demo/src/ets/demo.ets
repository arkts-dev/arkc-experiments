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

import { Libc } from "arktsx.libc"
import { ensureDirSync } from "arktsx.io"
import {
    CdpDebugger,
    CdpDiscovery,
    CdpHeapProfiler,
    CdpProfiler,
    NodeDebuggee,
    optParams,
    optString,
    readString,
    standardWorkloadScript
} from "arktsx.cdp"

// Spawns a node --inspect child and demonstrates the whole inspector surface:
// discovery, console-event streaming, a CPU profile, a full heap snapshot and
// allocation sampling. The profile and snapshot are written to build/ and can
// be loaded in Chrome DevTools (Performance → Load profile; Memory → Load
// snapshot).

const debugPort: int = 3929

async function run(): Promise<void> {
    const debuggee = new NodeDebuggee(debugPort)
    const discovery = new CdpDiscovery()
    try {
        console.log(`spawning node --inspect=${debugPort} ...`)
        await debuggee.start(standardWorkloadScript())
        console.log(`  debuggee script: ${debuggee.getScriptPath()}`)

        const version = await discovery.version(debugPort)
        console.log(`  Browser: ${readString(version, "Browser")}  Protocol: ${optString(version, "Protocol-Version")}`)
        const targets = await discovery.listTargets(debugPort)
        for (const target of targets) {
            console.log(`  target: type=${target.type} title="${target.title}"`)
        }

        const client = await discovery.connect(debugPort)
        client.pollLoop()  // fire-and-forget drain

        // Stream console events for a few seconds.
        client.on("Runtime.consoleAPICalled", (event: jsonx.JsonElement): void => {
            const params = optParams(event)
            const args = params.tryGetElement("args")?.tryAsArray()
            const first = args !== undefined && args.length > 0 ? optString(args[0], "value") : undefined
            console.log(`  [console.${optString(params, "type")}] ${first}`)
        })
        await client.call("Runtime.enable", undefined, 10000)
        console.log("  streaming console events for 3s ...")
        await client.delay(3000)

        // CPU profile.
        ensureDirSync("build")
        const profiler = new CdpProfiler(client)
        await profiler.enable()
        const profile = await profiler.capture("build/demo.cpuprofile", 1500)
        console.log(`  cpu profile: ${profile.getElement("nodes").asArray().length} nodes → build/demo.cpuprofile`)

        // Full heap snapshot with progress.
        const heapProfiler = new CdpHeapProfiler(client)
        await heapProfiler.enable()
        let written = 0
        written = await heapProfiler.takeHeapSnapshotToFile("build/demo.heapsnapshot", (done: int, total: int, finished: boolean): void => {
            if (finished) {
                console.log(`  heap snapshot: complete (${total} bytes)`)
            } else if (total > 0) {
                console.log(`  heap snapshot: ${done}/${total}`)
            }
        })
        console.log(`  heap snapshot: ${written} chars → build/demo.heapsnapshot`)

        // Allocation sampling.
        await heapProfiler.startSampling(65536)
        await client.delay(1200)
        const sampling = await heapProfiler.stopSampling()
        // SamplingHeapProfile is {head, samples}: samples sits beside head.
        const samples = sampling.tryGetElement("samples")?.tryAsArray()
        console.log(`  heap sampling: ${samples !== undefined ? samples.length : 0} samples`)

        // Quick debugger sanity: registry + a breakpoint hit count.
        const debuggerDomain = new CdpDebugger(client)
        await debuggerDomain.enable()
        for (let attempt = 0; attempt < 50 && debuggerDomain.scriptCount() == 0; attempt++) {
            await client.delay(100)
        }
        console.log(`  debugger: ${debuggerDomain.scriptCount()} scripts parsed`)

        console.log("done — load build/demo.cpuprofile and build/demo.heapsnapshot in Chrome DevTools")
    } finally {
        await debuggee.close()
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    // Harness is not linked into demo builds, and the CdpClient/Dispatcher
    // workers keep the runtime alive — exit explicitly once run() settles.
    run().then(() => {
        Libc.exit(0)
    }).catch((failure: Error): void => {
        console.error(`demo failed: ${failure.message}`)
        Libc.exit(1)
    })
}
