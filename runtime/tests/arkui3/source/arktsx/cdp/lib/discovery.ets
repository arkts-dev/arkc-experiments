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

import { HttpClient } from "arktsx.http-client"
import { Dispatcher, PipeWaiter } from "arktsx.io"
import { CdpClient } from "./cdp"
import { optString } from "./jsonx-utils"

// A debuggable target as listed by the inspector's HTTP discovery endpoint
// (GET /json/list on the --inspect port).
export class TargetInfo {
    readonly id: string
    readonly title: string
    readonly type: string
    readonly webSocketDebuggerUrl: string

    constructor(id: string, title: string, type: string, webSocketDebuggerUrl: string) {
        this.id = id
        this.title = title
        this.type = type
        this.webSocketDebuggerUrl = webSocketDebuggerUrl
    }

    static fromJson(element: jsonx.JsonElement): TargetInfo {
        return new TargetInfo(
            optString(element, "id") ?? "",
            optString(element, "title") ?? "",
            optString(element, "type") ?? "",
            optString(element, "webSocketDebuggerUrl") ?? ""
        )
    }
}

// HTTP discovery + WebSocket connection for a --inspect endpoint (node.js,
// chromium, or anything speaking the same protocol). The flow is:
// waitReady → listTargets → connect, then drive the returned CdpClient with
// its pollLoop().
export class CdpDiscovery {
    private httpClient: HttpClient
    private dispatcher: Dispatcher | undefined = undefined

    constructor(httpClient?: HttpClient) {
        this.httpClient = httpClient ?? new HttpClient()
    }

    /** GET /json/version — a small object (Browser, Protocol-Version, ...). */
    async version(port: int): Promise<jsonx.JsonElement> {
        return await this.fetchJson(port, "/json/version")
    }

    /** GET /json/list — every debuggable target on the endpoint. */
    async listTargets(port: int): Promise<Array<TargetInfo>> {
        const body = await this.fetchJson(port, "/json/list")
        const entries = body.tryAsArray()
        const targets = new Array<TargetInfo>()
        if (entries === undefined) {
            return targets
        }
        for (const entry of entries) {
            targets.push(TargetInfo.fromJson(entry))
        }
        return targets
    }

    /** The target an inspector wants: type "node" if present, else the first connectable target. */
    async nodeTargetInfo(port: int): Promise<TargetInfo> {
        const targets = await this.listTargets(port)
        let firstConnectable: TargetInfo | undefined = undefined
        for (const target of targets) {
            if (target.webSocketDebuggerUrl.length == 0) {
                continue
            }
            if (firstConnectable === undefined) {
                firstConnectable = target
            }
            if (target.type == "node") {
                return target
            }
        }
        if (firstConnectable !== undefined) {
            return firstConnectable
        }
        throw new Error(`no debuggable target on 127.0.0.1:${port}`)
    }

    /** Connect to the node target's debugging WebSocket and return a ready CdpClient. */
    async connect(port: int): Promise<CdpClient> {
        const target = await this.nodeTargetInfo(port)
        const stream = await this.httpClient.WebSocket(target.webSocketDebuggerUrl)
        return new CdpClient(stream)
    }

    /**
     * Poll /json/version until the debuggee answers, delaying 100 ms between
     * attempts (no busy-waiting). Throws a diagnostic Error on timeout —
     * stdout of the child goes to /dev/null, so a failed startup is only
     * visible through this timeout.
     */
    async waitReady(port: int, timeoutMs: int): Promise<jsonx.JsonElement> {
        // Deliberate integer truncation: number of 100 ms attempts.
        const maxAttempts: int = timeoutMs / 100 + 1
        let lastFailure: string = ""
        for (let attempt = 0; attempt < maxAttempts; attempt++) {
            try {
                return await this.version(port)
            } catch (notReady) {
                lastFailure = `${notReady}`
            }
            await this.getDispatcher().delay(100)
        }
        throw new Error(`debug endpoint on 127.0.0.1:${port} not ready within ${timeoutMs} ms (is the debuggee running / node on PATH? last error: ${lastFailure})`)
    }

    /** Release the delay dispatcher. */
    async close(): Promise<void> {
        const dispatcher = this.dispatcher
        this.dispatcher = undefined
        dispatcher?.shutdown()
    }

    private async fetchJson(port: int, path: string): Promise<jsonx.JsonElement> {
        const response = await this.httpClient.Get(`http://127.0.0.1:${port}${path}`)
        const statusCode = await response.getStatusCode()
        let body = ""
        while (true) {
            const chunk = await response.reader.read()
            if (chunk === undefined) break
            body += chunk
        }
        if (statusCode < 200 || statusCode >= 300) {
            throw new Error(`GET ${path} on 127.0.0.1:${port} returned ${statusCode}`)
        }
        return JSON.parseJsonElement(body)
    }

    private getDispatcher(): Dispatcher {
        const existing = this.dispatcher
        if (existing !== undefined) return existing
        const waiter = PipeWaiter.create()
        if (waiter === undefined) {
            throw new Error("failed to create CdpDiscovery delay dispatcher")
        }
        const dispatcher = new Dispatcher(waiter, undefined, undefined)
        this.dispatcher = dispatcher
        return dispatcher
    }
}
