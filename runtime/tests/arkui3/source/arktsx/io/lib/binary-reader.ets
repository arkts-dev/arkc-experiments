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

import { ByteStream, DataBuffer } from "./stream"

export class BinaryReader {
    private stream: ByteStream

    constructor(stream: ByteStream) {
        this.stream = stream
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        return this.stream.read(buffer, offset)
    }

    async close(): Promise<void> {
        // @SuppressWarnings("implicit-truthiness")
        if (this.stream) {
            this.stream.close()
        }
    }
}

/**
 * Adapts a BinaryReader back to ByteStream. Write operations throw.
 */
export class ReaderByteStream implements ByteStream {
    private reader: BinaryReader
    private closed: boolean = false

    constructor(reader: BinaryReader) {
        this.reader = reader
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        if (this.closed) return -1
        return this.reader.read(buffer, offset)
    }

    async write(_buffer: DataBuffer, _offset: int, _count: int): Promise<int> {
        throw new Error("ReaderByteStream does not support write operations")
    }

    async close(): Promise<void> {
        if (!this.closed) {
            this.closed = true
            await this.reader.close()
        }
    }
}
