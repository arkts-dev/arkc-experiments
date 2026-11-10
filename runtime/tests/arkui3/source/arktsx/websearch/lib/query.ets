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

import { encodeStringToDataBuffer } from "arktsx.http-client"

/**
 * Percent-encodes a string over its UTF-8 byte sequence (RFC 3986 unreserved
 * set kept literal). arktsx.io's encodeURIComponent percent-encodes UTF-16
 * code units instead, which produces invalid URIs for any non-ASCII input
 * (e.g. Cyrillic search queries), so this encoder reuses http-client's
 * string-to-UTF-8 conversion and works on the bytes directly.
 */
export function utf8PercentEncode(text: string): string {
    if (text.length === 0) {
        return ""
    }
    const buffer = encodeStringToDataBuffer(text)
    const parts: Array<string> = []
    for (let i: int = 0; i < buffer.length(); i++) {
        const byteValue = buffer.readInt8(i) & 0xFF
        if (isUnreserved(byteValue)) {
            parts.push(String.fromCharCode(byteValue))
        } else {
            parts.push(`%${byteValue.toString(16).toUpperCase().padStart(2, "0")}`)
        }
    }
    buffer.close()
    return parts.join("")
}

/**
 * Joins non-empty "name=value" entries with "&". Empty entries let callers
 * build parameter lists with conditional fields inline.
 */
export function buildQuery(pairs: Array<string>): string {
    const present: Array<string> = []
    for (let i: int = 0; i < pairs.length; i++) {
        if (pairs[i].length > 0) {
            present.push(pairs[i])
        }
    }
    return present.join("&")
}

function isUnreserved(byteValue: int): boolean {
    if (byteValue >= 48 && byteValue <= 57) {
        return true
    }
    if (byteValue >= 65 && byteValue <= 90) {
        return true
    }
    if (byteValue >= 97 && byteValue <= 122) {
        return true
    }
    return byteValue === 45 || byteValue === 95 || byteValue === 46 || byteValue === 126
}
