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

import { CoroutineExtras } from "arkruntime/debug";

import { pointer, nullptr } from "@koalaui/interop"
import { Libc, File } from "arktsx.libc"
import { Out } from "arktsx.utils"
import { DirectBuffer } from "arktsx.io"
import { DispatcherWaiter, WaitResult } from "./dispatcher"

/**
 * PipeWaiter provides a mechanism to wake up a poll-based waiter using a pipe.
 * It creates a pipe and provides waiter, wakeup, and cleanup functions
 * suitable for use with Dispatcher.
 */
export class PipeWaiter implements DispatcherWaiter {
    private static readonly debug: boolean = false
    private pipeReadFd: int = -1
    private pipeWriteFd: int = -1
    private pipeReadFile?: File
    private pipeWriteFile?: File
    private pollfdBuffer?: DirectBuffer
    private wakeupBuffer?: DirectBuffer
    private readBuffer?: DirectBuffer
    private woken: boolean = false
    private cleanedUp: boolean = false

    // Poll constants (same as poll.h)
    private static readonly POLLIN: int = 1
    private static readonly POLLERR: int = 8
    private static readonly POLLHUP: int = 16

    /**
     * Create a new PipeWaiter instance.
     * @returns PipeWaiter instance, or undefined if pipe creation failed
     */
    static create(): PipeWaiter | undefined {
        const instance = new PipeWaiter()
        const readOut = Out.createI32()
        const writeOut = Out.createI32()
        const result = Libc.pipe(readOut, writeOut)

        if (result !== 0) {
            console.error(`[PipeWaiter] Failed to create pipe: ${Libc.strerror_current()}`)
            return undefined
        }

        instance.pipeReadFd = readOut.get()
        instance.pipeWriteFd = writeOut.get()

        // Create File instances for writing and reading (takes ownership of fds)
        instance.pipeWriteFile = File.fromFd(instance.pipeWriteFd)
        instance.pipeReadFile = File.fromFd(instance.pipeReadFd)

        // Create pollfd buffer for the read end of the pipe
        // pollfd structure: int fd (4 bytes), short events (2), short revents (2)
        instance.pollfdBuffer = new DirectBuffer(8)
        const buffer = instance.pollfdBuffer!
        buffer.writeInt32(0, instance.pipeReadFd)
        buffer.writeInt16(4, PipeWaiter.POLLIN) // events
        buffer.writeInt16(6, 0)                // revents

        // Create reusable buffers for wakeup and read operations
        instance.wakeupBuffer = new DirectBuffer(1)
        instance.wakeupBuffer!.writeInt8(0, 88) // 'X'
        instance.readBuffer = new DirectBuffer(1)

        console.log(`[PipeWaiter] Pipe created: read=${instance.pipeReadFd}, write=${instance.pipeWriteFd}`)
        return instance
    }

    /**
     * Wait for up to timeout_ms milliseconds, returning true if should continue.
     * Implements DispatcherWaiter.wait().
     */
    wait(timeout_ms: int): WaitResult {
        if (PipeWaiter.debug) console.error(`[PIPE-WAITER] wait() on worker ${CoroutineExtras.getWorkerId()} timeout=${timeout_ms}`)
        // timeout_ms: -1 means wait indefinitely, 0 means return immediately
        let pollTimeout = timeout_ms
         if (timeout_ms < 0) {
            // Wait indefinitely, but we'll use a large timeout (1 second) to allow wakeup
            pollTimeout = 1000
        }

        let result: int
        const pollfdBuffer = this.pollfdBuffer
        if (this.cleanedUp) {
            return WaitResult.DONE
        }
        if (pollfdBuffer) {
            result = Libc.poll(pollfdBuffer.address(), 1, pollTimeout)
        } else {
            // No pipe, fallback to old behavior
            result = Libc.poll(nullptr, 0, pollTimeout)
        }

        // If poll returns -1, there was an error; continue anyway
        // The dispatcher will stop via shutdown() call
        // @SuppressWarnings("implicit-truthiness")
        if (result > 0 && pollfdBuffer) {
            // Check revents for POLLIN (data available to read)
            const revents = pollfdBuffer.readInt16(6)
            if ((revents & (PipeWaiter.POLLIN | PipeWaiter.POLLERR | PipeWaiter.POLLHUP)) != 0) {
                // Read the byte from pipe to clear it
                const pipeReadFile = this.pipeReadFile
                if (pipeReadFile) {
                    try {
                        pipeReadFile.readPointer(this.readBuffer!.address(), 1)
                    } catch (e) {
                        // Ignore errors (pipe closed, etc.)
                    }
                }
            }
            return WaitResult.WORK
        }
        return WaitResult.TIMEOUT
    }

    /**
     * Wake up the waiter if it's currently waiting.
     * Implements DispatcherWaiter.wakeup().
     */
    wakeup(): void {
        const pipeWriteFile = this.pipeWriteFile
        if (pipeWriteFile) {
            // Write a single byte to wake up poll
            try {
                pipeWriteFile.writePointer(this.wakeupBuffer!.address(), 1)
            } catch (e) {
                console.error(`[PipeWaiter] Failed to write to wakeup pipe: ${e}`)
            }
        }
    }

    /**
     * Clean up resources.
     * Implements DispatcherWaiter.cleanup().
     */
    cleanup(): void {
        if (this.cleanedUp) return
        console.log("[PipeWaiter] Cleaning up pipe resources")
        this.cleanedUp = true
        const pipeReadFile = this.pipeReadFile
        if (pipeReadFile) {
            pipeReadFile.close()
        }
        const pipeWriteFile = this.pipeWriteFile
        if (pipeWriteFile) {
            pipeWriteFile.close()
        }
        const pollfdBuffer = this.pollfdBuffer
        if (pollfdBuffer) {
            pollfdBuffer.close()
        }
        this.wakeupBuffer?.close()
        this.readBuffer?.close()
    }

    markWoken(value: boolean): void {
        this.woken = value
    }

    isWoken(): boolean {
        return this.woken
    }
}