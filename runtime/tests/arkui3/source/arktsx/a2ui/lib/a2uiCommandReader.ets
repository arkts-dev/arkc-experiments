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

import { Reader, PushReader, PushSink } from "arktsx.io"
import { SurfaceCommand, CreateSurfaceCommand, UpdateSurfaceCommand, DeleteSurfaceCommand } from "./surfaceManager"
import { A2UIParser } from "./a2uiParser"
import { CustomComponentRegistry } from "./types"

// Type alias for A2UI command (SurfaceCommand)
export type A2UICommand = SurfaceCommand

/**
 * PushSink that translates JSON elements into SurfaceCommands.
 * Each received JSON element is parsed into N commands, all pushed downstream.
 */
class CommandPushSink implements PushSink<jsonx.JsonElement> {
    private reader: SurfaceCommandReader
    private downstream: PushSink<SurfaceCommand>

    constructor(reader: SurfaceCommandReader, downstream: PushSink<SurfaceCommand>) {
        this.reader = reader
        this.downstream = downstream
    }

    onNext(jsonElement: jsonx.JsonElement): void {
        const commands = this.reader.parseJsonElementToCommands(jsonElement)
        if (commands !== undefined) {
            for (const cmd of commands) {
                this.downstream.onNext(cmd)
            }
        }
    }

    onDone(): void {
        this.reader.pushRunning = false
        this.downstream.onDone()
    }

    onError(e: Throwable): void {
        this.reader.pushRunning = false
        this.downstream.onError(e)
    }
}

/**
 * Reader that converts JSON elements to SurfaceCommand instances.
 *
 * Pull mode (Reader): takes a Reader<jsonx.JsonElement>, yields one command per read().
 * Push mode (PushReader): takes a PushReader<jsonx.JsonElement>, chains by subscribing
 * to the upstream push source and pushing all parsed commands synchronously for each
 * received JSON element.
 */
export class SurfaceCommandReader implements Reader<SurfaceCommand>, PushReader<SurfaceCommand> {
    private source: Reader<jsonx.JsonElement>
    private pushSource?: PushReader<jsonx.JsonElement>
    private commandBuffer: SurfaceCommand[] = []
    private bufferReadIndex: int = 0
    private parser: A2UIParser
    pushRunning: boolean = false

    constructor(source: Reader<jsonx.JsonElement>, pushSource?: PushReader<jsonx.JsonElement>, customComponents?: CustomComponentRegistry) {
        this.source = source
        this.pushSource = pushSource
        this.parser = new A2UIParser()
        if (customComponents) {
            this.parser.customComponents = customComponents
        }
    }

    setExtendedComponents(ec: CustomComponentRegistry): void {
        this.parser.extendedComponents = ec
    }

    // --- Pull mode (Reader) ---

    async read(): Promise<A2UICommand | undefined> {
        // If buffer has commands, return next one
        if (this.bufferReadIndex < this.commandBuffer.length) {
            const cmd = this.commandBuffer[this.bufferReadIndex]
            this.bufferReadIndex++
            // Compact when over half consumed
            if (this.bufferReadIndex > 8 && this.bufferReadIndex > this.commandBuffer.length / 2) {
                this.commandBuffer = this.commandBuffer.slice(this.bufferReadIndex)
                this.bufferReadIndex = 0
            }
            return cmd
        }

        // Read next JSON element from source
        const jsonElement = await this.source.read()
        if (jsonElement === undefined) {
            return undefined // End of stream
        }

        // Parse JSON element to commands
        const commands = this.parseJsonElementToCommands(jsonElement)
        if (!commands || commands.length === 0) {
            return this.read()
        }

        // Store all commands in buffer except first
        if (commands.length > 1) {
            this.commandBuffer = commands.slice(1)
            this.bufferReadIndex = 0
        }

        return commands[0]
    }

    // --- Push mode (PushReader) ---

    start(sink: PushSink<SurfaceCommand>): void {
        if (this.pushRunning) {
            sink.onError(new Error("Push reader already started"))
            return
        }
        this.pushRunning = true

        if (this.pushSource !== undefined) {
            // Chain from push source: subscribe to upstream, push all parsed commands
            const ps = this.pushSource!
            const self = this
            const upstream = new CommandPushSink(self, sink)
            ps.start(upstream)
        } else {
            // Fallback: pull from source.read() in a loop
            this.pullLoop(sink)
        }
    }

    private async pullLoop(sink: PushSink<SurfaceCommand>): Promise<void> {
        try {
            while (true) {
                const jsonElement = await this.source.read()
                if (jsonElement === undefined) break
                const commands = this.parseJsonElementToCommands(jsonElement)
                if (commands) {
                    for (const cmd of commands) {
                        sink.onNext(cmd)
                    }
                }
            }
            sink.onDone()
        } catch (e) {
            sink.onError(e)
        } finally {
            this.pushRunning = false
        }
    }

    close(): void {
        this.source.close()
        this.commandBuffer = []
        this.bufferReadIndex = 0
    }

    /**
    * Parse a JSON element representing an A2UI command and generate corresponding SurfaceCommand(s).
    * Returns array of SurfaceCommands or undefined if parsing fails.
    */
    parseJsonElementToCommands(jsonElement: jsonx.JsonElement): SurfaceCommand[] | undefined {
        this.parser.reset()
        const str = JSON.stringifyJsonElement(jsonElement)
        if (str.length <= 200) {
            console.log(`[A2UI→Client] ${str}`)
        } else {
            console.log(`[A2UI→Client] ${str.substring(0, 200)}... (${str.length} chars)`)
        }
        if (this.parser.processJsonElement(jsonElement)) {
            return this.parser.flushCommands()
        } else {
            return undefined
        }
    }
}
