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

import { writeFileSync } from "arktsx.io"
import { CdpClient } from "./cdp"

// CDP Profiler domain: sampling CPU profiles. `stop()` returns a Profile
// {nodes, samples, timeDeltas, startTime, endTime}; written verbatim to disk
// it is a .cpuprofile file, loadable in Chrome DevTools (Performance → Load
// profile) and most other profilers.
export class CdpProfiler {
    private static readonly commandTimeoutMs: int = 10000

    private client: CdpClient

    constructor(client: CdpClient) {
        this.client = client
    }

    async enable(): Promise<void> {
        await this.client.call("Profiler.enable", undefined, CdpProfiler.commandTimeoutMs)
    }

    async disable(): Promise<void> {
        await this.client.call("Profiler.disable", undefined, CdpProfiler.commandTimeoutMs)
    }

    /** Sampling interval in microseconds; must be called before start(). */
    async setSamplingInterval(intervalUs: int): Promise<void> {
        const params = new jsonx.JsonElement()
        params.setElement("interval", jsonx.JsonElement.createInteger(intervalUs))
        await this.client.call("Profiler.setSamplingInterval", params, CdpProfiler.commandTimeoutMs)
    }

    async start(): Promise<void> {
        await this.client.call("Profiler.start", undefined, CdpProfiler.commandTimeoutMs)
    }

    /**
     * Stop and return the collected Profile element ({nodes, samples,
     * timeDeltas, startTime, endTime}) — the CDP response nests it under
     * `profile`, which is unwrapped here.
     */
    async stop(): Promise<jsonx.JsonElement> {
        const response = await this.client.call("Profiler.stop", undefined, CdpProfiler.commandTimeoutMs)
        return response.getElement("profile")
    }

    /** Convenience: start → wait runMs → stop → write the .cpuprofile file. */
    async capture(path: string, runMs: int): Promise<jsonx.JsonElement> {
        await this.start()
        await this.client.delay(runMs)
        const profile = await this.stop()
        CdpProfiler.writeProfileFile(profile, path)
        return profile
    }

    /** Write a Profile element to path as a .cpuprofile JSON file. */
    static writeProfileFile(profile: jsonx.JsonElement, path: string): void {
        writeFileSync(path, JSON.stringifyJsonElement(profile))
    }
}
