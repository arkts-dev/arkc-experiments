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

import { File, Libc, OpenFlags, FileMode, Dir } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"
import { DirectBuffer, encodeStringToDirectBuffer } from "./stream"
import { mapFileSync } from "./mmap"

export function readFileSync(filePath: String): String {
    // Memory-map the file and decode its contents as UTF-8 (zero-copy read).
    const buffer = mapFileSync(filePath)
    const usedBytes = new OutI32()
    const result = buffer.decodeToString(0, buffer.length(), usedBytes)
    buffer.close()
    return result
}

/**
 * Read a file into a DirectBuffer (binary-safe, no encoding).
 * Caller is responsible for calling close() on the returned buffer.
 * @param filePath Path to the file to read
 * @returns DirectBuffer containing the file contents
 */
export function readFileBinarySync(filePath: string): DirectBuffer {
    return mapFileSync(filePath)
}

export function writeFileSync(filePath: String, content: String): String {
    return writeFileSyncMode(filePath, content,
        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
}

/**
 * Write with owner-only permissions (0600) — for credential/config files that
 * must not be group- or world-readable (e.g. persisted API keys).
 */
export function writeFileSyncPrivate(filePath: String, content: String): String {
    return writeFileSyncMode(filePath, content, FileMode.S_IRUSR | FileMode.S_IWUSR)
}

function writeFileSyncMode(filePath: String, content: String, mode: int): String {
    // Open file for writing, create if not exists, truncate
    let file = File.open(filePath, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC, mode)
    if (file.getFd() < 0) {
        let errmsg = Libc.strerror_current()
        throw new Error(`Failed to open file ${filePath} for writing: ${errmsg}`)
    }

    // Calculate maximum UTF-8 bytes needed (4 bytes per character)
    const maxBytes = content.length * 4
    let buffer = new DirectBuffer(maxBytes)

    let bytesWritten = encodeStringToDirectBuffer(content, buffer)
    if (bytesWritten < 0) {
        buffer.close()
        file.close()
        throw new Error(`UTF-8 encoding error for file ${filePath}`)
    }

    // Write the encoded bytes directly from native memory
    let actualWritten = file.writePointer(buffer.address(), bytesWritten)
    buffer.close()
    file.close()

    if (actualWritten < 0) {
        throw new Error(`Write error on file ${filePath}`)
    }
    if (actualWritten != bytesWritten) {
        throw new Error(`Partial write on file ${filePath}, wrote ${actualWritten} of ${bytesWritten} bytes`)
    }
    return content
}

/**
 * Write the first `length` bytes of a DirectBuffer to a file (binary-safe,
 * the counterpart of [readFileBinarySync]). Loops over partial writes; throws
 * on open failure or a short write.
 * @param filePath - Path to the file to create or truncate
 * @param buffer - Buffer whose contents are written
 * @param length - Number of bytes to write (default: the whole buffer)
 */
export function writeBinarySync(filePath: string, buffer: DirectBuffer, length: int = -1): void {
    const total = length < 0 ? buffer.length() : length
    const file = File.open(filePath,
        OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
    if (file.getFd() < 0) {
        throw new Error(`Failed to open file ${filePath} for writing: ${Libc.strerror_current()}`)
    }
    let written: int = 0
    while (written < total) {
        const bytesWritten = file.writePointer(buffer.address() + written, Int.toLong(total - written))
        if (bytesWritten <= 0) {
            break
        }
        written += Long.toInt(bytesWritten)
    }
    file.close()
    if (written != total) {
        throw new Error(`Partial write ${written}/${total} bytes to ${filePath}`)
    }
}

/**
 * Create a directory synchronously.
 * @param path - Directory path to create
 * @param mode - Optional permissions (default: 0o755)
 * @throws Error if directory cannot be created (except EEXIST)
 */
export function mkdirSync(path: String, mode: int = 0o755): void {
    const result = Dir.mkdir(path, mode)
    if (result < 0) {
        const errno = Libc.errno()
        // Ignore error if directory already exists (EEXIST = 17)
        if (errno !== 17) {
            const errmsg = Libc.strerror(errno)
            throw new Error(`Failed to create directory ${path}: ${errmsg}`)
        }
    }
}

/**
 * Check if a path exists synchronously.
 * @param path - Path to check
 * @returns true if path exists, false otherwise
 */
export function existsSync(path: String): boolean {
    const stat = Dir.stat(path)
    return stat.ino !== 0
}

/**
 * Ensure a directory exists, creating it if necessary.
 * @param path - Directory path to ensure exists
 * @param mode - Optional permissions (default: 0o755)
 * @throws Error if directory cannot be created (except EEXIST)
 */
export function ensureDirSync(path: String, mode: int = 0o755): void {
    // Check if directory already exists
    if (existsSync(path)) {
        return
    }
    // Create parent directories first
    const lastSlash = path.lastIndexOf("/")
    if (lastSlash > 0) {
        const parent = path.substring(0, lastSlash)
        if (parent.length > 0) {
            ensureDirSync(parent, mode)
        }
    }
    // Try to create directory, ignoring EEXIST error
    const result = Dir.mkdir(path, mode)
    if (result < 0) {
        const errno = Libc.errno()
        if (errno !== 17) {
            const errmsg = Libc.strerror(errno)
            throw new Error(`Failed to create directory ${path}: ${errmsg}`)
        }
    }
}
