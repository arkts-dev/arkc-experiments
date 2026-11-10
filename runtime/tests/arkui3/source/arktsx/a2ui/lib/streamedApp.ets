/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { memo } from 'arkui.incremental.runtime.annotations'
import { Reader, Writer } from "arktsx.io"
import { ServerAction } from "./types"
import { SurfacesFromReader } from "./surfaceFromReader"

/**
 * Abstract base class for streamed applications that implement both
 * Reader<jsonx.JsonElement> and Writer<jsonx.JsonElement> interfaces.
 * Provides a basic skeleton for similar apps like Calculator.
 *
 * Subclasses must implement:
 * - `enqueueInitialCommands()` to populate the command queue with initial UI definitions
 * - `processAction(action: ServerAction)` to handle incoming server actions
 *
 * The class manages a command queue of JSON elements that are read by SurfaceFromReader.
 * Helper methods are provided for common A2UI command generation.
 */
export abstract class StreamedApp implements Reader<jsonx.JsonElement>, Writer<jsonx.JsonElement> {
    /** Queue of JSON commands to be sent to the UI */
    protected commandQueue: jsonx.JsonElement[] = []
    /** Read index into commandQueue (avoids O(N) shift) */
    private readIndex: int = 0
    /** Flag indicating the reader has been disposed and should return EOF */
    private disposed: boolean = false
    /** Pending resolve function for blocking read */
    private pendingResolve: ((element: jsonx.JsonElement | undefined) => void) | undefined = undefined
    /** Surface ID used for all commands (default: "app") */
    protected surfaceId: string = "app"
    /** Catalog ID for surface creation (default: "default") */
    protected catalogId: string = "default"
    /** Theme for surface creation (default: "A2UI") */
    protected theme: string = "A2UI"

    /**
     * Constructs a new StreamedApp with the given surface ID.
     * Subclasses should call `super(surfaceId)` and may optionally override catalogId and theme.
     * The constructor calls `enqueueInitialCommands()` to populate the initial command queue.
     */
    constructor(surfaceId?: string, catalogId?: string, theme?: string) {
        if (surfaceId !== undefined) {
            this.surfaceId = surfaceId
        }
        if (catalogId !== undefined) {
            this.catalogId = catalogId
        }
        if (theme !== undefined) {
            this.theme = theme
        }
        this.enqueueInitialCommands()
    }

    /**
     * Disposes the reader, causing future reads to return undefined (EOF).
     * Called when the application is being cleaned up.
     */
    dispose(): void {
        this.disposed = true
        if (this.pendingResolve !== undefined) {
            const resolve = this.pendingResolve
            this.pendingResolve = undefined
            resolve!(undefined)
        }
    }

    close(): void {
        this.dispose()
    }

    /**
     * Abstract method to enqueue initial UI definition commands.
     * Subclasses must implement this to populate the command queue with
     * at least a surface creation command and initial component definitions.
     */
    protected abstract enqueueInitialCommands(): void

    /**
     * Abstract method to process incoming server actions.
     * Subclasses must implement this to handle events like button clicks,
     * text input, etc., and update the UI via `enqueueDisplayUpdate` or similar.
     * @param action The server action received from the UI
     */
    protected abstract processAction(action: ServerAction): void


    // Reader interface implementation

    /**
     * Reads the next JSON element from the command queue.
     * Blocks until a command is available or the reader is disposed.
     * Returns undefined only when disposed (end of stream).
     * SurfaceFromReader will call this repeatedly to get UI updates.
     */
    async read(): Promise<jsonx.JsonElement | undefined> {
        // If we have items in queue, return immediately
        if (this.readIndex < this.commandQueue.length) {
            const element = this.commandQueue[this.readIndex]
            this.readIndex++
            // Compact when over half the queue has been consumed
            if (this.readIndex > 16 && this.readIndex > this.commandQueue.length / 2) {
                this.commandQueue = this.commandQueue.slice(this.readIndex)
                this.readIndex = 0
            }
            return element
        }

        // If disposed, return undefined (EOF)
        if (this.disposed) {
            return undefined
        }

        // Otherwise wait for new items or disposal
        return new Promise<jsonx.JsonElement | undefined>((resolve) => {
            this.pendingResolve = resolve
        })
    }

    // Writer interface implementation

    /**
     * Writes a JSON element representing a server action received from the UI.
     * Parses the element as ServerAction and calls `processAction(action)`.
     * Returns the number of bytes written (approximate).
     */
    async write(element: jsonx.JsonElement): Promise<int> {
        const action = ServerAction.fromJSON(element)
        if (action !== undefined) {
            this.processAction(action)
        } else {
            console.warn(`[StreamedApp ${this.surfaceId}] failed to parse ServerAction from JSON`)
        }
        // Return approximate bytes written
        return 1
    }

    // Helper methods for command generation

    /**
     * Enqueues a surface creation command.
     * Typically called from `enqueueInitialCommands()`.
     * @param sendDataModel Whether to send data model updates (default: true)
     */
    protected enqueueSurfaceCreate(sendDataModel: boolean = true): void {
        const json = `{"version": "v0.9", "createSurface": {"surfaceId": "${this.surfaceId}", "catalogId": "${this.catalogId}", "theme": "${this.theme}", "sendDataModel": ${sendDataModel}}}`
        this.enqueueCommand(json)
    }

    /**
     * Enqueues a component update command.
     * @param components Array of component definitions (will be JSON.stringify'd)
     */
    protected enqueueComponentUpdate(components: Any[]): void {
        const componentsJson = JSON.stringify(components)
        const json = `{"version": "v0.9", "updateComponents": {"surfaceId": "${this.surfaceId}", "components": ${componentsJson}}}`
        this.enqueueCommand(json)
    }

    /**
     * Enqueues a data model update command.
     * @param path JSON Pointer path in the data model (e.g., "/display")
     * @param value New value (will be JSON.stringify'd)
     */
    protected enqueueDisplayUpdate(path: string, value: Any): void {
        const valueJson = JSON.stringify(value)
        const json = `{"version": "v0.9", "updateDataModel": {"surfaceId": "${this.surfaceId}", "path": "${path}", "value": ${valueJson}}}`
        this.enqueueCommand(json)
    }

    /**
     * Enqueues a raw JSON command string by parsing it into a JsonElement.
     * This is a low-level helper for custom commands.
     * @param jsonString Valid JSON string conforming to A2UI command format
     */
    protected enqueueCommand(jsonString: string): void {
        try {
            const jsonElement = JSON.parseJsonElement(jsonString)
            // If there's a pending read, resolve it immediately with this element
            if (this.pendingResolve !== undefined) {
                const resolve = this.pendingResolve
                this.pendingResolve = undefined
                resolve!(jsonElement)
            } else {
                // Otherwise, add to queue for future reads
                this.commandQueue.push(jsonElement)
            }
        } catch (e) {
            console.error(`[StreamedApp ${this.surfaceId}] failed to parse JSON: ${e}`)
        }
    }

    /**
     * Enqueues multiple JSON command strings at once.
     * Useful for initial setup with a list of pre-defined commands.
     * @param jsonStrings Array of JSON strings to enqueue
     */
    protected enqueueCommands(jsonStrings: string[]): void {
        for (const jsonString of jsonStrings) {
            this.enqueueCommand(jsonString)
        }
    }

    /**
     * Clears the command queue (useful for resetting state).
     */
    protected clearQueue(): void {
        this.commandQueue = []
        this.readIndex = 0
    }

    /**
     * Gets the current queue length.
     */
    protected getQueueLength(): int {
        return this.commandQueue.length - this.readIndex
    }
}

@memo
export function SurfacesFromApp(app: StreamedApp): void {
    SurfacesFromReader(app, app)
}
