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

import { SurfaceCommand } from "./surfaceManager"
import { CustomComponentRegistry } from "./types"

/**
 * Base class for parsers implementing common processStream logic.
 * Provides default implementations for getCommands and flushCommands
 * using protected commandsOutput array.
 */
export abstract class Parser {
    protected surfaceId: string = ""
    protected commandsOutput: SurfaceCommand[] = []
    /** Custom component registry for recognizing user-registered components */
    customComponents?: CustomComponentRegistry
    /** Extended component registry for HarmonyOS Extension Protocol components */
    extendedComponents?: CustomComponentRegistry

    constructor(surfaceId: string) {
        this.surfaceId = surfaceId
    }

    /**
     * Parse a stream of multiple lines (separated by newlines).
     * Returns array of SurfaceCommands from all successfully parsed lines,
     * or undefined if any line fails (depending on streaming mode).
     * @param streaming If true, skip incomplete lines (for streaming chunks)
     */
    processStream(stream: string, streaming: boolean = false): SurfaceCommand[] | undefined {
        this.reset()
        const lines = stream.split("\n").filter(line => {
            for (let i = 0; i < line.length; i++) {
                const c = line.charCodeAt(i)
                if (c !== 32 && c !== 9 && c !== 13 && c !== 10) return true
            }
            return false
        })

        for (const line of lines) {
            const success = this.processLine(line, streaming)
            if (!success) {
                if (!streaming) {
                    this.reset()
                    return undefined
                }
                continue
            }
        }
        return this.flushCommands()
    }

    /**
     * Get accumulated commands without clearing.
     */
    getCommands(): SurfaceCommand[] {
        return this.commandsOutput.slice() // return copy
    }

    /**
     * Get and clear accumulated commands.
     */
    flushCommands(): SurfaceCommand[] {
        const output = this.commandsOutput
        this.commandsOutput = []
        return output
    }

    // Abstract methods to be implemented by subclasses
    abstract processLine(line: string, streaming?: boolean): boolean
    abstract reset(): void
}