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

// QR Code data segment class, ported from qrcodegen.ets.

import { Mode } from "./shared/qrcode-shared"
import { DirectBuffer, BitBuffer, encodeStringToDirectBuffer } from "arktsx.io"

export class QrSegment {
    public static makeBytes(data: DirectBuffer): QrSegment {
        return new QrSegment(Mode.BYTE, data.length(), "", 0, data);
    }

    public static makeNumeric(digits: string): QrSegment {
        if (!QrSegment.isNumeric(digits))
            throw new RangeError("String contains non-numeric characters");
        return new QrSegment(Mode.NUMERIC, digits.length, digits, 0, null);
    }

    public static makeAlphanumeric(text: string): QrSegment {
        if (!QrSegment.isAlphanumeric(text))
            throw new RangeError("String contains unencodable characters in alphanumeric mode");
        return new QrSegment(Mode.ALPHANUMERIC, text.length, text, 0, null);
    }

    public static makeSegments(text: string): QrSegment[] {
        if (text == "")
            return [];
        else if (QrSegment.isNumeric(text))
            return [QrSegment.makeNumeric(text)];
        else if (QrSegment.isAlphanumeric(text))
            return [QrSegment.makeAlphanumeric(text)];
        else {
            const buf: DirectBuffer = new DirectBuffer(text.length * 4);
            const len: int = encodeStringToDirectBuffer(text, buf);
            buf.shrink(len);
            return [QrSegment.makeBytes(buf)];
        }
    }

    public static makeEci(assignVal: int): QrSegment {
        if (assignVal < 0)
            throw new RangeError("ECI assignment value out of range");
        return new QrSegment(Mode.ECI, 0, "", assignVal, null);
    }

    public static isNumeric(text: string): boolean {
        return QrSegment.NUMERIC_REGEX.test(text);
    }

    public static isAlphanumeric(text: string): boolean {
        return QrSegment.ALPHANUMERIC_REGEX.test(text);
    }

    public readonly mode: Mode
    public readonly numChars: int
    private readonly textData: string
    private readonly intValue: int
    private readonly byteData: DirectBuffer | null

    private constructor(mode: Mode, numChars: int, textData: string, intValue: int, byteData: DirectBuffer | null) {
        if (numChars < 0)
            throw new RangeError("Invalid argument");
        this.mode = mode
        this.numChars = numChars
        this.textData = textData
        this.intValue = intValue
        this.byteData = byteData
    }

    public get totalBitLength(): int {
        if (this.mode == Mode.BYTE) {
            const bd: DirectBuffer | null = this.byteData;
            if (bd != null) return bd.length() * 8;
        } else if (this.mode == Mode.NUMERIC) {
            return QrSegment.numericBitLength(this.textData);
        } else if (this.mode == Mode.ALPHANUMERIC) {
            return QrSegment.alphanumericBitLength(this.textData);
        } else if (this.mode == Mode.ECI) {
            const v: int = this.intValue;
            if (v < (1 << 7)) return 8;
            if (v < (1 << 14)) return 16;
            return 24;
        }
        return 0;
    }

    public appendTo(writer: BitBuffer): void {
        if (this.mode == Mode.BYTE) {
            const bd: DirectBuffer | null = this.byteData;
            if (bd != null) {
                for (let i = 0; i < bd.length(); i++)
                    writer.writeBits(bd.readInt8(i) & 0xFF, 8);
            }
        } else if (this.mode == Mode.NUMERIC) {
            const d: string = this.textData;
            for (let i = 0; i < d.length;) {
                const n: int = Math.min(d.length - i, 3).toInt();
                writer.writeBits(parseInt(d.substring(i, i + n), 10).toInt(), n * 3 + 1);
                i += n;
            }
        } else if (this.mode == Mode.ALPHANUMERIC) {
            const d: string = this.textData;
            let i: int;
            for (i = 0; i + 2 <= d.length; i += 2) {
                let temp: int = QrSegment.ALPHANUMERIC_CHARSET.indexOf(d.charAt(i)) * 45;
                temp += QrSegment.ALPHANUMERIC_CHARSET.indexOf(d.charAt(i + 1));
                writer.writeBits(temp, 11);
            }
            if (i < d.length)
                writer.writeBits(QrSegment.ALPHANUMERIC_CHARSET.indexOf(d.charAt(i)), 6);
        } else if (this.mode == Mode.ECI) {
            const v: int = this.intValue;
            if (v < (1 << 7)) {
                writer.writeBits(v, 8);
            } else if (v < (1 << 14)) {
                writer.writeBits(0b10, 2);
                writer.writeBits(v, 14);
            } else {
                writer.writeBits(0b110, 3);
                writer.writeBits(v, 21);
            }
        }
    }

    private static numericBitLength(digits: string): int {
        let bits: int = 0;
        for (let i = 0; i < digits.length;) {
            const n: int = Math.min(digits.length - i, 3).toInt();
            bits += n * 3 + 1;
            i += n;
        }
        return bits;
    }

    private static alphanumericBitLength(text: string): int {
        return (text.length / 2).toInt() * 11 + (text.length % 2 != 0 ? 6 : 0);
    }

    public static getTotalBits(segs: QrSegment[], version: int): int {
        const INT32_MAX: int = 2_147_483_647;
        let result: int = 0;
        for (const seg of segs) {
            const ccbits: int = seg.mode.numCharCountBits(version);
            if (seg.numChars >= (1 << ccbits))
                return INT32_MAX;
            result += 4 + ccbits + seg.totalBitLength;
        }
        return result;
    }

    private static readonly NUMERIC_REGEX: RegExp = new RegExp("^[0-9]*$");
    private static readonly ALPHANUMERIC_REGEX: RegExp = new RegExp("^[A-Z0-9 $%*+.\/:-]*$");
    public static readonly ALPHANUMERIC_CHARSET: string = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:";
}
