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

import { SurfaceManager } from "./surfaceManager"
import { Parser } from "./parser"

function isWhitespaceOnly(s: string): boolean {
    for (let i = 0; i < s.length; i++) {
        const c = s.charCodeAt(i)
        if (c !== 32 && c !== 9 && c !== 13 && c !== 10) return false
    }
    return true
}

/**
 * Generic stream processor that works with any Parser implementation.
 * Handles buffering and incremental parsing.
 * Implements StreamProcessor interface.
 */
export class StreamProcessor {
    buffer: string = ''
    previousContentLength: Int = 0
    surfaceManager: SurfaceManager
    visibilityCallback: (() => void) | undefined = undefined
    parser: Parser

    constructor(
        surfaceManager: SurfaceManager,
        parser: Parser
    ) {
        this.surfaceManager = surfaceManager
        this.parser = parser
    }

    /**
     * Set a callback to be invoked when surface should become visible.
     */
    setVisibilityCallback(callback: () => void): void {
        this.visibilityCallback = callback
    }

    /**
     * Process a new chunk of streaming content.
     * Extracts new characters, buffers lines, and processes complete lines.
     */
    processChunk(currentContent: string): void {
        const newChars = this.extractNewCharacters(currentContent)
        this.buffer += newChars
        this.processCompleteLinesFromBuffer()
        this.ensureSurfaceVisible()
    }

    /**
     * Finalize streaming: process remaining incomplete line.
     */
    finalize(): void {
        if (this.buffer.trim().length > 0) {
            const success = this.parser.processLine(this.buffer, false)
            if (success) {
                this.executeCommands()
            }
        }
        this.buffer = ''
        this.previousContentLength = 0
        this.parser.reset()
    }

    /**
     * Extract new characters from current content compared to previous length.
     * Handles edge case where content length decreases (reset buffer).
     */
    extractNewCharacters(currentContent: string): string {
        if (currentContent.length >= this.previousContentLength) {
            // Normal case: content grew, extract only new part
            const newPart = currentContent.substring(this.previousContentLength)
            this.previousContentLength = currentContent.length
            return newPart
        } else {
            // Edge case: content shrunk (shouldn't happen), reset
            console.warn(`[StreamProcessor] Content length decreased from ${this.previousContentLength} to ${currentContent.length}, resetting buffer`)
            this.buffer = ''
            this.previousContentLength = currentContent.length
            return currentContent
        }
    }

    /**
     * Invoke visibility callback if set.
     */
    ensureSurfaceVisible(): void {
        if (this.visibilityCallback) {
            this.visibilityCallback!()
        }
    }

    /**
     * Process complete lines from buffer.
     * Splits buffer by newline, processes complete lines, leaves incomplete line in buffer.
     */
    processCompleteLinesFromBuffer(): void {
        const lastNewline = this.buffer.lastIndexOf('\n')
        if (lastNewline === -1) {
            return // No complete line yet
        }
        const completePart = this.buffer.substring(0, lastNewline)
        this.buffer = this.buffer.substring(lastNewline + 1)
        const completeLines = completePart.split('\n')
        // Filter non-empty without trim allocation
        const nonEmpty: string[] = []
        for (let i = 0; i < completeLines.length; i++) {
            const line = completeLines[i]
            if (line.length > 0 && !isWhitespaceOnly(line)) {
                nonEmpty.push(line)
            }
        }
        if (nonEmpty.length === 0) {
            return
        }
        this.processCompleteLines(nonEmpty)
    }

    /**
     * Process a list of complete lines.
     */
    processCompleteLines(lines: string[]): void {
        for (const line of lines) {
            const success = this.parser.processLine(line, true)
            if (!success) {
                continue
            }
            this.executeCommands()
        }
    }

    /**
     * Execute accumulated commands from parser.
     */
    private executeCommands(): void {
        const commands = this.parser.flushCommands()
        if (commands.length === 0) {
            return
        }
        this.surfaceManager.updateWithCommands(commands)
    }
}