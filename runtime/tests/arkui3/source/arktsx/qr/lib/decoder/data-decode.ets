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

// Data segment decoding for QR code decoder.

import { Mode } from "../shared/qrcode-shared"
import { DecodedSegment } from "./qrcode-decoder-result"
import { QrDecodeError } from "./qrcode-decoder-error"
import { DirectBuffer, BitBuffer } from "arktsx.io"
import { OutI32 } from "arktsx.utils"

const ALPHANUMERIC_CHARSET: string = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:";

export function decodeSegments(data: DirectBuffer, version: int): DecodedSegment[] {
    let buffer: BitBuffer = new BitBuffer(data);
    let segments: DecodedSegment[] = [];
    try {
        while (buffer.available() >= 4) {
            const modeBits: int = buffer.readBits(4);

            // Terminator
            if (modeBits == 0) break;

            if (modeBits == Mode.NUMERIC.modeBits) {
                segments.push(decodeNumeric(buffer, version));
            } else if (modeBits == Mode.ALPHANUMERIC.modeBits) {
                segments.push(decodeAlphanumeric(buffer, version));
            } else if (modeBits == Mode.BYTE.modeBits) {
                segments.push(decodeByte(buffer, version));
            } else if (modeBits == Mode.KANJI.modeBits) {
                segments.push(decodeKanji(buffer, version));
            } else if (modeBits == Mode.ECI.modeBits) {
                decodeEci(buffer);
            } else {
                throw new QrDecodeError("decode", "Unsupported mode: " + modeBits.toString());
            }
        }
    } finally {
        buffer.close();
    }
    return segments;
}

function decodeNumeric(buffer: BitBuffer, version: int): DecodedSegment {
    const count: int = buffer.readBits(Mode.NUMERIC.numCharCountBits(version));
    let sb: StringBuilder = new StringBuilder();
    let i: int = 0;
    while (i < count) {
        const remaining: int = count - i;
        if (remaining >= 3) {
            const val: int = buffer.readBits(10);
            sb.append((val / 100).toString());
            sb.append(((val % 100) / 10).toString());
            sb.append((val % 10).toString());
            i += 3;
        } else if (remaining == 2) {
            const val: int = buffer.readBits(7);
            sb.append((val / 10).toString());
            sb.append((val % 10).toString());
            i += 2;
        } else {
            const val: int = buffer.readBits(4);
            sb.append(val.toString());
            i += 1;
        }
    }
    return new DecodedSegment(Mode.NUMERIC.modeBits, sb.toString(), new DirectBuffer(0));
}

function decodeAlphanumeric(buffer: BitBuffer, version: int): DecodedSegment {
    const count: int = buffer.readBits(Mode.ALPHANUMERIC.numCharCountBits(version));
    let sb: StringBuilder = new StringBuilder();
    let i: int = 0;
    while (i < count) {
        const remaining: int = count - i;
        if (remaining >= 2) {
            const val: int = buffer.readBits(11);
            sb.append(ALPHANUMERIC_CHARSET.charAt((val / 45).toInt()));
            sb.append(ALPHANUMERIC_CHARSET.charAt((val % 45).toInt()));
            i += 2;
        } else {
            const val: int = buffer.readBits(6);
            sb.append(ALPHANUMERIC_CHARSET.charAt(val));
            i += 1;
        }
    }
    return new DecodedSegment(Mode.ALPHANUMERIC.modeBits, sb.toString(), new DirectBuffer(0));
}

function decodeByte(buffer: BitBuffer, version: int): DecodedSegment {
    const count: int = buffer.readBits(Mode.BYTE.numCharCountBits(version));
    const buf: DirectBuffer = new DirectBuffer(count);
    for (let i = 0; i < count; i++)
        buf.writeInt8(i, buffer.readBits(8));
    const usedBytes: OutI32 = new OutI32();
    const text: string = buf.decodeToString(0, count, usedBytes);
    return new DecodedSegment(Mode.BYTE.modeBits, text, buf);
}

function decodeKanji(buffer: BitBuffer, version: int): DecodedSegment {
    const count: int = buffer.readBits(Mode.KANJI.numCharCountBits(version));
    const buf: DirectBuffer = new DirectBuffer(count * 2);
    for (let i = 0; i < count; i++) {
        const val: int = buffer.readBits(13);
        let sjis: int;
        if (val < 0x0400) {
            sjis = val + 0x8140;
        } else {
            sjis = val - 0x0400 + 0xC140;
        }
        buf.writeInt8(i * 2, (sjis >> 8).toByte());
        buf.writeInt8(i * 2 + 1, (sjis & 0xFF).toByte());
    }
    return new DecodedSegment(Mode.KANJI.modeBits, "", buf);
}

function decodeEci(buffer: BitBuffer): void {
    const firstByte: int = buffer.readBits(8);
    if (firstByte < 0x80) {
        // 1-byte ECI
    } else if ((firstByte & 0xC0) == 0x80) {
        buffer.readBits(8);
    } else if ((firstByte & 0xE0) == 0xC0) {
        buffer.readBits(16);
    }
}

export function concatenateSegments(segments: DecodedSegment[]): string {
    let sb: StringBuilder = new StringBuilder();
    for (const seg of segments)
        sb.append(seg.text);
    return sb.toString();
}

export function extractBytes(segments: DecodedSegment[]): DirectBuffer {
    let totalLen: int = 0;
    for (const seg of segments)
        totalLen += seg.bytes.length();
    const result: DirectBuffer = new DirectBuffer(totalLen);
    let offset: int = 0;
    for (const seg of segments) {
        if (seg.bytes.length() > 0) {
            result.copyFrom(seg.bytes, 0, offset, seg.bytes.length());
            offset += seg.bytes.length();
        }
    }
    return result;
}
