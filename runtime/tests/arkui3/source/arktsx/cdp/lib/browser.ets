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
import { Process, Dispatcher, PipeWaiter, readFileSync, existsSync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { CdpClient } from "./cdp"

// A shared, process-wide headless-Chromium browser. One browser process
// hosts many tabs ("targets"); `newTab()` asks chromium for a fresh target and
// returns a `CdpClient` bound to that tab's own WebSocket. This avoids spawning
// (and leaking) a full browser per WebView — two WebViews become two tabs in one
// process.
export class CdpBrowser {
    private static instance: CdpBrowser | undefined = undefined
    private childPid: int = -1
    private startup?: Promise<int>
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
        const startup = this.startup ?? this.start(width, height)
        this.startup = startup
        let port: int
        try {
            port = await startup
        } catch (error) {
            if (this.startup === startup) await this.close()
            throw error
        }
        // PUT /json/new?<url> creates a fresh target and returns its metadata,
        // including the per-target webSocketDebuggerUrl.
        const response = await this.httpClient.Put(`http://127.0.0.1:${port}/json/new?${url}`)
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
        this.startup = undefined
        this.dispatcher?.shutdown()
        this.dispatcher = undefined
        CdpBrowser.instance = undefined
    }

    private async start(width: int, height: int): Promise<int> {
        const process = Process.current()
        const home = process.getEnv("HOME")
        for (const browser of ["google-chrome", "chromium", "chromium-browser", "google-chrome-stable"]) {
            if (Libc.spawn(`command -v ${browser} >/dev/null`) !== 0) continue
            // Snap Chromium can only see its own part of the user's cache.
            const cache = browser.startsWith("chromium") ? "snap/chromium/common" : ".cache"
            const profile = `${cache}/arkui3-webview-${process.getPID()}-${Date.now()}`
            this.childPid = Libc.forkExec(
                `${browser} --headless=new --disable-gpu --disable-dev-shm-usage ` +
                `--remote-debugging-port=0 --user-data-dir="$HOME/${profile}" ` +
                `--window-size=${width},${height} about:blank`)
            if (this.childPid <= 0) throw new Error(`Could not launch ${browser}.`)
            return this.waitForPort(browser, `${home}/${profile}/DevToolsActivePort`)
        }
        throw new Error("Install Google Chrome or Chromium to use WebView on Linux.")
    }

    private waitForPort(browser: string, file: string): Promise<int> {
        const dispatcher = this.getDispatcher()
        return new Promise<int>((resolve, reject) => {
            const deadline = Date.now() + 5000
            let timer = -1
            timer = dispatcher.setInterval(() => {
                try {
                    if (existsSync(file)) {
                        const port = parseInt(readFileSync(file).split("\n")[0]).toInt()
                        if (port > 0) {
                            dispatcher.clearInterval(timer)
                            resolve(port)
                            return
                        }
                    }
                    if (Date.now() >= deadline) {
                        throw new Error(`${browser} did not open its debugging port.`)
                    }
                } catch (error) {
                    dispatcher.clearInterval(timer)
                    reject(error)
                }
            }, 100)
        })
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
