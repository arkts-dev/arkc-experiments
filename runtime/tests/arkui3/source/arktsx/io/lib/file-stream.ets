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

import { File, OpenFlags, FileMode, Libc } from "arktsx.libc"
import { ByteStream, DataBuffer, DirectBuffer } from "./stream"
import { mapFileSync } from "./mmap"

/**
 * File stream implementing ByteStream interface for efficient file I/O.
 * Uses pointer-based read/write for DirectBuffer for maximum performance.
 */
export class FileStream implements ByteStream {
    private file: File
    private closed: boolean = false

    /**
     * Create a FileStream from an existing File instance.
     * The FileStream takes ownership of the File (will close it on close()).
     */
    constructor(file: File) {
        super()
        this.file = file
    }

    /**
     * Open a file and return a FileStream.
     * @param path File path
     * @param flags File open flags (e.g., OpenFlags.O_RDONLY, OpenFlags.O_WRONLY | OpenFlags.O_CREAT)
     * @param mode Optional file mode (permissions) when creating a file
     * @returns FileStream instance
     */
    static open(path: string, flags: int, mode?: int): FileStream {
        const file = File.open(path, flags, mode ?? 0)
        return new FileStream(file)
    }

    /**
     * Create a FileStream from an existing file descriptor.
     * The FileStream takes ownership of the file descriptor.
     * @param fd File descriptor
     * @returns FileStream instance
     */
    static fromFd(fd: int): FileStream {
        const file = File.fromFd(fd)
        return new FileStream(file)
    }

    /**
     * Read data from file into buffer.
     * Uses pointer-based read for DirectBuffer for optimal performance.
     * @param buffer Destination buffer
     * @param offset Offset in buffer to start writing
     * @returns Number of bytes read, 0 on EOF, or throws on error
     */
    async read(buffer: DataBuffer, offset: int): Promise<int> {
        if (this.closed) {
            throw new Error("FileStream is closed")
        }
        if (offset < 0 || offset >= buffer.length()) {
            throw new Error(`Offset ${offset} out of bounds [0, ${buffer.length()})`)
        }
        const capacity = buffer.length() - offset
        if (capacity <= 0) {
            return 0
        }

        if (buffer instanceof DirectBuffer) {
            // Use pointer-based read for maximum efficiency
            const bytesRead = this.file.readPointer(buffer.address() + offset, Int.toLong(capacity))
            if (bytesRead < 0) {
                throw new Error(`Read failed: ${Libc.strerror_current()}`)
            }
            return Long.toInt(bytesRead)
        } else {
            // Fall back to ArrayBuffer-based read
            const arrayBuffer = buffer.toArrayBuffer(offset, capacity)
            const bytesRead = this.file.read(arrayBuffer, Int.toLong(capacity))
            if (bytesRead < 0) {
                throw new Error(`Read failed: ${Libc.strerror_current()}`)
            }
            // Copy data back if needed (File.read modifies the ArrayBuffer directly)
            // For IOArrayBuffer, toArrayBuffer creates a slice, so we need to copy back
            if (bytesRead > 0) {
                const srcView = new Uint8Array(arrayBuffer, 0, Long.toInt(bytesRead))
                const dstView = new Uint8Array(buffer.asArrayBuffer(), offset, Long.toInt(bytesRead))
                dstView.set(srcView)
            }
            return Long.toInt(bytesRead)
        }
    }

    /**
     * Write data from buffer to file.
     * Uses pointer-based write for DirectBuffer for optimal performance.
     * @param buffer Source buffer
     * @param offset Offset in buffer to start reading
     * @param count Number of bytes to write
     * @returns Number of bytes written, or throws on error
     */
    async write(buffer: DataBuffer, offset: int, count: int): Promise<int> {
        if (this.closed) {
            throw new Error("FileStream is closed")
        }
        if (offset < 0 || offset >= buffer.length()) {
            throw new Error(`Offset ${offset} out of bounds [0, ${buffer.length()})`)
        }
        if (count < 0) {
            throw new Error(`Count ${count} must be non-negative`)
        }
        const available = buffer.length() - offset
        const toWrite = count > available ? available : count
        if (toWrite <= 0) {
            return 0
        }

        if (buffer instanceof DirectBuffer) {
            // Use pointer-based write for maximum efficiency
            const bytesWritten = this.file.writePointer(buffer.address() + offset, Int.toLong(toWrite))
            if (bytesWritten < 0) {
                throw new Error(`Write failed: ${Libc.strerror_current()}`)
            }
            return Long.toInt(bytesWritten)
        } else {
            // Fall back to ArrayBuffer-based write
            const arrayBuffer = buffer.toArrayBuffer(offset, toWrite)
            const bytesWritten = this.file.write(arrayBuffer, Int.toLong(toWrite))
            if (bytesWritten < 0) {
                throw new Error(`Write failed: ${Libc.strerror_current()}`)
            }
            return Long.toInt(bytesWritten)
        }
    }

    /**
     * Close the file stream.
     * After closing, read/write operations will throw.
     */
    async close(): Promise<void> {
        if (this.closed) {
            return
        }
        this.file.close()
        this.closed = true
    }

    /**
     * Get the underlying file descriptor.
     * Use with caution - the FileStream still owns the descriptor.
     */
    getFd(): int {
        return this.file.getFd()
    }

    /**
     * Get the underlying File instance.
     */
    getFile(): File {
        return this.file
    }
}

/**
 * Read entire file into a DirectBuffer by memory-mapping it (zero-copy).
 * The returned buffer's address() points at the mapped file pages; the mapping
 * is released (munmap) when the caller closes the buffer.
 * @param path File path
 * @returns DirectBuffer containing the file contents
 */
export function readFileToBuffer(path: string): DirectBuffer {
    return mapFileSync(path)
}

/**
 * Write DirectBuffer contents to file.
 * Creates or truncates the file.
 * @param path File path
 * @param buffer Data to write
 */
export function writeBufferToFile(path: string, buffer: DirectBuffer): void {
    const file = File.open(path, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
    try {
        let totalWritten = 0
        const size = buffer.length()
        while (totalWritten < size) {
            const bytesWritten = file.writePointer(buffer.address() + totalWritten, Int.toLong(size - totalWritten))
            if (bytesWritten <= 0) {
                throw new Error(`Write failed at offset ${totalWritten}`)
            }
            totalWritten += Long.toInt(bytesWritten)
        }
    } finally {
        file.close()
    }
}