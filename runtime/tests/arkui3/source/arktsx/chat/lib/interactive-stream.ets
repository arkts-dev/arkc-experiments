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

import { Reader, Writer, InteractiveStream } from 'arktsx.io'
import { PerformanceTracker } from './performance-tracker'

/**
 * Adapter that implements InteractiveStream by delegating to provided reader and writer.
 *
 * Reading is delegated to the provided reader.
 * Writing is delegated to the provided writer (with optional ignoreWrite flag).
 */
export class InteractiveStreamAdapter implements InteractiveStream {
    private reader: Reader<jsonx.JsonElement>
    private writer: Writer<jsonx.JsonElement>
    private ignoreWrite: boolean

    constructor(reader: Reader<jsonx.JsonElement>, writer: Writer<jsonx.JsonElement>, ignoreWrite: boolean = false) {
        this.reader = reader
        this.writer = writer
        this.ignoreWrite = ignoreWrite
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        return this.reader.read()
    }

    async write(element: jsonx.JsonElement): Promise<int> {
        if (this.ignoreWrite)
            return 0
        else
            return this.writer.write(element)
    }

    close(): void {
        // TODO: close readers
    }
}

/**
 * InteractiveStream wrapper that records inbound and outbound JSON traffic.
 */
export class MonitoringInteractiveStream implements InteractiveStream {
    private delegate: InteractiveStream
    inboundTraffic: jsonx.JsonElement[] = []
    outboundTraffic: jsonx.JsonElement[] = []
    perfTracker: PerformanceTracker | undefined = undefined

    constructor(delegate: InteractiveStream) {
        this.delegate = delegate
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        const element = await this.delegate.read()
        if (element !== undefined) {
            this.inboundTraffic.push(element)
            if (this.perfTracker !== undefined) {
                this.perfTracker!.onMessageRead(JSON.stringifyJsonElement(element).length)
            }
        }
        return element
    }

    async write(element: jsonx.JsonElement): Promise<int> {
        this.outboundTraffic.push(element)
        if (this.perfTracker !== undefined) {
            this.perfTracker!.onMessageWritten(JSON.stringifyJsonElement(element).length)
        }
        return this.delegate.write(element)
    }

    close(): void {
        this.delegate.close()
    }

    getInboundTraffic(): jsonx.JsonElement[] {
        return this.inboundTraffic.slice()
    }

    getOutboundTraffic(): jsonx.JsonElement[] {
        return this.outboundTraffic.slice()
    }
}

/**
 * InteractiveStream wrapper that passes all A2UI messages through unchanged.
 * Previously routed non-chat surfaces to a status surface, but now all surfaces
 * are handled directly by the client's onSurfaceCreated routing logic.
 */
export class StatusSurfaceRouter implements InteractiveStream {
    private delegate: InteractiveStream

    constructor(delegate: InteractiveStream) {
        this.delegate = delegate
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        return this.delegate.read()
    }

    async write(element: jsonx.JsonElement): Promise<int> {
        return this.delegate.write(element)
    }

    close(): void {
        this.delegate.close()
    }
}