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

import * as fs from "fs";
import * as path from "path";
import { crc32 as nativeCrc32, deflateRawSync } from "zlib";

export interface ZipEntry {
    /** Path inside the archive, "/"-separated. */
    name: string;
    data: Buffer;
    mtimeMs?: number;
}

// CRC32: native zlib.crc32 when available; CI images still run Node 18,
// where it does not exist (added in Node 20.15), so keep the table loop.
const CRC_TABLE: number[] = (() => {
    const table = new Array<number>(256);
    for (let n = 0; n < 256; n++) {
        let c = n;
        for (let k = 0; k < 8; k++) {
            c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
        }
        table[n] = c >>> 0;
    }
    return table;
})();

function crc32(buf: Buffer): number {
    if (typeof nativeCrc32 === "function") return nativeCrc32(buf);
    let crc = 0xffffffff;
    for (let i = 0; i < buf.length; i++) {
        crc = CRC_TABLE[(crc ^ buf[i]) & 0xff] ^ (crc >>> 8);
    }
    return (crc ^ 0xffffffff) >>> 0;
}

/** DOS date/time pair covering 1980–2107; mtime absent → 1980-01-01. */
function dosDateTime(mtimeMs?: number): { date: number; time: number } {
    const d = mtimeMs === undefined ? undefined : new Date(mtimeMs);
    if (d === undefined || d.getFullYear() < 1980) {
        return { date: 0x0021, time: 0x0000 };
    }
    const year = Math.min(d.getFullYear(), 2107);
    return {
        date: ((year - 1980) << 9) | ((d.getMonth() + 1) << 5) | d.getDate(),
        time: (d.getHours() << 11) | (d.getMinutes() << 5) | (d.getSeconds() >> 1),
    };
}

function isAscii(name: string): boolean {
    for (let i = 0; i < name.length; i++) {
        if (name.charCodeAt(i) > 0x7f) return false;
    }
    return true;
}

// Deflate (method 8) with sizes known up front, so no data descriptors are needed.
// Entry counts and offsets are 16/32-bit — no zip64; archives are bounded by the
// asset set, far below 4 GB.
const DEFLATE_METHOD = 8;
const UTF8_FLAG = 0x0800;

interface CentralRecord {
    nameBuf: Buffer;
    crc: number;
    compressedSize: number;
    uncompressedSize: number;
    localHeaderOffset: number;
    flags: number;
    method: number;
    date: number;
    time: number;
}

export function writeZipFile(destPath: string, entries: ZipEntry[]): void {
    // Backstop: member names must be relative "/"-separated paths, so no
    // caller can emit absolute or ".."-traversing entries into an archive.
    for (const entry of entries) {
        if (entry.name.length === 0
            || entry.name.startsWith("/")
            || entry.name.includes("\\")
            || entry.name.split("/").includes("..")) {
            throw new Error(`writeZipFile: invalid entry name "${entry.name}"`);
        }
    }

    const out: Buffer[] = [];
    const central: CentralRecord[] = [];
    let offset = 0;

    for (const entry of entries) {
        const nameBuf = Buffer.from(entry.name, "utf8");
        const flags = isAscii(entry.name) ? 0 : UTF8_FLAG;
        const { date, time } = dosDateTime(entry.mtimeMs);
        const crc = crc32(entry.data);
        const compressed = deflateRawSync(entry.data, { level: 1 });
        const useDeflate = compressed.length < entry.data.length;
        const method = useDeflate ? DEFLATE_METHOD : 0;
        const payload = useDeflate ? compressed : entry.data;

        const local = Buffer.alloc(30);
        local.writeUInt32LE(0x04034b50, 0);
        local.writeUInt16LE(20, 4);
        local.writeUInt16LE(flags, 6);
        local.writeUInt16LE(method, 8);
        local.writeUInt16LE(time, 10);
        local.writeUInt16LE(date, 12);
        local.writeUInt32LE(crc, 14);
        local.writeUInt32LE(payload.length, 18);
        local.writeUInt32LE(entry.data.length, 22);
        local.writeUInt16LE(nameBuf.length, 26);
        local.writeUInt16LE(0, 28);
        out.push(local, nameBuf, payload);

        central.push({
            nameBuf,
            crc,
            compressedSize: payload.length,
            uncompressedSize: entry.data.length,
            localHeaderOffset: offset,
            flags,
            method,
            date,
            time,
        });
        offset += local.length + nameBuf.length + payload.length;
    }

    const centralOffset = offset;
    for (const record of central) {
        const entry = Buffer.alloc(46);
        entry.writeUInt32LE(0x02014b50, 0);
        entry.writeUInt16LE(0x031e, 4); // made by: UNIX, zip 3.0
        entry.writeUInt16LE(20, 6);
        entry.writeUInt16LE(record.flags, 8);
        entry.writeUInt16LE(record.method, 10);
        entry.writeUInt16LE(record.time, 12);
        entry.writeUInt16LE(record.date, 14);
        entry.writeUInt32LE(record.crc, 16);
        entry.writeUInt32LE(record.compressedSize, 20);
        entry.writeUInt32LE(record.uncompressedSize, 24);
        entry.writeUInt16LE(record.nameBuf.length, 28);
        entry.writeUInt16LE(0, 30);
        entry.writeUInt16LE(0, 32);
        entry.writeUInt16LE(0, 34);
        entry.writeUInt16LE(0, 36);
        // 0644 file mode; extraction targets (unzip, OHOS zlib) ignore it
        entry.writeUInt32LE((0o100644 << 16) >>> 0, 38);
        entry.writeUInt32LE(record.localHeaderOffset, 42);
        out.push(entry, record.nameBuf);
        offset += entry.length + record.nameBuf.length;
    }

    const eocd = Buffer.alloc(22);
    eocd.writeUInt32LE(0x06054b50, 0);
    eocd.writeUInt16LE(0, 4);
    eocd.writeUInt16LE(0, 6);
    eocd.writeUInt16LE(central.length, 8);
    eocd.writeUInt16LE(central.length, 10);
    eocd.writeUInt32LE(offset - centralOffset, 12);
    eocd.writeUInt32LE(centralOffset, 16);
    eocd.writeUInt16LE(0, 20);
    out.push(eocd);

    // Write via temp + rename so an interrupted write never leaves a truncated
    // archive in the rawfile.
    const tmpPath = `${destPath}.tmp`;
    fs.mkdirSync(path.dirname(destPath), { recursive: true });
    try {
        fs.writeFileSync(tmpPath, Buffer.concat(out));
        fs.renameSync(tmpPath, destPath);
    } catch (error) {
        try { fs.rmSync(tmpPath, { force: true }); } catch { /* best effort */ }
        throw error;
    }
}
