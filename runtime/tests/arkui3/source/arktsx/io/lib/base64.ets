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


import { DataBuffer, DirectBuffer, encodeStringToDirectBuffer } from "./stream"
import { Libc } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"

/**
 * Base64 encode a DataBuffer. Uses native C++ for DirectBuffer (zero-copy),
 * falls back to copying bytes for other DataBuffer implementations.
 */
export function base64EncodeBuffer(buf: DataBuffer): string {
    if (buf.length() === 0) {
        return ""
    }
    if (buf instanceof DirectBuffer) {
        return Libc.base64Encode(buf.address(), buf.length())
    }
    const tmp = new DirectBuffer(buf.length())
    for (let i: int = 0; i < buf.length(); i++) {
        tmp.writeInt8(i, buf.readInt8(i))
    }
    const result = Libc.base64Encode(tmp.address(), tmp.length())
    tmp.close()
    return result
}

/**
 * Base64 decode a string into a new DirectBuffer. Uses native C++ decoder.
 * @returns Decoded DirectBuffer, or empty DirectBuffer on invalid input
 */
export function base64DecodeToBuffer(base64: string): DataBuffer {
    if (base64.length === 0) {
        return new DirectBuffer(0)
    }
    // Calculate max output size: 3 bytes per 4 base64 chars
    const maxLen = (base64.length * 3) / 4
    const buf = new DirectBuffer(maxLen)
    const decoded = Libc.base64Decode(base64, buf.address(), maxLen)
    if (decoded < 0) {
        buf.close()
        throw new Error("Invalid Base64 input")
    }
    if (decoded < maxLen) {
        buf.shrink(decoded)
    }
    return buf
}

/**
 * Base64 encoding and decoding utilities (RFC 4648).
 * All encoding/decoding is performed by native C++ for efficiency.
 */
export class Base64 {
    /**
     * Encode a byte array to Base64 string
     */
    static encode(data: ValueArray<byte>): string {
        if (data.length === 0) {
            return ""
        }
        const tmp = new DirectBuffer(data.length)
        for (let i: int = 0; i < data.length; i++) {
            tmp.writeInt8(i, data[i]!)
        }
        const result = Libc.base64Encode(tmp.address(), data.length)
        tmp.close()
        return result
    }

    /**
     * Encode a string to Base64 string using UTF-8 encoding
     */
    static encodeString(text: string): string {
        const maxBytes = text.length * 4
        const buf = new DirectBuffer(maxBytes)
        const bytesWritten = Libc.stringToData(text, buf.address(), 0, maxBytes)
        if (bytesWritten <= 0) {
            buf.close()
            return ""
        }
        if (bytesWritten < maxBytes) {
            buf.shrink(bytesWritten)
        }
        const result = Libc.base64Encode(buf.address(), buf.length())
        buf.close()
        return result
    }

    /**
     * Decode a Base64 string to string (assuming UTF-8 encoding)
     */
    static decodeToString(base64: string): string {
        const buf = base64DecodeToBuffer(base64)
        try {
            if (buf.length() === 0) {
                return ""
            }
            const usedBytes = new OutI32()
            return buf.decodeToString(0, buf.length(), usedBytes)
        } finally {
            buf.close()
        }
    }

    /**
     * Encode a DataBuffer to Base64 string. Uses native C++ for DirectBuffer.
     */
    static encodeBuffer(buffer: DataBuffer): string {
        return base64EncodeBuffer(buffer)
    }

    /**
     * Decode a Base64 string to DataBuffer. Uses native C++ decoder.
     * @throws Error if input contains invalid characters
     */
    static decodeToBuffer(base64: string): DataBuffer {
        return base64DecodeToBuffer(base64)
        }
}
