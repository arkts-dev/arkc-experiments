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
import { Process, Dispatcher, PipeWaiter, readFileBinarySync } from "arktsx.io"
import { OutI32 } from "arktsx.utils"
import { Libc } from "arktsx.libc"
import { CdpClient } from "./cdp"

// A shared, process-wide headless-Chromium browser. One `chromium-browser` process
// hosts many tabs ("targets"); `newTab()` asks chromium for a fresh target and
// returns a `CdpClient` bound to that tab's own WebSocket. This avoids spawning
// (and leaking) a full browser per WebView — two WebViews become two tabs in one
// process.
export class CdpBrowser {
    private static instance: CdpBrowser | undefined = undefined
    private childPid: int = -1
    private port: int = -1
    private profileName: string = "arkui3-webview-" + Date.now().toString()
    private httpClient: HttpClient = new HttpClient()
    private dispatcher: Dispatcher | undefined = undefined

    static get(): CdpBrowser {
        const existing = CdpBrowser.instance
        if (existing !== undefined) return existing
        const created = new CdpBrowser()
        CdpBrowser.instance = created
        return created
    }

    /** Create a new tab in the shared browser and return a CdpClient bound to it. */
    async newTab(url: string, width: int, height: int): Promise<CdpClient> {
        await this.ensureStarted(width, height)
        // PUT /json/new?<url> creates a fresh target and returns its metadata,
        // including the per-target webSocketDebuggerUrl.
        const response = await this.httpClient.Put(`http://127.0.0.1:${this.port}/json/new?${url}`)
        const reader = response.reader
        let body = ""
        while (true) {
            const chunk = await reader.read()
            if (chunk === undefined) break
            body += chunk
        }
        const tab = JSON.parseJsonElement(body)
        const wsUrl = tab.tryGetElement("webSocketDebuggerUrl")
        if (wsUrl === undefined) {
            throw new Error("chromium /json/new did not return a webSocketDebuggerUrl")
        }
        const ws = await this.httpClient.WebSocket(wsUrl.asString())
        return new CdpClient(ws)
    }

    /** Kill the shared chromium process (all tabs) and release the delay dispatcher. */
    async close(): Promise<void> {
        if (this.childPid > 0) {
            Libc.spawn(`kill -9 ${this.childPid}`)
            this.childPid = -1
        }
        this.port = -1
        this.dispatcher?.shutdown()
        this.dispatcher = undefined
        CdpBrowser.instance = undefined
    }

    private async ensureStarted(width: int, height: int): Promise<void> {
        if (this.childPid > 0) return
        this.childPid = Libc.forkExec(
            `chromium-browser --headless=new --disable-gpu --no-sandbox --disable-dev-shm-usage ` +
            `--remote-debugging-port=0 --user-data-dir=$HOME/snap/chromium/common/${this.profileName} ` +
            `--window-size=${width},${height} about:blank`)
        this.port = await this.waitForPort()
    }

    private async waitForPort(): Promise<int> {
        const home = Process.current().getEnv("HOME")
        const file = home + "/snap/chromium/common/" + this.profileName + "/DevToolsActivePort"
        for (let i = 0; i < 100; i++) {
            try {
                const buffer = readFileBinarySync(file)
                if (buffer.length() > 0) {
                    const used = new OutI32()
                    const content = buffer.decodeToString(0, buffer.length(), used)
                    const nl = content.indexOf("\n")
                    const firstLine = nl > 0 ? content.substring(0, nl) : content
                    const port = parseInt(firstLine).toInt()
                    if (port > 0) return port
                }
            } catch (e) {
                // DevToolsActivePort not written yet — retry.
            }
            await this.getDispatcher().delay(200)
        }
        throw new Error("chromium DevToolsActivePort did not appear")
    }

    private getDispatcher(): Dispatcher {
        const existing = this.dispatcher
        if (existing !== undefined) return existing
        const waiter = PipeWaiter.create()
        if (waiter === undefined) {
            throw new Error("failed to create browser delay dispatcher")
        }
        const dispatcher = new Dispatcher(waiter, undefined, undefined)
        this.dispatcher = dispatcher
        return dispatcher
    }
}
