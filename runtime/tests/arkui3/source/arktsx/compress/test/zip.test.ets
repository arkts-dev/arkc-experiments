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

import { Assert, Async, suite, test } from "@koalaui/harness"
import { DirectBuffer, encodeStringToDirectBuffer, readFileBinarySync, FileStream } from "arktsx.io"
import { OutI32 } from "arktsx.utils"
import { File, OpenFlags, FileMode, Libc } from "arktsx.libc"
import { ZipWriter, ZipReader, ZipStreamWriter, ZipStreamReader, ZipStreamEntry, METHOD_STORE, METHOD_DEFLATE, crc32, deflate, inflate, safeEntryName } from "arktsx.compress"

const TEST_TEXT = "The quick brown fox jumps over the lazy dog. 0123456789 0123456789"

function encode(str: string): DirectBuffer {
    const buf = new DirectBuffer(str.length * 4)
    const n = encodeStringToDirectBuffer(str, buf)
    buf.shrink(n)
    return buf
}

function decode(buf: DirectBuffer): string {
    const used = new OutI32()
    return buf.decodeToString(0, buf.length(), used)
}

function patchU32(buf: DirectBuffer, offset: int, value: long): void {
    buf.writeInt8(offset, (value & 0xFF).toInt())
    buf.writeInt8(offset + 1, ((value >> 8) & 0xFF).toInt())
    buf.writeInt8(offset + 2, ((value >> 16) & 0xFF).toInt())
    buf.writeInt8(offset + 3, ((value >> 24) & 0xFF).toInt())
}

function findCentralDirectory(archive: DirectBuffer): int {
    let i = 0
    while (i + 4 <= archive.length()) {
        if (archive.readInt8(i) === 0x50 && archive.readInt8(i + 1) === 0x4B &&
            archive.readInt8(i + 2) === 0x01 && archive.readInt8(i + 3) === 0x02) {
            return i
        }
        i += 1
    }
    Assert.fail("central directory not found in test archive")
}

function patchU16(buf: DirectBuffer, offset: int, value: int): void {
    buf.writeInt8(offset, value & 0xFF)
    buf.writeInt8(offset + 1, (value >>> 8) & 0xFF)
}

async function writeStreamArchive(path: string, name: string, content: string): Promise<void> {
    const writeStream = FileStream.open(path, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC, FileMode.S_IRUSR | FileMode.S_IWUSR)
    const writer = new ZipStreamWriter(writeStream)
    const data = encode(content)
    await writer.write(new ZipStreamEntry(name, data, METHOD_DEFLATE))
    await writer.finish()
    await writeStream.close()
    data.close()
}

// Rewrites the archive at `path` with `patch` applied to its bytes in memory.
async function patchArchive(path: string, patch: (buf: DirectBuffer) => void): Promise<void> {
    // readFileBinarySync maps the file read-only; copy into a writable buffer
    // before patching (writeInt8 on the mapping would SIGSEGV).
    const mapped = readFileBinarySync(path)
    const buf = new DirectBuffer(mapped.length())
    buf.copyFrom(mapped, 0, 0, mapped.length())
    mapped.close()
    patch(buf)
    const out = FileStream.open(path, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC, FileMode.S_IRUSR | FileMode.S_IWUSR)
    let written = 0
    while (written < buf.length()) {
        const n = await out.write(buf, written, buf.length() - written)
        if (n <= 0) {
            throw new Error("test archive rewrite failed")
        }
        written += n
    }
    await out.close()
    buf.close()
}

export async function main(): Promise<void> {
    // First entry in discovery order. Loading the Libc native module registers
    // it as InteropNativeModule; later suites build DirectBuffers before any
    // Libc call, and without this the runtime tries to load the nonexistent
    // libInteropNativeModule.so.
    Libc.initCrashHandlers()
    testCompress()
    await testZipStream()
}

export function testCompress(): void {
    suite("compress: crc32") {
        test("known CRC-32 vector") {
            const data = encode("123456789")
            Assert.equal(crc32(data), 0xCBF43926, "CRC-32 of '123456789' should be 0xCBF43926")
            data.close()
        }
    }

    suite("compress: deflate/inflate") {
        test("raw deflate then inflate round-trips") {
            const data = encode(TEST_TEXT)
            const compressed = deflate(data)
            Assert.isTrue(compressed.length() < data.length(), "compressible text should shrink")
            const restored = inflate(compressed, data.length().toLong())
            Assert.equal(decode(restored), TEST_TEXT, "inflate(deflate(x)) should equal x")
            data.close()
            compressed.close()
            restored.close()
        }
    }

    suite("compress: zip") {
        test("store + deflate + text round-trip through ZipReader") {
            const writer = ZipWriter.toMemory()
            const stored = encode("stored-bytes-content")
            const deflated = encode(TEST_TEXT)
            writer.addStored("doc/stored.bin", stored)
            writer.addDeflated("doc/deflated.bin", deflated)
            writer.addText("doc/hello.txt", "Hello, ZIP!")
            writer.finish()
            const archive = writer.toBuffer()

            const reader = new ZipReader(archive)
            const entries = reader.entries()
            Assert.equal(entries.length, 3, "three entries")
            Assert.equal(entries[0].name, "doc/stored.bin", "first entry name")

            const s = reader.extractByName("doc/stored.bin")
            Assert.isDefined(s, "stored entry present")
            Assert.equal(decode(s!), "stored-bytes-content", "stored content")

            const d = reader.extractByName("doc/deflated.bin")
            Assert.isDefined(d, "deflated entry present")
            Assert.equal(decode(d!), TEST_TEXT, "deflated content")

            const t = reader.extractByName("doc/hello.txt")
            Assert.isDefined(t, "text entry present")
            Assert.equal(decode(t!), "Hello, ZIP!", "text content")

            stored.close()
            deflated.close()
            archive.close()
            // @SuppressWarnings("constant-condition")
            if (s !== undefined) s.close()
            // @SuppressWarnings("constant-condition")
            if (d !== undefined) d.close()
            // @SuppressWarnings("constant-condition")
            if (t !== undefined) t.close()
        }

        test("zip written to a file reads back") {
            const path = "/tmp/arktsx-compress-test.zip"
            const file = File.open(path, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC, FileMode.S_IRUSR | FileMode.S_IWUSR)
            Assert.isTrue(file.getFd() >= 0, "file opened")
            const writer = ZipWriter.toFile(file)
            writer.addText("ppt/slides/slide1.xml", "<slide>hello</slide>")
            writer.addText("[Content_Types].xml", "<Types/>")
            writer.finish()
            file.close()

            const raw = readFileBinarySync(path)
            const reader = new ZipReader(raw)
            Assert.equal(reader.entries().length, 2, "two entries from file")
            const slide = reader.extractByName("ppt/slides/slide1.xml")
            Assert.isDefined(slide, "slide present")
            Assert.equal(decode(slide!), "<slide>hello</slide>", "slide content")
            raw.close()
            // @SuppressWarnings("constant-condition")
            if (slide !== undefined) slide.close()
        }

        test("reader rejects a local header offset outside the archive") {
            const writer = ZipWriter.toMemory()
            writer.addText("doc/evil.txt", "payload")
            writer.finish()
            const archive = writer.toBuffer()
            patchU32(archive, findCentralDirectory(archive) + 42, 0xFFFFFFF0)
            try {
                new ZipReader(archive)
                Assert.fail("should have thrown for an out-of-bounds local header offset")
            } catch (e) {
                Assert.isTrue(e.message.includes("local header offset"), e.message)
            }
            archive.close()
        }

        test("reader rejects a declared size above the entry limit") {
            const writer = ZipWriter.toMemory()
            writer.addText("doc/bomb.txt", "payload")
            writer.finish()
            const archive = writer.toBuffer()
            // 2^31 would sign-flip the DirectBuffer allocation and abort in the allocator
            patchU32(archive, findCentralDirectory(archive) + 24, 0x80000000)
            try {
                new ZipReader(archive)
                Assert.fail("should have thrown for an oversized declared entry")
            } catch (e) {
                Assert.isTrue(e.message.includes("above the"), e.message)
            }
            archive.close()
        }

        test("reader rejects an entry name past the archive end") {
            const writer = ZipWriter.toMemory()
            writer.addText("doc/name.txt", "payload")
            writer.finish()
            const archive = writer.toBuffer()
            // u16 nameLen field (patchU32 also zeroes the adjacent extraLen, harmless here)
            patchU32(archive, findCentralDirectory(archive) + 28, 0xFFFF)
            try {
                new ZipReader(archive)
                Assert.fail("should have thrown for an out-of-bounds entry name")
            } catch (e) {
                Assert.isTrue(e.message.includes("central directory entry extends past the archive"), e.message)
            }
            archive.close()
        }

        test("extract rejects entry data beyond the archive end") {
            const writer = ZipWriter.toMemory()
            writer.addStored("doc/stored.bin", encode("payload"))
            writer.finish()
            const archive = writer.toBuffer()
            // A size within the entry cap but past the archive end passes parse()
            // and must be caught at extract time, before any native copy.
            patchU32(archive, findCentralDirectory(archive) + 24, 1000000) // uncompressedSize
            const reader = new ZipReader(archive)
            try {
                reader.extract(reader.entries()[0])
                Assert.fail("should have thrown for data past the archive end")
            } catch (e) {
                Assert.isTrue(e.message.includes("beyond the end of the archive"), e.message)
            }
            archive.close()
        }

        test("writer rejects entry names above the u16 length limit") {
            const parts: string[] = []
            for (let i = 0; i < 65536; i++) {
                parts.push("a")
            }
            const longName = parts.join("")
            const writer = ZipWriter.toMemory()
            try {
                writer.addText(longName, "payload")
                Assert.fail("should have thrown for an over-long entry name")
            } catch (e) {
                Assert.isTrue(e.message.includes("exceeds"), e.message)
            }
        }

        test("inflate rejects destination sizes outside the int range") {
            const data = encode("payload")
            try {
                inflate(data, 0x80000000)
                Assert.fail("should have thrown for an oversized destination")
            } catch (e) {
                Assert.isTrue(e.message.includes("outside the supported"), e.message)
            }
            data.close()
        }

        test("safeEntryName normalizes and rejects traversal") {
            Assert.equal(safeEntryName("/abs/path.txt"), "abs/path.txt", "leading slash stripped")
            Assert.equal(safeEntryName("a/./b/../c"), "a/c", "dot segments resolved")
            Assert.equal(safeEntryName("dir//file"), "dir/file", "empty segments dropped")
            try {
                safeEntryName("../escape")
                Assert.fail("should have thrown for a root-escaping name")
            } catch (e) {
                Assert.isTrue(e.message.includes("escapes the archive root"), e.message)
            }
            try {
                safeEntryName("a/../../escape")
                Assert.fail("should have thrown for a root-escaping name")
            } catch (e) {
                Assert.isTrue(e.message.includes("escapes the archive root"), e.message)
            }
        }
    }
}

export async function testZipStream(): Promise<void> {
    await Async.suite("compress: zip-stream", async () => {
        await Async.test("stream write then read round-trips", async () => {
            const path = "/tmp/arktsx-compress-stream.zip"
            const writeStream = FileStream.open(path, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC, FileMode.S_IRUSR | FileMode.S_IWUSR)
            const writer = new ZipStreamWriter(writeStream)
            const stored = encode("stored-bytes")
            const text = encode(TEST_TEXT)
            await writer.write(new ZipStreamEntry("doc/stored.bin", stored, METHOD_STORE))
            await writer.write(new ZipStreamEntry("doc/deflated.bin", text, METHOD_DEFLATE))
            await writer.finish()
            await writeStream.close()
            stored.close()
            text.close()

            const readStream = FileStream.open(path, OpenFlags.O_RDONLY)
            const reader = new ZipStreamReader(readStream)
            const first = await reader.read()
            Assert.isDefined(first, "first entry")
            Assert.equal(first!.name, "doc/stored.bin", "first name")
            Assert.equal(decode(first.data), "stored-bytes", "stored content")

            const second = await reader.read()
            Assert.isDefined(second, "second entry")
            Assert.equal(second!.name, "doc/deflated.bin", "second name")
            Assert.equal(decode(second.data), TEST_TEXT, "deflated content")

            const end = await reader.read()
            Assert.isUndefined(end, "end of entries after central directory")
            reader.close()
            await readStream.close()
            first.data.close()
            second.data.close()
        })

        await Async.test("stream output reads back through ZipReader", async () => {
            const path = "/tmp/arktsx-compress-stream2.zip"
            const writeStream = FileStream.open(path, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC, FileMode.S_IRUSR | FileMode.S_IWUSR)
            const writer = new ZipStreamWriter(writeStream)
            const text = encode(TEST_TEXT)
            await writer.write(new ZipStreamEntry("doc/x.bin", text, METHOD_DEFLATE))
            await writer.finish()
            await writeStream.close()
            text.close()

            const raw = readFileBinarySync(path)
            const reader = new ZipReader(raw)
            Assert.equal(reader.entries().length, 1, "one entry")
            const x = reader.extractByName("doc/x.bin")
            Assert.isDefined(x, "entry present")
            Assert.equal(decode(x!), TEST_TEXT, "content via central directory")
            raw.close()
            // @SuppressWarnings("constant-condition")
            if (x !== undefined) x.close()
        })

        await Async.test("stream reader rejects an oversized declared entry", async () => {
            const path = "/tmp/arktsx-compress-stream-oversize.zip"
            await writeStreamArchive(path, "doc/big.bin", TEST_TEXT)
            await patchArchive(path, (buf: DirectBuffer) => { patchU32(buf, 22, 0x80000000) }) // local header uncompressedSize
            const stream = FileStream.open(path, OpenFlags.O_RDONLY)
            const reader = new ZipStreamReader(stream)
            try {
                await reader.read()
                Assert.fail("should have thrown for an oversized declared entry")
            } catch (e) {
                Assert.isTrue(e.message.includes("above the"), e.message)
            }
            reader.close()
            await stream.close()
        })

        await Async.test("stream reader rejects entry data past the stream end", async () => {
            const path = "/tmp/arktsx-compress-stream-truncated.zip"
            await writeStreamArchive(path, "doc/cut.bin", TEST_TEXT)
            await patchArchive(path, (buf: DirectBuffer) => { patchU32(buf, 18, 1000000) }) // local header compressedSize
            const stream = FileStream.open(path, OpenFlags.O_RDONLY)
            const reader = new ZipStreamReader(stream)
            try {
                await reader.read()
                Assert.fail("should have thrown for truncated entry data")
            } catch (e) {
                Assert.isTrue(e.message.includes("truncated ZIP entry data"), e.message)
            }
            reader.close()
            await stream.close()
        })

        await Async.test("stream reader rejects a CRC mismatch", async () => {
            const path = "/tmp/arktsx-compress-stream-crc.zip"
            await writeStreamArchive(path, "doc/crc.bin", TEST_TEXT)
            await patchArchive(path, (buf: DirectBuffer) => { patchU32(buf, 14, 0xDEADBEEF) }) // local header crc
            const stream = FileStream.open(path, OpenFlags.O_RDONLY)
            const reader = new ZipStreamReader(stream)
            try {
                await reader.read()
                Assert.fail("should have thrown for a CRC mismatch")
            } catch (e) {
                Assert.isTrue(e.message.includes("CRC mismatch"), e.message)
            }
            reader.close()
            await stream.close()
        })

        await Async.test("stream reader rejects an unsupported method", async () => {
            const path = "/tmp/arktsx-compress-stream-method.zip"
            await writeStreamArchive(path, "doc/method.bin", TEST_TEXT)
            await patchArchive(path, (buf: DirectBuffer) => { patchU16(buf, 8, 99) }) // local header method
            const stream = FileStream.open(path, OpenFlags.O_RDONLY)
            const reader = new ZipStreamReader(stream)
            try {
                await reader.read()
                Assert.fail("should have thrown for an unsupported method")
            } catch (e) {
                Assert.isTrue(e.message.includes("unsupported ZIP method"), e.message)
            }
            reader.close()
            await stream.close()
        })
    })
}
