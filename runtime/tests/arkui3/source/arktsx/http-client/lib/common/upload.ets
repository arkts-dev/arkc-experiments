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

import { DataBuffer, DirectBuffer, ByteStream } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { UploadSource } from "./types"


function min(x1: int, x2: int): int {
    return x1 < x2 ? x1 : x2
}

export function encodeStringToDataBuffer(str: string): DataBuffer {
    const result = new DirectBuffer(str.length * 4)
    const real = Libc.stringToData(str, result.address(), 0, result.length())
    result.shrink(real)
    return result
}

export class StringUploadSource implements UploadSource {
    private buffer: DataBuffer
    private position: int = 0
    private totalSize: int

    constructor(data: string) {
        this.buffer = encodeStringToDataBuffer(data)
        this.totalSize = this.buffer.length()
    }

    read(target: DataBuffer, offset: int): int {
        const remaining = this.totalSize - this.position
        if (remaining <= 0) {
            return 0
        }
        const bytesToCopy = min(remaining, target.length() - offset)
        if (bytesToCopy <= 0) {
            return 0
        }
        target.copyFrom(this.buffer, this.position, offset, bytesToCopy)
        this.position += bytesToCopy
        return bytesToCopy
    }

    size(): int {
        return this.totalSize
    }

    close(): void {
        this.buffer.close()
    }
}

export class BufferUploadSource implements UploadSource {
    private buffer: DataBuffer
    private position: int = 0

    constructor(buffer: DataBuffer) {
        this.buffer = buffer
    }

    read(target: DataBuffer, offset: int): int {
        const remaining = this.buffer.length() - this.position
        if (remaining <= 0) {
            return 0
        }
        const bytesToCopy = min(remaining, target.length() - offset)
        if (bytesToCopy <= 0) {
            return 0
        }
        target.copyFrom(this.buffer, this.position, offset, bytesToCopy)
        this.position += bytesToCopy
        return bytesToCopy
    }

    size(): int {
        return this.buffer.length()
    }

    close(): void {
        this.buffer.close()
    }
}

export class ByteStreamUploadSource implements UploadSource {
    private buffer: DataBuffer
    private position: int = 0
    private totalSize: int

    constructor(stream: ByteStream) {
        // Read entire stream into memory buffer
        this.buffer = this.readAll(stream)
        this.totalSize = this.buffer.length()
    }

    private readAll(stream: ByteStream): DataBuffer {
        const chunks: DataBuffer[] = []
        let totalSize = 0
        const chunkSize = 65536

        // TODO: implement async read loop
        // For now, return empty buffer
        console.warn("ByteStreamUploadSource not fully implemented")
        return new DirectBuffer(0)
    }

    read(target: DataBuffer, offset: int): int {
        const remaining = this.totalSize - this.position
        if (remaining <= 0) {
            return 0
        }
        const bytesToCopy = min(remaining, target.length() - offset)
        if (bytesToCopy <= 0) {
            return 0
        }
        target.copyFrom(this.buffer, this.position, offset, bytesToCopy)
        this.position += bytesToCopy
        return bytesToCopy
    }

    size(): int {
        return this.totalSize
    }

    close(): void {
        this.buffer.close()
    }
}

export function createUploadSource(source: string | DataBuffer | ByteStream): UploadSource {
    if (source instanceof string) {
        return new StringUploadSource(source)
    } else if (source instanceof DataBuffer) {
        return new BufferUploadSource(source)
    // @SuppressWarnings("constant-condition")
    } else if (source instanceof ByteStream) {
        return new ByteStreamUploadSource(source)
    } else {
        throw new Error(`Unsupported source type: ${typeof source}`)
    }
}
