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
import { pointer, nullptr, InteropNativeModule, Finalizable } from '@koalaui/interop'
import { Libc } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"

function min(x1: int, x2: int): int {
    return x1 < x2 ? x1 : x2
}

/**
 * Encode a string into a DirectBuffer using UTF-8.
 * @param str String to encode
 * @param buffer DirectBuffer to write into (caller must ensure sufficient capacity)
 * @returns Number of bytes written, or negative on error
 */
export function encodeStringToDirectBuffer(str: string, buffer: DirectBuffer): int {
    return Libc.stringToData(str, buffer.address(), 0, buffer.length())
}

export abstract class DataBuffer {
    abstract close(): void
    abstract length(): int
    abstract toArrayBuffer(offset?: int, length?: int): ArrayBuffer
    abstract asArrayBuffer(): ArrayBuffer
    abstract copyFrom(source: DataBuffer, sourceOffset: int, destinationOffset: int, length: int): void
    abstract readInt8(offset: int): int
    abstract writeInt8(offset: int, value: int): void
    abstract readInt16(offset: int): int
    abstract writeInt16(offset: int, value: int): void
    abstract readInt32(offset: int): int
    abstract writeInt32(offset: int, value: int): void
    abstract shrink(newLength: int): void
    /**
     * Copy the whole buffer into a ValueArray<byte>.
     */
    toByteArray(): ValueArray<byte> {
        const length = this.length()
        const result = new ValueArray<byte>(length)
        for (let i = 0; i < length; i++) {
            result[i] = this.readInt8(i).toByte()
        }
        return result
    }
    /**
     * Decode buffer contents to a UTF-8 string.
     * @param offset Byte offset within buffer
     * @param length Number of bytes to decode
     * @param usedBytes Output: receives the number of bytes actually consumed
     * @returns Decoded string
     */
    abstract decodeToString(offset: int, length: int, usedBytes: OutI32): string
    /**
     * Dump buffer contents in hex format.
     * @param offset Starting offset (default 0)
     * @param length Number of bytes to dump (default to end of buffer)
     * @returns Hex dump string with offset, hex bytes, and ASCII representation
     */
    dumpHex(offset?: int, length?: int): string {
        const start = offset ?? 0
        let end: int
        if (length === undefined) {
            end = this.length()
        } else {
            end = start + length
            if (end > this.length()) end = this.length()
        }
        if (start >= end) return ""
        const bytes = end - start
        const bytesPerLine = 16
        let result = ""
        for (let i = 0; i < bytes; i += bytesPerLine) {
            const lineStart = start + i
            const lineEnd = lineStart + (bytesPerLine < bytes - i ? bytesPerLine : bytes - i)
            // offset column
            result += lineStart.toString(16).padStart(8, '0') + '  '
            // hex bytes
            for (let j = lineStart; j < lineEnd; j++) {
                const b = this.readInt8(j)
                const byteValue = b & 0xFF
                result += byteValue.toString(16).padStart(2, '0') + ' '
                if (j - lineStart === 7) result += ' ' // extra space after 8 bytes
            }
            // fill remaining spaces if line incomplete
            if (lineEnd - lineStart < bytesPerLine) {
                const missing = bytesPerLine - (lineEnd - lineStart)
                for (let j = 0; j < missing; j++) {
                    result += '   '
                    if (j === 7 - (lineEnd - lineStart) && missing > 8) result += ' ' // extra space alignment
                }
            }
            result += ' '
            // ASCII representation
            for (let j = lineStart; j < lineEnd; j++) {
                const b = this.readInt8(j)
                const byteValue = b & 0xFF
                if (byteValue >= 32 && byteValue <= 126) {
                    result += String.fromCharCode(byteValue)
                } else {
                    result += '.'
                }
            }
            result += '\n'
        }
        return result
    }
}

/*
Buffer backed by native memory with a stable pointer address.

Designed for efficient interop with native code. The pointer never
changes during the buffer's lifetime. Can wrap existing native memory
or allocate new memory. Used in [ApplicationOptions.iconData] to pass
window icon data to the native layer.

See also: [ApplicationOptions.iconData], [Finalizable]
*/
export class DirectBuffer extends DataBuffer {
    private data: pointer
    private _length: int    // Size of used data
    private ownData: boolean
    private owner?: Finalizable

    /**
     * Wrap existing native memory. Caller retains ownership.
     * @param data Pointer to native memory
     * @param length Size of memory region
     * @param owner Optional Finalizable whose close() is called when buffer is closed
     */
    constructor(data: pointer, length: int, owner?: Finalizable) {
        super()
        this.data = data
        this._length = length
        this.ownData = false
        this.owner = owner
    }

    /**
     * Allocate new native memory. This buffer takes ownership.
     * @param length Size to allocate
     */
    constructor(length: int) {
        super()
        this.data = InteropNativeModule._Malloc(length)
        this._length = length
        this.ownData = true
    }

    close(): void {
        if (this.data != nullptr && this.ownData) {
            InteropNativeModule._Free(this.data)
        }
        if (this.owner != null) {
            this.owner!.close()
            this.owner = undefined
        }
        this.data = nullptr
        this._length = 0
    }

    /**
     * Relinquish ownership of the underlying native memory without freeing it.
     * Returns the pointer; the caller assumes responsibility for freeing it.
     * After release, close() is a no-op and the buffer is empty.
     */
    release(): pointer {
        const ptr = this.data
        this.data = nullptr
        this.ownData = false
        this.owner = undefined
        this._length = 0
        return ptr
    }

    length(): int {
        return this._length
    }

    toArrayBuffer(offset?: int, length?: int): ArrayBuffer {
        if (this.data != nullptr) {
            const realOffset = (offset ?? 0)
            const len = length ?? (this._length - realOffset)
            if (realOffset < 0 || len < 0 || realOffset + len > this._length) {
                console.log(`[ArrayBuffer] BAD toArrayBuffer _len=${this._length} off=${realOffset} len=${len}`)
            }
            return Libc.dataToArrayBuffer(this.data, realOffset, len)
        } else {
            return new ArrayBuffer(0)
        }
    }
    asArrayBuffer(): ArrayBuffer {
        return this.toArrayBuffer(0, this._length)
    }

    address(): pointer {
        return this.data
    }

    decodeToString(offset: int, length: int, usedBytes: OutI32): string {
        return Libc.directBufferToString(this.data, this._length, offset, length, usedBytes)
    }

    private setLength(length: int): void {
        this._length = length
    }

    /**
     * Shrink the size without changing the pointer address.
     * Pointer always stays valid and never reallocates.
     * @param newLength New length (must be <= current length)
     */
    shrink(newLength: int): void {
        if (newLength < 0) {
            throw new Error(`shrink: newLength ${newLength} is negative`)
        }
        if (newLength > this._length) {
            throw new Error(`shrink: newLength ${newLength} exceeds current length ${this._length}`)
        }
        if (newLength === this._length) {
            return  // Already the correct size
        }
        // TODO:
        //   Call Libc.realloc to actually shrink the allocated memory and free the unused portion without changing the pointer address.
        //   For now we just update the length field to logically shrink the buffer.
        this.setLength(newLength)
    }

    copyFrom(source: DataBuffer, sourceOffset: int, destinationOffset: int, length: int): void {
        // Validate inputs
        if (length <= 0) {
            return
        }
        if (destinationOffset < 0) {
            destinationOffset = 0
        }
        if (destinationOffset >= this.length()) {
            return  // Nothing to copy
        }
        if (sourceOffset < 0) {
            sourceOffset = 0
        }
        if (sourceOffset >= source.length()) {
            return  // Nothing to copy
        }

        // Calculate available space in destination (guaranteed non-negative)
        const destAvailable = this.length() - destinationOffset
        // Calculate available data in source (guaranteed non-negative)
        const sourceAvailable = source.length() - sourceOffset
        // Length to copy is minimum of requested length and both availabilities
        const copyLength = min(length, min(destAvailable, sourceAvailable))

        if (copyLength <= 0) {
            return
        }

        if (source instanceof DirectBuffer) {
            Libc.memoryCopy(this.address() + destinationOffset, copyLength, source.address() + sourceOffset, copyLength)
        } else {
            Libc.bufferCopy(this.address() + destinationOffset, copyLength, source.asArrayBuffer(), sourceOffset, copyLength)
        }
    }

    readInt8(offset: int): int {
        if (offset < 0 || offset >= this.length()) throw new Error(`Out of bounds access`)
        return Libc.bufferReadI8(this.address(), offset)
    }
    writeInt8(offset: int, value: int): void {
        if (offset < 0 || offset >= this.length()) throw new Error(`Out of bounds access`)
        Libc.bufferWriteI8(this.address(), offset, value)
    }
    readInt16(offset: int): int {
        if (offset < 0 || offset + 1 >= this.length()) throw new Error(`Out of bounds access`)
        return Libc.bufferReadI16(this.address(), offset)
    }
    writeInt16(offset: int, value: int): void {
        if (offset < 0 || offset + 1 >= this.length()) throw new Error(`Out of bounds access`)
        Libc.bufferWriteI16(this.address(), offset, value)
    }
    readInt32(offset: int): int {
        if (offset < 0 || offset + 3 >= this.length()) throw new Error(`Out of bounds access`)
        return Libc.bufferReadI32(this.address(), offset)
    }
    writeInt32(offset: int, value: int): void {
        if (offset < 0 || offset + 3 >= this.length()) throw new Error(`Out of bounds access`)
        Libc.bufferWriteI32(this.address(), offset, value)
    }
    readFloat32(offset: int): float {
        if (offset < 0 || offset + 3 >= this.length()) throw new Error(`Out of bounds access`)
        return Libc.bufferReadF32(this.address(), offset)
    }
    writeFloat32(offset: int, value: float): void {
        if (offset < 0 || offset + 3 >= this.length()) throw new Error(`Out of bounds access`)
        Libc.bufferWriteF32(this.address(), offset, value)
    }
    readFloat64(offset: int): double {
        if (offset < 0 || offset + 7 >= this.length()) throw new Error(`Out of bounds access`)
        return Libc.bufferReadF64(this.address(), offset)
    }
    writeFloat64(offset: int, value: double): void {
        if (offset < 0 || offset + 7 >= this.length()) throw new Error(`Out of bounds access`)
        Libc.bufferWriteF64(this.address(), offset, value)
    }

    /**
     * Concatenate multiple DirectBuffer chunks into a single DirectBuffer.
     * Allocates a new buffer sized to hold all data and copies chunks into it.
     * @param buffers Array of DirectBuffer chunks to concatenate
     * @returns New DirectBuffer containing concatenated data
     */
    static concat(buffers: DirectBuffer[]): DirectBuffer {
        if (buffers.length === 0) {
            return new DirectBuffer(0)
        }

        // Calculate total size
        let totalSize: int = 0
        for (let i = 0; i < buffers.length; i++) {
            totalSize += buffers[i].length()
        }

        // Create new buffer with total size
        const result = new DirectBuffer(totalSize)

        // Copy all chunks sequentially
        let offset: int = 0
        for (let i = 0; i < buffers.length; i++) {
            const chunk = buffers[i]
            if (chunk.length() > 0) {
                Libc.memoryCopy(result.address() + offset, chunk.length(), chunk.address(), chunk.length())
                offset += chunk.length()
            }
        }

        return result
    }

}


export class IOArrayBuffer extends DataBuffer {
    private buffer: ArrayBuffer | undefined
    private view: Uint8Array | undefined

    constructor(data: pointer, size: int) {
        super()
        this.buffer = Libc.dataToArrayBuffer(data, 0, size)
        this.view = new Uint8Array(this.buffer!)
    }

    constructor(size: int) {
        super()
        this.buffer = new ArrayBuffer(size)
        this.view = new Uint8Array(this.buffer!)
    }

    close(): void {
        this.buffer = undefined
        this.view = undefined
    }

    length(): int {
        return this.buffer?.byteLength ?? 0
    }

    toArrayBuffer(offset?: int, length?: int): ArrayBuffer {
        if (this.buffer != undefined) {
            const start = offset ?? 0
            let end: int
            if (length === undefined) {
                end = this.buffer!.byteLength
            } else {
                end = start + length
            }
            // Clamp to valid range
            if (start < 0) {
                throw new Error(`toArrayBuffer: start offset ${start} is negative`)
            }
            if (end < start) {
                throw new Error(`toArrayBuffer: end ${end} < start ${start}`)
            }
            if (end > this.length()) {
                end = this.length()
            }
            if (start > this.length()) {
                return new ArrayBuffer(0)
            }
            return this.buffer!.slice(start, end)
        } else {
            return new ArrayBuffer(0)
        }
    }

    asArrayBuffer(): ArrayBuffer {
        return this.buffer!
    }

    decodeToString(offset: int, length: int, usedBytes: OutI32): string {
        return Libc.bufferToString(this.toArrayBuffer(offset, length), 0, length, usedBytes)
    }

    shrink(newLength: int): void {
        if (newLength < 0) {
            throw new Error(`shrink: newLength ${newLength} is negative`)
        }
        if (newLength > this.length()) {
            throw new Error(`shrink: newLength ${newLength} exceeds current length ${this.length()}`)
        }
        if (newLength === this.length()) {
            return  // Already the correct size
        }
        // Create new smaller buffer and copy data
        const newBuffer = new ArrayBuffer(newLength)
        const newView = new Uint8Array(newBuffer)
        newView.set(this.view!.subarray(0, newLength))
        this.buffer = newBuffer
        this.view = newView
    }

    copyFrom(source: DataBuffer, sourceOffset: int, destinationOffset: int, length: int): void {
        // Validate inputs
        if (length <= 0) {
            return
        }
        if (destinationOffset < 0 || destinationOffset >= this.length()) {
            throw new Error(`copyFrom: destinationOffset ${destinationOffset} out of bounds [0, ${this.length()})`)
        }
        if (destinationOffset + length > this.length()) {
            throw new Error(`copyFrom: destination range [${destinationOffset}, ${destinationOffset + length}) exceeds buffer length ${this.length()}`)
        }

        if (source instanceof IOArrayBuffer) {
            // Validate source offsets
            if (sourceOffset < 0 || sourceOffset >= source.length()) {
                throw new Error(`copyFrom: sourceOffset ${sourceOffset} out of bounds [0, ${source.length()})`)
            }
            if (sourceOffset + length > source.length()) {
                // Clamp length to available source data
                length = source.length() - sourceOffset
                if (length <= 0) return
            }
            this.view!.set(source.view!.subarray(sourceOffset, sourceOffset + length), destinationOffset)
        } else {
            // For other DataBuffer types, get ArrayBuffer slice and create view
            const sourceBuffer = source.toArrayBuffer(sourceOffset, length)
            if (sourceBuffer.byteLength <= 0) {
                return
            }
            this.view!.set(new Uint8Array(sourceBuffer), destinationOffset)
        }
    }
    readInt8(offset: int): int {
        return this.view!.at(offset)!.toInt()
    }
    writeInt8(offset: int, value: int): void {
        this.view![offset] = value
    }
    readInt16(offset: int): int {
        const b1 = this.view!.at(offset)!.toInt()
        const b2 = this.view!.at(offset + 1)!.toInt()
        return b1 | (b2 << 8)
    }
    writeInt16(offset: int, value: int): void {
        const b1 = value & 0xff
        const b2 = (value >> 8) & 0xff
        this.view![offset] = b1
        this.view![offset + 1] = b2
    }
    readInt32(offset: int): int {
        const b1 = this.view!.at(offset)!.toInt()
        const b2 = this.view!.at(offset + 1)!.toInt()
        const b3 = this.view!.at(offset + 2)!.toInt()
        const b4 = this.view!.at(offset + 3)!.toInt()
        return b1 | (b2 << 8) | (b2 << 16) | (b3 << 24)
    }
    writeInt32(offset: int, value: int): void {
        const b1 = value & 0xff
        const b2 = (value >> 8) & 0xff
        const b3 = (value >> 16) & 0xff
        const b4 = (value >> 24) & 0xff
        this.view![offset] = b1
        this.view![offset + 1] = b2
        this.view![offset + 2] = b3
        this.view![offset + 3] = b4
    }
}

export interface ByteStream {
    read(buffer: DataBuffer, offset: int): Promise<int>
    write(buffer: DataBuffer, offset: int, count: int): Promise<int>
    close(): Promise<void>
}

export interface Reader<T> {
    read(): Promise<T | undefined>
    close(): void
}

export interface PushSink<T> {
    onNext(item: T): void
    onDone(): void
    onError(e: Error): void
}

export interface PushReader<T> {
    start(sink: PushSink<T>): void
    close(): void
}

export class StringReader implements Reader<string>{
    private stream: ByteStream
    private buffer = new DirectBuffer(4096)
    private offset: int = 0
    private usedBytes = new OutI32()
    static debug: boolean = false

    constructor(stream: ByteStream) {
        this.stream = stream
    }

    async read(): Promise<string | undefined> {
        if (StringReader.debug) console.log(`[StringReader] read called, offset=${this.offset}, buffer.length=${this.buffer.length()}`)
        const read = await this.stream.read(this.buffer, this.offset)
        if (StringReader.debug) console.log(`[StringReader] stream.read returned ${read}`)
        if (read > 0) {
            this.offset += read
            if (StringReader.debug) console.log(`[StringReader] offset increased to ${this.offset}`)
        } else {
            // EOF or error
            if (StringReader.debug) console.log(`[StringReader] EOF or error, read=${read}`)
            return undefined
            }
        // If no data accumulated, return undefined to signal EOF
        if (this.offset === 0) {
            if (StringReader.debug) console.log(`[StringReader] offset=0, returning undefined`)
            return Promise.resolve(undefined)
        }
        this.usedBytes = new OutI32()
        const result = this.buffer.decodeToString(0, this.offset, this.usedBytes)
        let used = this.usedBytes.get()
        let remains = this.offset - used
        if (StringReader.debug) console.log(`[StringReader] conversion: used=${used}, remains=${remains}, result.length=${result.length}`)
        // If no bytes were consumed but we have data, we cannot make progress.
        // Skip the first byte to avoid infinite loop.
        if (used == 0 && remains > 0) {
            if (StringReader.debug) console.log(`[StringReader] WARNING: used=0 but remains=${remains}, skipping first byte`)
            used = 1
            remains = this.offset - used
        }
        this.offset = remains
        if (remains > 0) {
            if (StringReader.debug) console.log(`[StringReader] shifting buffer, remains=${remains}`)
            Libc.memoryCopy(this.buffer.address(), remains, this.buffer.address() + used, remains)
        }
        if (StringReader.debug) console.log(`[StringReader] returning string length=${result.length}`)
        return Promise.resolve(result)
    }

    close(): void {
        this.buffer.close()
    }
}

export interface Writer<T> {
    write(item: T): Promise<int>
    close(): void
}


export class StringWriter implements Writer<string> {
    private stream: ByteStream
    private buffer: DirectBuffer

    constructor(stream: ByteStream, bufferSize: int = 4096) {
        this.stream = stream
        this.buffer = new DirectBuffer(bufferSize)
    }

    private ensureCapacity(requiredCapacity: int): void {
        if (requiredCapacity <= this.buffer.length()) {
            return
        }
        // Allocate new buffer with enough space
        this.buffer.close()
        this.buffer = new DirectBuffer(requiredCapacity)
    }

    async write(str: string): Promise<int> {
        // Maximum UTF-8 bytes is 4 per character
        const maxBytesNeeded = str.length * 4
        this.ensureCapacity(maxBytesNeeded)

        const bytesWritten = encodeStringToDirectBuffer(str, this.buffer)
        if (bytesWritten <= 0) {
            return 0
        }
        // Write bytes to stream, handling partial writes
        let totalWritten = 0
        let offset = 0
        while (totalWritten < bytesWritten) {
            const written = await this.stream.write(this.buffer, offset, bytesWritten - totalWritten)
            if (written <= 0) {
                break // Stream error or closed
            }
            totalWritten += written
            offset += written
        }
        return totalWritten
    }

    close(): void {
        this.buffer.close()
    }
}

export class JSONWriter implements Writer<jsonx.JsonElement> {
    private stream: ByteStream
    private stringWriter: StringWriter

    constructor(stream: ByteStream, bufferSize: int = 4096) {
        this.stream = stream
        this.stringWriter = new StringWriter(stream, bufferSize)
    }

    async write(element: jsonx.JsonElement): Promise<int> {
        // Convert JSON element to string
        const jsonString = JSON.stringify(element)
        // Write string via StringWriter
        return await this.stringWriter.write(jsonString)
    }

    async writeObject(obj: object): Promise<int> {
        // Convert plain object to JSON string
        const jsonString = JSON.stringify(obj)
        return await this.stringWriter.write(jsonString)
    }

    close(): void {
        this.stringWriter.close()
    }
}

// BufferedChunkReader implements Reader<string> with manual chunk feeding
// Used to feed chunks from an external source (like HTTP response) into a reader chain
export class BufferedChunkReader implements Reader<string> {
    private chunks: string[] = []
    private pendingResolve: ((chunk: string | undefined) => void) | undefined = undefined
    private eofReached: boolean = false

    // Add a chunk to the buffer (undefined signals EOF, empty string is valid data)
    addChunk(chunk: string | undefined): void {
        if (this.eofReached) {
            return  // Already EOF, ignore further chunks
        }
        if (chunk === undefined) {
            this.eofReached = true
        }
        if (this.pendingResolve !== undefined) {
            const resolve = this.pendingResolve!
            this.pendingResolve = undefined
            resolve(chunk)  // undefined for EOF, string (maybe empty) for data
        } else {
            if (chunk !== undefined) {
                this.chunks.push(chunk)  // empty string is allowed
            }
        }
    }

    async read(): Promise<string | undefined> {
        if (this.chunks.length > 0) {
            return Promise.resolve(this.chunks.shift()!)
        }
        if (this.eofReached) {
            return Promise.resolve(undefined)  // EOF signaled
        }
        // Wait for chunk to be added
        return new Promise<string | undefined>((resolve) => {
            this.pendingResolve = resolve
        })
    }

    // Get current chunk count (for debugging)
    getQueueLength(): int {
        return this.chunks.length
    }

    close(): void {
        this.eofReached = true
        this.chunks = []
        if (this.pendingResolve !== undefined) {
            const resolve = this.pendingResolve!
            this.pendingResolve = undefined
            resolve(undefined)
        }
    }
}

// JSONSSEReader implements Reader<jsonx.JsonElement> and parses SSE stream.
// Each SSE event produces one JSON element. No accumulation across lines.
export class JSONSSEReader implements Reader<jsonx.JsonElement> {
    private source: Reader<string>  // StringReader providing raw chunks
    private rawBuffer: string = ""  // Raw character buffer for line splitting

    constructor(source: Reader<string>) {
        this.source = source
    }

    // Try to parse JSON data, handling corruption where "data:" appears inside
    private tryParseData(data: string): jsonx.JsonElement | undefined {
        try {
            const element = JSON.parseJsonElement(data)
            return element
        } catch (e) {
            return undefined
        }
    }

    // Process a line from SSE stream
    private processLine(line: string): jsonx.JsonElement | undefined {
        if (line.length === 0) {
            return undefined
        }

        if (line.startsWith('data:')) {
            // Remove 'data:' prefix and trim leading whitespace
            const afterPrefix = line.substring(5)
            const element = this.tryParseData(afterPrefix)
            if (element !== undefined) {
                return element
            } else {
            }
        } else {
        }
        return undefined
    }

    eof: boolean = false

    async read(): Promise<jsonx.JsonElement | undefined> {
        while (true) {
            // Try to extract lines from rawBuffer
            if (this.rawBuffer.length > 0) {
                const newlinePos = this.rawBuffer.indexOf('\n\n')
                if (newlinePos >= 0) {
                    // Extract line (excluding newline)
                    let rawLine = this.rawBuffer.substring(0, newlinePos)
                    // Remove processed part from rawBuffer
                    if (newlinePos + 2 < this.rawBuffer.length) {
                        this.rawBuffer = this.rawBuffer.substring(newlinePos + 2)
                    } else {
                        this.rawBuffer = ""
                    }
                    const element = this.processLine(rawLine)
                    if (element !== undefined) {
                        return Promise.resolve(element)
                    }
                }
            }

            if (this.eof) {
                // Drain any leftover bytes without a '\n\n' delimiter (a non-SSE
                // response body, e.g. an error JSON). Otherwise the loop below
                // spins forever: source.read() returns undefined (EOF) but the
                // buffer is never emptied.
                this.rawBuffer = ""
                return Promise.resolve(undefined)
            }
            const chunk = await this.source.read()
            if (chunk == undefined) {
                this.eof = true
                continue
            }
            // Add chunk to rawBuffer
            this.rawBuffer += chunk
        }
    }

    close(): void {
        this.source.close()
        this.rawBuffer = ""
        this.eof = true
    }
}

// JsonAccumulatingReader implements Reader<jsonx.JsonElement> and accumulates string chunks
// until a complete JSON element can be parsed.
// Useful for streaming JSON over chunked transports where JSON boundaries are not delimited.
export class JsonAccumulatingReader implements Reader<jsonx.JsonElement>, PushReader<jsonx.JsonElement> {
    private source: Reader<string>  // Source of string chunks
    private buffer: string = ""
    private eof: boolean = false
    private readCallCount: int = 0

    constructor(source: Reader<string>) {
        this.source = source
    }

    private static isPossiblyCompleteJson(buffer: string): boolean {
        if (buffer.length === 0) return false
        const first = buffer[0]
        if (first !== '{' && first !== '[') return false
        const last = buffer[buffer.length - 1]
        if (last !== '}' && last !== ']') return false

        let insideString = false
        let escapeNext = false
        let braceCount = 0
        let bracketCount = 0

        for (let i = 0; i < buffer.length; i++) {
            const ch = buffer[i]
            if (escapeNext) {
                escapeNext = false
                continue
            }
            if (ch === '\\') {
                escapeNext = true
                continue
            }
            if (ch === '"') {
                insideString = !insideString
                continue
            }
            if (insideString) continue

            if (ch === '{') braceCount++
            else if (ch === '}') braceCount--
            else if (ch === '[') bracketCount++
            else if (ch === ']') bracketCount--
        }

        return braceCount === 0 && bracketCount === 0 && !insideString
    }

    private static findCompleteJsonPrefix(buffer: string): int {
        // Skip leading whitespace
        let start = 0
        while (start < buffer.length && (buffer[start] === ' ' || buffer[start] === '\t' || buffer[start] === '\n' || buffer[start] === '\r')) {
            start++
        }
        if (start >= buffer.length) return -1
        const first = buffer[start]
        if (first !== '{' && first !== '[') {
            // Not an object or array - cannot handle other JSON value types
            return -1
        }
        let stack: string[] = []
        let insideString = false
        let escapeNext = false
        for (let i = start; i < buffer.length; i++) {
            const ch = buffer[i]
            if (escapeNext) {
                escapeNext = false
                continue
            }
            if (ch === '\\') {
                escapeNext = true
                continue
            }
            if (ch === '"') {
                insideString = !insideString
                continue
            }
            if (insideString) continue
            if (ch === '{' || ch === '[') {
                stack.push(ch)
            } else if (ch === '}') {
                if (stack.length === 0 || stack[stack.length - 1] !== '{') {
                    // Mismatch
                    return -1
                }
                stack.pop()
            } else if (ch === ']') {
                if (stack.length === 0 || stack[stack.length - 1] !== '[') {
                    return -1
                }
                stack.pop()
            }
            if (stack.length === 0) {
                // Found complete JSON value
                return i + 1
            }
        }
        return -1 // incomplete
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        const callId = ++this.readCallCount
        while (true) {
            // Try to extract a complete JSON prefix from buffer
            if (this.buffer.length > 0) {
                const prefixLen = JsonAccumulatingReader.findCompleteJsonPrefix(this.buffer)
                if (prefixLen > 0) {
                    const jsonStr = this.buffer.substring(0, prefixLen)
                    try {
                        const element = JSON.parseJsonElement(jsonStr)
                        this.buffer = this.buffer.substring(prefixLen)
                        return element
                    } catch (e) {
                        // Should not happen if findCompleteJsonPrefix is correct
                        // Remove the problematic prefix and continue
                        console.error(`[JsonAccumulatingReader#${callId}] parse failed: ${e}`)
                        this.buffer = this.buffer.substring(prefixLen)
                        continue
                    }
                }
            }

            if (this.eof) {
                // No more data, try to parse whatever remains (maybe incomplete)
                if (this.buffer.length > 0) {
                    try {
                        const element = JSON.parseJsonElement(this.buffer)
                        this.buffer = ""
                        return element
                    } catch (e) {
                        this.buffer = ""
                    }
                }
                return undefined
            }

            // Read next content string from source
            const content = await this.source.read()
            if (content === undefined) {
                this.eof = true
                continue
            }

            this.buffer += content
        }
    }

    close(): void {
        this.source.close()
        this.buffer = ""
        this.eof = true
    }

    private pushRunning: boolean = false

    start(sink: PushSink<jsonx.JsonElement>): void {
        if (this.pushRunning) {
            sink.onError(new Error("Push reader already started"))
            return
        }
        this.pushRunning = true
        this.pushLoop(sink)
    }

    private async pushLoop(sink: PushSink<jsonx.JsonElement>): Promise<void> {
        try {
            while (!this.eof) {
                // Drain ALL complete JSON objects from buffer
                while (this.buffer.length > 0) {
                    const prefixLen = JsonAccumulatingReader.findCompleteJsonPrefix(this.buffer)
                    if (prefixLen <= 0) break
                    const jsonStr = this.buffer.substring(0, prefixLen)
                    this.buffer = this.buffer.substring(prefixLen)
                    try {
                        const element = JSON.parseJsonElement(jsonStr)
                        sink.onNext(element)
                    } catch (e) {
                        // skip malformed
                    }
                }

                // Read next chunk from source
                const content = await this.source.read()
                if (content === undefined) {
                    this.eof = true
                    break
                }
                this.buffer += content
            }

            // Try remaining buffer at EOF
            if (this.buffer.length > 0) {
                try {
                    const element = JSON.parseJsonElement(this.buffer)
                    this.buffer = ""
                    sink.onNext(element)
                } catch (e) {
                    this.buffer = ""
                }
            }

            sink.onDone()
        } catch (e) {
            sink.onError(e as Error)
        } finally {
            this.pushRunning = false
        }
    }
}
// MonitoringJsonReader implements Reader<jsonx.JsonElement> and calls a callback
// for each element read (including undefined on EOF).
// Useful for side-effects like logging, metrics, or UI updates.
export class MonitoringJsonReader implements Reader<jsonx.JsonElement> {
    private source: Reader<jsonx.JsonElement>
    private onDataRead: (value: jsonx.JsonElement | undefined) => void
    private closed: boolean = false

    constructor(source: Reader<jsonx.JsonElement>, onDataRead: (value: jsonx.JsonElement | undefined) => void) {
        this.source = source
        this.onDataRead = onDataRead
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        if (this.closed) {
            return undefined
        }
        const element = await this.source.read()
        this.onDataRead(element)
        return element
    }

    close(): void {
        if (this.closed) {
            return
        }
        this.closed = true
        this.source.close()
    }
}

// MonitoringWriter implements Writer<T> and calls a callback
// for each item written.
// Useful for side-effects like logging, metrics, or UI updates.
export class MonitoringWriter<T> implements Writer<T> {
    private source: Writer<T>
    private onDataWrite: (value: T) => void
    private closed: boolean = false

    constructor(source: Writer<T>, onDataWrite: (value: T) => void) {
        this.source = source
        this.onDataWrite = onDataWrite
    }

    async write(item: T): Promise<int> {
        if (this.closed) {
            return -1
        }
        this.onDataWrite(item)
        return await this.source.write(item)
    }

    close(): void {
        if (this.closed) {
            return
        }
        this.closed = true
        this.source.close()
    }
}

/**
 * Reader implementation that yields items from a string array.
 * Useful for testing and mock data scenarios.
 */
export class StringArrayReader implements Reader<string> {
    private items: string[]
    private index: int = 0

    constructor(items: string[]) {
        this.items = items
    }

    async read(): Promise<string | undefined> {
        // Yield to allow async behavior
        await Promise.resolve()

        if (this.index >= this.items.length) {
            return undefined
        }
        const item = this.items[this.index]
        this.index++
        return item
    }

    close(): void {
        // No resources to clean up
    }
}

export interface InteractiveStream extends Reader<jsonx.JsonElement>, Writer<jsonx.JsonElement> {
    close(): void
}

export class InteractiveStreamPipe implements InteractiveStream {
    private reader: Reader<jsonx.JsonElement>
    private writer: Writer<jsonx.JsonElement>

    constructor(reader: Reader<jsonx.JsonElement>, writer: Writer<jsonx.JsonElement>) {
        this.reader = reader
        this.writer = writer
    }

    close(): void {
        this.reader.close()
        this.writer.close()
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        return this.reader.read()
    }

    async write(element: jsonx.JsonElement): Promise<int> {
        return this.writer.write(element)
    }
}

export interface InteractiveStreamFactory {
    create(query: string): Promise<InteractiveStream>
    createText(query: string): Promise<Reader<string>>
}
