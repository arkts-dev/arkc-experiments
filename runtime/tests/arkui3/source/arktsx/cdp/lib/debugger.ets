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

import { CdpClient } from "./cdp"
import { optParams, optString } from "./jsonx-utils"

// CDP Debugger domain: script registry, breakpoints, pause/step control.
//
// Line and column numbers follow the CDP convention (0-based). `paused`
// events carry callFrames with functionName/location/scopeChain — consumers
// read them from the event element (see waitForPaused).
export class CdpDebugger {
    private static readonly commandTimeoutMs: int = 10000

    private client: CdpClient
    private scripts: Map<string, string> = new Map<string, string>()
    private breakpointIds: Array<string> = new Array<string>()
    private watchingScripts: boolean = false

    constructor(client: CdpClient) {
        this.client = client
    }

    /** Enable the domain; already-loaded scripts replay as scriptParsed events. */
    async enable(): Promise<void> {
        if (!this.watchingScripts) {
            this.watchingScripts = true
            // Subscribe before enabling so the replayed scriptParsed events
            // (dispatched before the enable response) are captured.
            this.client.on("Debugger.scriptParsed", (event: jsonx.JsonElement): void => {
                const params = optParams(event)
                const scriptId = optString(params, "scriptId")
                if (scriptId !== undefined) {
                    this.scripts.set(scriptId, optString(params, "url") ?? "")
                }
            })
        }
        await this.client.call("Debugger.enable", undefined, CdpDebugger.commandTimeoutMs)
    }

    async disable(): Promise<void> {
        await this.client.call("Debugger.disable", undefined, CdpDebugger.commandTimeoutMs)
    }

    /** Number of scripts seen in the registry. */
    scriptCount(): int {
        return this.scripts.size
    }

    scriptUrl(scriptId: string): string | undefined {
        return this.scripts.get(scriptId)
    }

    /** Find a script id for a url: exact match first, then suffix match. */
    scriptIdForUrl(url: string): string | undefined {
        const exact = this.scripts.get(url)
        if (exact !== undefined) {
            return exact
        }
        for (const entry of this.scripts) {
            const registeredUrl = entry[1]
            // node reports the main script url as file:///... while callers
            // may hold the bare path (or vice versa) — accept either suffix.
            if (registeredUrl.length > 0 && (url.endsWith(registeredUrl) || registeredUrl.endsWith(url))) {
                return entry[0]
            }
        }
        return undefined
    }

    /**
     * The exact url node registered for a (possibly file://-less) path. CDP
     * breakpoints must be addressed with this url, not the bare path.
     */
    scriptUrlFor(path: string): string | undefined {
        if (this.scripts.get(path) !== undefined) {
            return path
        }
        for (const entry of this.scripts) {
            const registeredUrl = entry[1]
            if (registeredUrl.length > 0 && (path.endsWith(registeredUrl) || registeredUrl.endsWith(path))) {
                return registeredUrl
            }
        }
        return undefined
    }

    async getScriptSource(scriptId: string): Promise<string> {
        const params = new jsonx.JsonElement()
        params.setElement("scriptId", jsonx.JsonElement.createString(scriptId))
        const result = await this.client.call("Debugger.getScriptSource", params, CdpDebugger.commandTimeoutMs)
        return optString(result, "scriptSource") ?? ""
    }

    /**
     * Set a breakpoint; the response carries {breakpointId, locations}. The id
     * is remembered so removeKnownBreakpoints() can clean everything up.
     */
    async setBreakpointByUrl(url: string, lineNumber: int, columnNumber?: int): Promise<jsonx.JsonElement> {
        const params = new jsonx.JsonElement()
        params.setElement("url", jsonx.JsonElement.createString(url))
        params.setElement("lineNumber", jsonx.JsonElement.createInteger(lineNumber))
        if (columnNumber !== undefined) {
            params.setElement("columnNumber", jsonx.JsonElement.createInteger(columnNumber))
        }
        const response = await this.client.call("Debugger.setBreakpointByUrl", params, CdpDebugger.commandTimeoutMs)
        const breakpointId = optString(response, "breakpointId")
        if (breakpointId !== undefined) {
            this.breakpointIds.push(breakpointId)
        }
        return response
    }

    async removeBreakpoint(breakpointId: string): Promise<void> {
        const params = new jsonx.JsonElement()
        params.setElement("breakpointId", jsonx.JsonElement.createString(breakpointId))
        await this.client.call("Debugger.removeBreakpoint", params, CdpDebugger.commandTimeoutMs)
    }

    /** Remove every breakpoint set through this instance (best effort). */
    async removeKnownBreakpoints(): Promise<void> {
        const ids = this.breakpointIds
        this.breakpointIds = new Array<string>()
        for (const breakpointId of ids) {
            try {
                await this.removeBreakpoint(breakpointId)
            } catch (alreadyGone) {
                // A breakpoint the debuggee no longer knows (e.g. script
                // collected) — nothing to remove, keep going.
            }
        }
    }

    async pause(): Promise<void> {
        await this.client.call("Debugger.pause", undefined, CdpDebugger.commandTimeoutMs)
    }

    async resume(): Promise<void> {
        await this.client.call("Debugger.resume", undefined, CdpDebugger.commandTimeoutMs)
    }

    async stepInto(): Promise<void> {
        await this.client.call("Debugger.stepInto", undefined, CdpDebugger.commandTimeoutMs)
    }

    async stepOver(): Promise<void> {
        await this.client.call("Debugger.stepOver", undefined, CdpDebugger.commandTimeoutMs)
    }

    async stepOut(): Promise<void> {
        await this.client.call("Debugger.stepOut", undefined, CdpDebugger.commandTimeoutMs)
    }

    async setSkipAllPauses(skip: boolean): Promise<void> {
        const params = new jsonx.JsonElement()
        params.setElement("skip", jsonx.JsonElement.createBoolean(skip))
        await this.client.call("Debugger.setSkipAllPauses", params, CdpDebugger.commandTimeoutMs)
    }

    /** Pause on exceptions: "none", "uncaught" or "all". */
    async setPauseOnExceptions(state: string): Promise<void> {
        const params = new jsonx.JsonElement()
        params.setElement("state", jsonx.JsonElement.createString(state))
        await this.client.call("Debugger.setPauseOnExceptions", params, CdpDebugger.commandTimeoutMs)
    }

    /** Resolve with the next Debugger.paused event (callFrames, reason, hitBreakpoints). */
    async waitForPaused(timeoutMs: int): Promise<jsonx.JsonElement> {
        return await this.client.waitForEvent("Debugger.paused", timeoutMs)
    }

    /** Resolve with the next Debugger.resumed event. */
    async waitForResumed(timeoutMs: int): Promise<jsonx.JsonElement> {
        return await this.client.waitForEvent("Debugger.resumed", timeoutMs)
    }

    onScriptParsed(handler: (event: jsonx.JsonElement) => void): void {
        this.client.on("Debugger.scriptParsed", handler)
    }

    onBreakpointResolved(handler: (event: jsonx.JsonElement) => void): void {
        this.client.on("Debugger.breakpointResolved", handler)
    }
}
