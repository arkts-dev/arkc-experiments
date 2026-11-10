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
import { writeFileSync } from "arktsx.io"
import { CdpDiscovery } from "./discovery"

// The workload used by the package tests and demo: a CPU burn (`work`) for the
// sampling profiler, a rolling allocation buffer (`churn`) for heap analysis,
// and periodic console.log for the console-event stream. `work` sits on the
// first line of the file so a breakpoint at line 0 resolves to its entry.
export function standardWorkloadScript(): string {
    return `function work(iterations) {
    let sum = 0
    for (let index = 0; index < iterations; index++) {
        sum = (sum + index * 7) % 1000003
    }
    return sum
}
let retained = []
function churn() {
    retained.push(new Array(20000).fill("payload"))
    if (retained.length > 8) retained.shift()
}
let tick = 0
console.log("debuggee ready")
setInterval(() => {
    tick++
    work(2000000)
    churn()
    if (tick % 50 == 0) console.log("tick", tick)
}, 20)
`
}

// A child node.js process started with --inspect on a fixed local port. The
// script is passed via a temp file — never `-e` — because Libc.forkExec runs
// the command through /bin/sh and inline JS would need shell escaping. Child
// stdout/stderr go to /dev/null, so readiness is detected by polling the
// discovery endpoint; PR_SET_PDEATHSIG makes the child die with this process.
export class NodeDebuggee {
    private pid: int = -1
    private readonly port: int
    private scriptPath: string = ""
    private discovery: CdpDiscovery | undefined = undefined

    constructor(port: int) {
        this.port = port
    }

    getPort(): int {
        return this.port
    }

    /** Absolute path of the temp script file (also the Debugger script url). */
    getScriptPath(): string {
        return this.scriptPath
    }

    /**
     * Write the script to a temp file, spawn `node --inspect=<port> <file>`
     * and wait until the debug endpoint answers.
     */
    async start(script: string, readyTimeoutMs?: int): Promise<void> {
        const timeoutMs = readyTimeoutMs ?? 10000
        this.scriptPath = Libc.mktemp("/tmp/arktsx-cdp-debuggee-XXXXXX")
        writeFileSync(this.scriptPath, script)
        this.pid = Libc.forkExec(`node --inspect=${this.port} ${this.scriptPath}`)
        if (this.pid <= 0) {
            throw new Error(`failed to fork node --inspect=${this.port} ${this.scriptPath}`)
        }
        const discovery = this.ensureDiscovery()
        await discovery.waitReady(this.port, timeoutMs)
    }

    /** Kill the child (idempotent). */
    stop(): void {
        if (this.pid > 0) {
            Libc.spawn(`kill -9 ${this.pid}`)
            this.pid = -1
        }
    }

    /** Kill the child and release the internal discovery resources. */
    async close(): Promise<void> {
        this.stop()
        const discovery = this.discovery
        this.discovery = undefined
        if (discovery !== undefined) {
            await discovery.close()
        }
    }

    private ensureDiscovery(): CdpDiscovery {
        const existing = this.discovery
        if (existing !== undefined) return existing
        const created = new CdpDiscovery()
        this.discovery = created
        return created
    }
}
