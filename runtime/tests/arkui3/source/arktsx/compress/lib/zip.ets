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

import { pointer } from "@koalaui/interop"
import { DirectBuffer, encodeStringToDirectBuffer, ByteStream, Reader } from "arktsx.io"
import { File, Libc } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"
import { Compress, WindowBits } from "./generated"

// ZIP container format (PKWARE APPNOTE.TXT). All multi-byte fields are
// little-endian; entry names are UTF-8 (general purpose bit 11 set).
const LOCAL_HEADER_SIGNATURE: int = 0x04034b50
const CENTRAL_HEADER_SIGNATURE: int = 0x02014b50
const EOCD_SIGNATURE: int = 0x06054b50
export const METHOD_STORE: int = 0
export const METHOD_DEFLATE: int = 8
const GPBF_UTF8: int = 0x0800
const VERSION_NEEDED: int = 20
// Field limits of the classic (non-ZIP64) format: name length and entry count
// are u16, offsets and sizes are u32, and buffer allocations must additionally
// stay inside the positive `int` range for DirectBuffer.
const MAX_NAME_BYTES: int = 0xFFFF
const MAX_ENTRY_COUNT: int = 0xFFFF
const MAX_U32: long = 0xFFFFFFFF
const MAX_BUFFER_SIZE: long = 0x7FFFFFFF
// Default per-entry uncompressed-size cap accepted by ZipReader. It bounds the
// allocation a single central-directory field can request before any CRC or
// content check runs (zip-bomb guard); pass a larger limit to the constructor
// when reading known-good huge archives. A size that passes validation but
// exceeds available memory still aborts in the allocator — that is runtime-wide
// DirectBuffer behavior, not something this package can intercept.
const DEFAULT_MAX_ENTRY_SIZE: long = (1024 * 1024 * 1024).toLong()

function putU16(buf: DirectBuffer, offset: int, value: int): void {
    buf.writeInt8(offset, value & 0xFF)
    buf.writeInt8(offset + 1, (value >>> 8) & 0xFF)
}

function putU32(buf: DirectBuffer, offset: int, value: long): void {
    buf.writeInt8(offset, (value & 0xFF).toInt())
    buf.writeInt8(offset + 1, ((value >> 8) & 0xFF).toInt())
    buf.writeInt8(offset + 2, ((value >> 16) & 0xFF).toInt())
    buf.writeInt8(offset + 3, ((value >> 24) & 0xFF).toInt())
}

function getU16(data: DirectBuffer, offset: int): int {
    return (data.readInt8(offset) & 0xFF) | ((data.readInt8(offset + 1) & 0xFF) << 8)
}

function getU32(data: DirectBuffer, offset: int): long {
    const b0 = (data.readInt8(offset) & 0xFF).toLong()
    const b1 = (data.readInt8(offset + 1) & 0xFF).toLong()
    const b2 = (data.readInt8(offset + 2) & 0xFF).toLong()
    const b3 = (data.readInt8(offset + 3) & 0xFF).toLong()
    return b0 + b1 * 256 + b2 * 65536 + b3 * 16777216
}

function encodeUtf8(str: string): DirectBuffer {
    const buf = new DirectBuffer(str.length * 4)
    const written = encodeStringToDirectBuffer(str, buf)
    buf.shrink(written)
    return buf
}

function encodeEntryName(name: string): DirectBuffer {
    const nameBytes = encodeUtf8(name)
    // 65535 bytes is the most the u16 name-length field can carry; a longer
    // name would be silently truncated into a corrupt archive.
    if (nameBytes.length() > MAX_NAME_BYTES) {
        nameBytes.close()
        throw new Error(`ZIP entry name exceeds ${MAX_NAME_BYTES} bytes`)
    }
    return nameBytes
}

function deflateBuffer(data: DirectBuffer, level: int): DirectBuffer {
    const bound = Compress.compressBound(data.length().toLong())
    if (bound > MAX_BUFFER_SIZE) {
        throw new Error("deflate output exceeds the maximum buffer size")
    }
    const out = new DirectBuffer(bound.toInt())
    const written = Compress.deflate(data.address(), data.length().toLong(), out.address(), out.length().toLong(), level, WindowBits.RAW)
    if (written < 0) {
        out.close()
        throw new Error(`deflate failed: zlib error ${written}`)
    }
    out.shrink(written.toInt())
    return out
}

// Write a full DirectBuffer to a ByteStream, looping over partial writes.
async function writeAll(stream: ByteStream, buffer: DirectBuffer): Promise<void> {
    let written = 0
    const total = buffer.length()
    while (written < total) {
        const n = await stream.write(buffer, written, total - written)
        if (n <= 0) {
            throw new Error("ZipStream write failed")
        }
        written += n
    }
}

// Read exactly `count` bytes from a ByteStream. Returns undefined on EOF
// before `count` bytes arrived (a short read is indistinguishable from a
// truncated stream, so it is treated as end-of-stream).
async function readExact(stream: ByteStream, count: int): Promise<DirectBuffer | undefined> {
    const buf = new DirectBuffer(count)
    let read = 0
    while (read < count) {
        const n = await stream.read(buf, read)
        if (n <= 0) {
            buf.close()
            return undefined
        }
        read += n
    }
    return buf
}

interface ZipSink {
    writeBytes(data: pointer, length: int): void
}

class FileSink implements ZipSink {
    private file: File
    constructor(file: File) {
        this.file = file
    }
    writeBytes(data: pointer, length: int): void {
        let written = 0
        while (written < length) {
            const n = this.file.writePointer(data + written, Int.toLong(length - written))
            if (n <= 0) {
                throw new Error("ZIP write failed")
            }
            written += Long.toInt(n)
        }
    }
}

class MemorySink implements ZipSink {
    private storage: DirectBuffer
    private used: int = 0
    constructor() {
        this.storage = new DirectBuffer(64 * 1024)
    }
    writeBytes(data: pointer, length: int): void {
        if (length <= 0) {
            return
        }
        this.ensure(length)
        Libc.memoryCopy(this.storage.address() + this.used, length, data, length)
        this.used += length
    }
    private ensure(extra: int): void {
        const needed = this.used + extra
        if (needed <= this.storage.length()) {
            return
        }
        let capacity = this.storage.length()
        while (capacity < needed) {
            capacity = capacity * 2
        }
        const grown = new DirectBuffer(capacity)
        grown.copyFrom(this.storage, 0, 0, this.used)
        this.storage.close()
        this.storage = grown
    }
    buffer(): DirectBuffer {
        this.storage.shrink(this.used)
        return this.storage
    }
}

class ZipEntry {
    name: DirectBuffer
    /** The same name as text, kept so the central directory can be ordered by it. */
    nameText: string
    method: int
    crc: long
    compressed: DirectBuffer
    compressedSize: long
    uncompressedSize: long
    localHeaderOffset: long
    ownsCompressed: boolean
    // DOS-format timestamp (2-second resolution), set at add time so tools like
    // `unzip -l` show a real mtime instead of the 1980-01-01 epoch minimum.
    dosTime: int
    dosDate: int

    constructor(name: DirectBuffer, nameText: string, method: int, crc: long, compressed: DirectBuffer, compressedSize: long, uncompressedSize: long, ownsCompressed: boolean) {
        this.name = name
        this.nameText = nameText
        this.method = method
        this.crc = crc
        this.compressed = compressed
        this.compressedSize = compressedSize
        this.uncompressedSize = uncompressedSize
        this.ownsCompressed = ownsCompressed
        this.localHeaderOffset = 0
        const now = new Date()
        this.dosTime = (now.getHours() << 11) | (now.getMinutes() << 5) | (now.getSeconds() / 2)
        this.dosDate = ((now.getFullYear() - 1980) << 9) | ((now.getMonth() + 1) << 5) | now.getDate()
    }
}

function buildLocalHeader(entry: ZipEntry): DirectBuffer {
    const buf = new DirectBuffer(30)
    putU32(buf, 0, LOCAL_HEADER_SIGNATURE.toLong())
    putU16(buf, 4, VERSION_NEEDED)
    putU16(buf, 6, GPBF_UTF8)
    putU16(buf, 8, entry.method)
    putU16(buf, 10, entry.dosTime)
    putU16(buf, 12, entry.dosDate)
    putU32(buf, 14, entry.crc)
    putU32(buf, 18, entry.compressedSize)
    putU32(buf, 22, entry.uncompressedSize)
    putU16(buf, 26, entry.name.length())
    putU16(buf, 28, 0)
    return buf
}

function buildCentralHeader(entry: ZipEntry): DirectBuffer {
    const buf = new DirectBuffer(46)
    putU32(buf, 0, CENTRAL_HEADER_SIGNATURE.toLong())
    putU16(buf, 4, VERSION_NEEDED)
    putU16(buf, 6, VERSION_NEEDED)
    putU16(buf, 8, GPBF_UTF8)
    putU16(buf, 10, entry.method)
    putU16(buf, 12, entry.dosTime)
    putU16(buf, 14, entry.dosDate)
    putU32(buf, 16, entry.crc)
    putU32(buf, 20, entry.compressedSize)
    putU32(buf, 24, entry.uncompressedSize)
    putU16(buf, 28, entry.name.length())
    putU16(buf, 30, 0)
    putU16(buf, 32, 0)
    putU16(buf, 34, 0)
    putU16(buf, 36, 0)
    putU32(buf, 38, 0)
    putU32(buf, 42, entry.localHeaderOffset)
    return buf
}

function buildEocd(entryCount: int, centralSize: long, centralOffset: long): DirectBuffer {
    const buf = new DirectBuffer(22)
    putU32(buf, 0, EOCD_SIGNATURE.toLong())
    putU16(buf, 4, 0)
    putU16(buf, 6, 0)
    putU16(buf, 8, entryCount)
    putU16(buf, 10, entryCount)
    putU32(buf, 12, centralSize)
    putU32(buf, 16, centralOffset)
    putU16(buf, 20, 0)
    return buf
}

// A parsed central-directory entry (metadata only, no data).
export class ZipEntryInfo {
    name: string
    method: int
    compressedSize: long
    uncompressedSize: long
    crc: long
    localHeaderOffset: long

    constructor(name: string, method: int, compressedSize: long, uncompressedSize: long, crc: long, localHeaderOffset: long) {
        this.name = name
        this.method = method
        this.compressedSize = compressedSize
        this.uncompressedSize = uncompressedSize
        this.crc = crc
        this.localHeaderOffset = localHeaderOffset
    }
}

// Writes a ZIP archive entry-by-entry to an open File or a growable in-memory
// buffer. Each add*() records one entry; finish() emits the local headers,
// the central directory and the end-of-central-directory record.
export class ZipWriter {
    private sink: ZipSink
    private entries: ZipEntry[] = []
    private offset: long = 0
    private finished: boolean = false

    private constructor(sink: ZipSink) {
        this.sink = sink
    }

    static toFile(file: File): ZipWriter {
        return new ZipWriter(new FileSink(file))
    }

    static toMemory(): ZipWriter {
        return new ZipWriter(new MemorySink())
    }

    // Method 0 — no compression. `data` is copied once into the output at
    // finish(); it must remain alive until then.
    addStored(name: string, data: DirectBuffer): void {
        const nameBytes = encodeEntryName(name)
        const crc = Compress.crc32(data.address(), data.length().toLong())
        this.entries.push(new ZipEntry(nameBytes, name, METHOD_STORE, crc, data, data.length().toLong(), data.length().toLong(), false))
    }

    // Method 8 — raw deflate. `level` is a zlib level (1 fastest … 9 best, -1 default).
    addDeflated(name: string, data: DirectBuffer, level: int = -1): void {
        const nameBytes = encodeEntryName(name)
        const crc = Compress.crc32(data.address(), data.length().toLong())
        const compressed = deflateBuffer(data, level)
        this.entries.push(new ZipEntry(nameBytes, name, METHOD_DEFLATE, crc, compressed, compressed.length().toLong(), data.length().toLong(), true))
    }

    // UTF-8 encode `text`, then deflate it into the archive.
    addText(name: string, text: string, level: int = -1): void {
        const data = encodeUtf8(text)
        this.addDeflated(name, data, level)
        data.close()
    }

    finish(): void {
        if (this.entries.length > MAX_ENTRY_COUNT) {
            throw new Error(`ZIP archive exceeds ${MAX_ENTRY_COUNT} entries (ZIP64 not supported)`)
        }
        for (let i = 0; i < this.entries.length; i++) {
            const entry = this.entries[i]
            if (this.offset > MAX_U32) {
                throw new Error("ZIP archive exceeds 4 GiB (ZIP64 not supported)")
            }
            entry.localHeaderOffset = this.offset
            this.writeLocalHeader(entry)
            this.offset = this.offset + Int.toLong(30 + entry.name.length())
            this.sink.writeBytes(entry.compressed.address(), entry.compressed.length())
            this.offset = this.offset + entry.compressed.length().toLong()
        }
        const centralOffset = this.offset
        for (let i = 0; i < this.entries.length; i++) {
            this.writeCentralHeader(this.entries[i])
            this.offset = this.offset + Int.toLong(46 + this.entries[i].name.length())
        }
        const centralSize = this.offset - centralOffset
        if (centralOffset > MAX_U32 || centralSize > MAX_U32) {
            throw new Error("ZIP archive exceeds 4 GiB (ZIP64 not supported)")
        }
        this.writeEocd(this.entries.length, centralSize, centralOffset)
        this.offset = this.offset + 22
        this.finished = true
        for (let i = 0; i < this.entries.length; i++) {
            const entry = this.entries[i]
            entry.name.close()
            if (entry.ownsCompressed) {
                entry.compressed.close()
            }
        }
    }

    // Returns the finished archive (toMemory() only).
    toBuffer(): DirectBuffer {
        if (!this.finished) {
            throw new Error("finish() must be called before toBuffer()")
        }
        if (this.sink instanceof MemorySink) {
            return (this.sink as MemorySink).buffer()
        }
        throw new Error("toBuffer() is only available for ZipWriter.toMemory()")
    }

    private writeLocalHeader(entry: ZipEntry): void {
        const buf = buildLocalHeader(entry)
        this.sink.writeBytes(buf.address(), buf.length())
        buf.close()
        this.sink.writeBytes(entry.name.address(), entry.name.length())
    }

    private writeCentralHeader(entry: ZipEntry): void {
        const buf = buildCentralHeader(entry)
        this.sink.writeBytes(buf.address(), buf.length())
        buf.close()
        this.sink.writeBytes(entry.name.address(), entry.name.length())
    }

    private writeEocd(entryCount: int, centralSize: long, centralOffset: long): void {
        const buf = buildEocd(entryCount, centralSize, centralOffset)
        this.sink.writeBytes(buf.address(), buf.length())
        buf.close()
    }
}

// Reads a ZIP archive held in a DirectBuffer (e.g. readFileBinarySync) and
// extracts entries, verifying CRC-32. Every archive field is attacker-controlled
// once a zip crosses a trust boundary, so all offsets and sizes are validated
// against the archive length (and `maxEntrySize`) before any pointer arithmetic.
export class ZipReader {
    private data: DirectBuffer
    private entryList: ZipEntryInfo[] = []
    private maxEntrySize: long

    constructor(data: DirectBuffer, maxEntrySize: long = DEFAULT_MAX_ENTRY_SIZE) {
        this.data = data
        this.maxEntrySize = maxEntrySize
        this.parse()
    }

    entries(): ZipEntryInfo[] {
        return this.entryList
    }

    extractByName(name: string): DirectBuffer | undefined {
        for (let i = 0; i < this.entryList.length; i++) {
            if (this.entryList[i].name === name) {
                return this.extract(this.entryList[i])
            }
        }
        return undefined
    }

    extract(entry: ZipEntryInfo): DirectBuffer {
        const dataStart = this.dataStart(entry)
        // The copy/inflate length must not run past the end of the archive:
        // memoryCopy and inflate are raw native calls with no bounds knowledge.
        const available: long = Int.toLong(this.data.length() - dataStart)
        const needed: long = entry.method === METHOD_STORE ? entry.uncompressedSize : entry.compressedSize
        if (needed < 0 || needed > available) {
            throw new Error(`ZIP entry '${entry.name}' declares data beyond the end of the archive`)
        }
        const out = new DirectBuffer(entry.uncompressedSize.toInt())
        if (entry.method === METHOD_STORE) {
            Libc.memoryCopy(out.address(), entry.uncompressedSize.toInt(), this.data.address() + dataStart, entry.uncompressedSize.toInt())
        } else if (entry.method === METHOD_DEFLATE) {
            const written = Compress.inflate(this.data.address() + dataStart, entry.compressedSize, out.address(), entry.uncompressedSize, WindowBits.RAW)
            if (written < 0) {
                out.close()
                throw new Error(`inflate failed: zlib error ${written}`)
            }
        } else {
            out.close()
            throw new Error(`unsupported ZIP method ${entry.method}`)
        }
        const actualCrc = Compress.crc32(out.address(), out.length().toLong())
        if (actualCrc !== entry.crc) {
            out.close()
            throw new Error(`CRC mismatch for ${entry.name}`)
        }
        return out
    }

    private dataStart(entry: ZipEntryInfo): int {
        const offset = entry.localHeaderOffset.toInt()
        const nameLen = getU16(this.data, offset + 26)
        const extraLen = getU16(this.data, offset + 28)
        return offset + 30 + nameLen + extraLen
    }

    private parse(): void {
        const eocd = this.findEocd()
        const count = getU16(this.data, eocd + 10)
        let offset = getU32(this.data, eocd + 16).toInt()
        for (let i = 0; i < count; i++) {
            // The central-directory walk reads attacker-controlled offsets; validate
            // each record's extent before dereferencing so a malformed archive fails
            // with a typed error rather than a bare out-of-bounds read.
            if (offset < 0 || offset + 46 > this.data.length()) {
                throw new Error("central directory entry offset outside the archive")
            }
            if (getU32(this.data, offset).toInt() !== CENTRAL_HEADER_SIGNATURE) {
                throw new Error("invalid central directory signature")
            }
            const method = getU16(this.data, offset + 10)
            const crc = getU32(this.data, offset + 16)
            const compressedSize = getU32(this.data, offset + 20)
            const uncompressedSize = getU32(this.data, offset + 24)
            const nameLen = getU16(this.data, offset + 28)
            const extraLen = getU16(this.data, offset + 30)
            const commentLen = getU16(this.data, offset + 32)
            const recordLen = 46 + nameLen + extraLen + commentLen
            if (offset + recordLen > this.data.length()) {
                throw new Error("central directory entry extends past the archive")
            }
            const localHeaderOffset = getU32(this.data, offset + 42)
            const name = this.decodeName(offset + 46, nameLen)
            const entry = new ZipEntryInfo(name, method, compressedSize, uncompressedSize, crc, localHeaderOffset)
            this.validateEntry(entry)
            this.entryList.push(entry)
            offset = offset + recordLen
        }
    }

    // Rejects metadata that would drive out-of-bounds native reads or runaway
    // allocations before any pointer is derived from it.
    private validateEntry(entry: ZipEntryInfo): void {
        if (entry.uncompressedSize < 0 || entry.uncompressedSize > this.maxEntrySize) {
            throw new Error(`ZIP entry '${entry.name}' declares uncompressed size ${entry.uncompressedSize.toString()}, above the ${this.maxEntrySize.toString()} limit`)
        }
        if (entry.localHeaderOffset < 0 || entry.localHeaderOffset + 30 > this.data.length().toLong()) {
            throw new Error(`ZIP entry '${entry.name}' has a local header offset outside the archive`)
        }
    }

    private findEocd(): int {
        const len = this.data.length()
        let start = len - 22
        while (start >= 0) {
            if (getU32(this.data, start).toInt() === EOCD_SIGNATURE) {
                return start
            }
            start = start - 1
        }
        throw new Error("no end-of-central-directory record found")
    }

    private decodeName(offset: int, length: int): string {
        // DirectBuffer(address, length) is a non-owning view: validate against
        // the real archive length, not the view's own (attacker-set) length.
        if (offset < 0 || length < 0 || offset + length > this.data.length()) {
            throw new Error("ZIP entry name exceeds archive bounds")
        }
        const nameView = new DirectBuffer(this.data.address() + offset, length)
        const used = new OutI32()
        return nameView.decodeToString(0, length, used)
    }
}

// A single ZIP entry as a streaming message: uncompressed bytes + name + method.
export class ZipStreamEntry {
    name: string
    data: DirectBuffer
    method: int
    constructor(name: string, data: DirectBuffer, method: int) {
        this.name = name
        this.data = data
        this.method = method
    }
}

// Streams ZIP entries to a ByteStream (file/network/pipe), one write() per
// entry. Unlike ZipWriter it never holds the whole archive: entry data is
// written immediately, and finish() emits the central directory + EOCD. The
// caller owns entry.data until write() returns, and the ByteStream for the
// writer's whole lifetime.
export class ZipStreamWriter {
    private stream: ByteStream
    private level: int
    private entries: ZipEntry[] = []
    private offset: long = 0
    private finished: boolean = false
    /** Names that lead the central directory, in the order given. */
    private centralLead: Array<string> = []

    constructor(stream: ByteStream, level: int = -1) {
        this.stream = stream
        this.level = level
    }

    async write(entry: ZipStreamEntry): Promise<int> {
        if (this.finished) {
            throw new Error("ZipStreamWriter is already finished")
        }
        if (this.entries.length >= MAX_ENTRY_COUNT) {
            throw new Error(`ZIP archive exceeds ${MAX_ENTRY_COUNT} entries (ZIP64 not supported)`)
        }
        const nameBytes = encodeEntryName(entry.name)
        const crc = Compress.crc32(entry.data.address(), entry.data.length().toLong())
        const isDeflate = entry.method === METHOD_DEFLATE
        const compressed = isDeflate ? deflateBuffer(entry.data, this.level) : entry.data
        const rec = new ZipEntry(nameBytes, entry.name, entry.method, crc, compressed, compressed.length().toLong(), entry.data.length().toLong(), isDeflate)
        rec.localHeaderOffset = this.offset

        const header = buildLocalHeader(rec)
        await writeAll(this.stream, header)
        header.close()
        await writeAll(this.stream, nameBytes)
        await writeAll(this.stream, compressed)

        const written = 30 + nameBytes.length() + compressed.length()
        this.offset = this.offset + Int.toLong(written)
        this.entries.push(rec)
        return written
    }

    /**
     * Records which parts lead the central directory, and in what order.
     *
     * Entry data is written as it arrives, so a streaming writer would otherwise
     * list parts in write order and put a package's content types stream last.
     * A reader opening a file walks this directory — the local headers carry no
     * index — so the directory is the order the package presents, and the
     * content types stream is conventionally its first part.
     */
    setCentralDirectoryLead(names: Array<string>): void {
        this.centralLead = names
    }

    /** Entries in directory order: the lead names first, then write order. */
    private centralDirectoryOrder(): Array<ZipEntry> {
        if (this.centralLead.length == 0) {
            return this.entries
        }
        const ordered: Array<ZipEntry> = []
        for (let i: int = 0; i < this.centralLead.length; i++) {
            for (let j: int = 0; j < this.entries.length; j++) {
                if (this.entries[j].nameText == this.centralLead[i]) {
                    ordered.push(this.entries[j])
                    break
                }
            }
        }
        for (let j: int = 0; j < this.entries.length; j++) {
            if (!this.centralLead.includes(this.entries[j].nameText)) {
                ordered.push(this.entries[j])
            }
        }
        return ordered
    }

    async finish(): Promise<void> {
        if (this.finished) {
            return
        }
        const centralOffset = this.offset
        const directory = this.centralDirectoryOrder()
        for (let i = 0; i < directory.length; i++) {
            const entry = directory[i]
            const header = buildCentralHeader(entry)
            await writeAll(this.stream, header)
            header.close()
            await writeAll(this.stream, entry.name)
            this.offset = this.offset + Int.toLong(46 + entry.name.length())
        }
        const centralSize = this.offset - centralOffset
        if (centralOffset > MAX_U32 || centralSize > MAX_U32) {
            throw new Error("ZIP archive exceeds 4 GiB (ZIP64 not supported)")
        }
        const eocd = buildEocd(this.entries.length, centralSize, centralOffset)
        await writeAll(this.stream, eocd)
        eocd.close()
        this.offset = this.offset + 22
        this.finished = true
        for (let i = 0; i < this.entries.length; i++) {
            const entry = this.entries[i]
            entry.name.close()
            if (entry.ownsCompressed) {
                entry.compressed.close()
            }
        }
    }
}

// Reads ZIP entries sequentially from a ByteStream by parsing local file
// headers — no central directory, no seeking — the streaming counterpart to
// ZipReader. read() returns undefined once it reaches the central directory or
// end of stream. The caller owns each returned entry.data.
export class ZipStreamReader implements Reader<ZipStreamEntry> {
    private stream: ByteStream
    private maxEntrySize: long
    private closed: boolean = false

    constructor(stream: ByteStream, maxEntrySize: long = DEFAULT_MAX_ENTRY_SIZE) {
        this.stream = stream
        this.maxEntrySize = maxEntrySize
    }

    async read(): Promise<ZipStreamEntry | undefined> {
        if (this.closed) {
            throw new Error("ZipStreamReader is closed")
        }
        const header = await readExact(this.stream, 30)
        if (header === undefined) {
            return undefined
        }
        if (getU32(header, 0).toInt() !== LOCAL_HEADER_SIGNATURE) {
            header.close()
            return undefined
        }
        const method = getU16(header, 8)
        const crc = getU32(header, 14)
        const compressedSize = getU32(header, 18)
        const uncompressedSize = getU32(header, 22)
        const nameLen = getU16(header, 26)
        const extraLen = getU16(header, 28)
        header.close()

        if (uncompressedSize < 0 || uncompressedSize > this.maxEntrySize) {
            throw new Error(`ZIP entry declares uncompressed size ${uncompressedSize.toString()}, above the ${this.maxEntrySize.toString()} limit`)
        }
        if (compressedSize < 0 || compressedSize > MAX_BUFFER_SIZE) {
            throw new Error("ZIP entry declares a compressed size outside the supported range")
        }

        const nameBytes = await readExact(this.stream, nameLen)
        if (nameBytes === undefined) {
            throw new Error("truncated ZIP entry name")
        }
        const name = this.decode(nameBytes, nameLen)
        nameBytes.close()

        if (extraLen > 0) {
            const extra = await readExact(this.stream, extraLen)
            if (extra === undefined) {
                throw new Error("truncated ZIP extra field")
            }
            extra.close()
        }

        const compressed = await readExact(this.stream, compressedSize.toInt())
        if (compressed === undefined) {
            throw new Error("truncated ZIP entry data")
        }

        let data: DirectBuffer
        if (method === METHOD_STORE) {
            data = compressed
        } else if (method === METHOD_DEFLATE) {
            const out = new DirectBuffer(uncompressedSize.toInt())
            const written = Compress.inflate(compressed.address(), compressedSize, out.address(), uncompressedSize, WindowBits.RAW)
            compressed.close()
            if (written < 0) {
                out.close()
                throw new Error(`inflate failed: zlib error ${written}`)
            }
            data = out
        } else {
            compressed.close()
            throw new Error(`unsupported ZIP method ${method}`)
        }

        const actualCrc = Compress.crc32(data.address(), data.length().toLong())
        if (actualCrc !== crc) {
            data.close()
            throw new Error(`CRC mismatch for ${name}`)
        }
        return new ZipStreamEntry(name, data, method)
    }

    close(): void {
        this.closed = true
    }

    private decode(buf: DirectBuffer, length: int): string {
        const used = new OutI32()
        return buf.decodeToString(0, length, used)
    }
}

// CRC-32 of a buffer's contents.
export function crc32(input: DirectBuffer): long {
    return Compress.crc32(input.address(), input.length().toLong())
}

// One-shot raw deflate (ZIP method 8) of a buffer. Returns a new owned buffer.
export function deflate(input: DirectBuffer, level: int = -1): DirectBuffer {
    return deflateBuffer(input, level)
}

// One-shot raw inflate into a buffer of the known uncompressed size.
export function inflate(input: DirectBuffer, expectedSize: long, windowBits: int = -15): DirectBuffer {
    if (expectedSize < 0 || expectedSize > MAX_BUFFER_SIZE) {
        // A size outside the int range would sign-flip in DirectBuffer and
        // abort the process inside the allocator; fail as a normal error.
        throw new Error(`inflate destination size ${expectedSize.toString()} is outside the supported 0..${MAX_BUFFER_SIZE.toString()} range`)
    }
    const out = new DirectBuffer(expectedSize.toInt())
    const written = Compress.inflate(input.address(), input.length().toLong(), out.address(), expectedSize, windowBits)
    if (written < 0) {
        out.close()
        throw new Error(`inflate failed: zlib error ${written}`)
    }
    out.shrink(written.toInt())
    return out
}

// Normalizes a ZIP entry name for extraction into a directory tree: drops
// empty and '.' segments, resolves '..' segments, and throws when a name
// would escape the archive root (Zip Slip guard). No extraction-to-disk
// exists in this package yet — a disk-extracting consumer must route every
// entry name through this before joining it with the target directory. Only
// '/' is treated as a separator (POSIX path semantics).
export function safeEntryName(name: string): string {
    const segments: string[] = []
    const parts = name.split("/")
    for (let i = 0; i < parts.length; i++) {
        const part = parts[i]
        if (part.length === 0 || part === ".") {
            continue
        }
        if (part === "..") {
            if (segments.length === 0) {
                throw new Error(`ZIP entry name '${name}' escapes the archive root`)
            }
            segments.pop()
        } else {
            segments.push(part)
        }
    }
    return segments.join("/")
}
