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
import { optBool, optParams, readInt } from "./jsonx-utils"

// CDP HeapProfiler domain: full heap snapshots and allocation sampling.
//
// A snapshot is delivered as a stream of addHeapSnapshotChunk events (each an
// envelope of up to ~1 MB — the reason CdpClient needs message framing),
// followed by the takeHeapSnapshot response. Chunks are concatenated in
// arrival order; the written file is a .heapsnapshot, loadable in Chrome
// DevTools (Memory → Load snapshot, incl. comparison against another).
export class CdpHeapProfiler {
    private static readonly commandTimeoutMs: int = 10000
    private static readonly snapshotTimeoutMs: int = 60000

    private client: CdpClient

    constructor(client: CdpClient) {
        this.client = client
    }

    async enable(): Promise<void> {
        await this.client.call("HeapProfiler.enable", undefined, CdpHeapProfiler.commandTimeoutMs)
    }

    async disable(): Promise<void> {
        await this.client.call("HeapProfiler.disable", undefined, CdpHeapProfiler.commandTimeoutMs)
    }

    /**
     * Take a full heap snapshot and write it to `path`. `onProgress` mirrors
     * reportHeapSnapshotProgress (done, total in bytes; finished on
     * completion). Returns the number of characters written.
     */
    async takeHeapSnapshotToFile(path: string, onProgress?: ((done: int, total: int, finished: boolean) => void)): Promise<int> {
        const chunks = new Array<string>()
        const chunkHandler = (event: jsonx.JsonElement): void => {
            const chunk = optParams(event).tryGetString("chunk", "")
            if (chunk.length > 0) {
                chunks.push(chunk)
            }
        }
        const progressHandler = (event: jsonx.JsonElement): void => {
            const params = optParams(event)
            const done = readInt(params, "done")
            const total = readInt(params, "total")
            // node omits `finished` on intermediate progress reports and only
            // sets it on the final one — treat absence as "not finished".
            const finished = optBool(params, "finished")
            if (onProgress !== undefined) {
                onProgress(done, total, finished)
            }
        }
        this.client.on("HeapProfiler.addHeapSnapshotChunk", chunkHandler)
        this.client.on("HeapProfiler.reportHeapSnapshotProgress", progressHandler)
        try {
            const params = new jsonx.JsonElement()
            params.setElement("reportProgress", jsonx.JsonElement.createBoolean(true))
            await this.client.call("HeapProfiler.takeHeapSnapshot", params, CdpHeapProfiler.snapshotTimeoutMs)
        } finally {
            // The takeHeapSnapshot response arrives after every chunk event
            // (single pump, FIFO), so at this point the snapshot is complete.
            this.client.off("HeapProfiler.addHeapSnapshotChunk", chunkHandler)
            this.client.off("HeapProfiler.reportHeapSnapshotProgress", progressHandler)
        }
        const snapshot = chunks.join("")
        writeFileSync(path, snapshot)
        return snapshot.length
    }

    /** Start allocation sampling; samplingIntervalBytes defaults to 64 KiB. */
    async startSampling(samplingIntervalBytes?: int): Promise<void> {
        const interval = samplingIntervalBytes ?? 65536
        const params = new jsonx.JsonElement()
        params.setElement("samplingInterval", jsonx.JsonElement.createInteger(interval))
        await this.client.call("HeapProfiler.startSampling", params, CdpHeapProfiler.commandTimeoutMs)
    }

    /**
     * Stop sampling; returns the SamplingHeapProfile {head: {callFrame,
     * samples}} — the CDP response nests it under `profile`, unwrapped here.
     */
    async stopSampling(): Promise<jsonx.JsonElement> {
        const response = await this.client.call("HeapProfiler.stopSampling", undefined, CdpHeapProfiler.commandTimeoutMs)
        return response.getElement("profile")
    }

    async collectGarbage(): Promise<void> {
        await this.client.call("HeapProfiler.collectGarbage", undefined, CdpHeapProfiler.commandTimeoutMs)
    }
}
