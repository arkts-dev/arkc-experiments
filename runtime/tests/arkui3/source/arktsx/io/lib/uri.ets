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

/**
 * URI encoding and decoding utilities (RFC 3986)
 * Provides functions similar to JavaScript's encodeURIComponent and decodeURIComponent
 */

/**
 * Decode a percent-encoded string (URI component)
 * Handles %-encoded sequences (UTF-8 percent encoding)
 * Throws URIError for invalid percent sequences (matching standard behavior)
 *
 * @param encoded - The percent-encoded string
 * @returns Decoded string
 */
export function decodeURIComponent(encoded: string): string {
    let result = ""
    let i = 0
    while (i < encoded.length) {
        const ch = encoded.charAt(i).toString()
        if (ch === "%" && i + 2 < encoded.length) {
            const hex = encoded.substring(i + 1, i + 3)
            // Validate hex digits
            const hexChar1 = hex.charAt(0).toString()
            const hexChar2 = hex.charAt(1).toString()
            const isHexDigit = (ch: string): boolean => {
                const code = ch.charCodeAt(0)
                return (code >= 48 && code <= 57) ||  // 0-9
                       (code >= 65 && code <= 70) ||  // A-F
                       (code >= 97 && code <= 102)    // a-f
            }
            if (isHexDigit(hexChar1) && isHexDigit(hexChar2)) {
                const code = parseInt(hex, 16)
                result += String.fromCharCode(code.toInt())
                i += 3
                continue
            } else {
                throw new Error(`URIError: URI malformed`)
            }
        }
        result += ch
        i++
    }
    return result
}

/**
 * Lenient version of decodeURIComponent that leaves invalid percent sequences as-is
 * Useful for parsing query parameters where malformed encoding should be tolerated
 *
 * @param encoded - The percent-encoded string
 * @returns Decoded string with invalid sequences preserved
 */
export function decodeURIComponentLenient(encoded: string): string {
    let result = ""
    let i = 0
    while (i < encoded.length) {
        const ch = encoded.charAt(i).toString()
        if (ch === "%" && i + 2 < encoded.length) {
            const hex = encoded.substring(i + 1, i + 3)
            // Check if both characters are valid hex digits
            const hexChar1 = hex.charAt(0).toString()
            const hexChar2 = hex.charAt(1).toString()
            const isHexDigit = (ch: string): boolean => {
                const code = ch.charCodeAt(0)
                return (code >= 48 && code <= 57) ||  // 0-9
                       (code >= 65 && code <= 70) ||  // A-F
                       (code >= 97 && code <= 102)    // a-f
            }
            if (isHexDigit(hexChar1) && isHexDigit(hexChar2)) {
                const code = parseInt(hex, 16)
                result += String.fromCharCode(code.toInt())
                i += 3
                continue
            }
            // If not valid hex, leave the % and continue (will add ch which is "%")
        }
        result += ch
        i++
    }
    return result
}

/**
 * Check if a character is safe for URI component (does not need encoding)
 * Safe characters: A-Z, a-z, 0-9, '-', '_', '.', '~', '!', '*', ''', '(', ')'
 */
function isUriComponentSafe(ch: string): boolean {
    const code = ch.charCodeAt(0)
    // A-Z
    if (code >= 65 && code <= 90) return true
    // a-z
    if (code >= 97 && code <= 122) return true
    // 0-9
    if (code >= 48 && code <= 57) return true
    // Safe punctuation: '-', '_', '.', '~', '!', '*', ''', '(', ')'
    if (code === 45 || code === 95 || code === 46 || code === 126 ||
        code === 33 || code === 42 || code === 39 || code === 40 || code === 41) {
        return true
    }
    return false
}

/**
 * Percent-encode a string for use in URI component
 * Encodes all characters except safe ones
 *
 * @param str - The string to encode
 * @returns Percent-encoded string
 */
export function encodeURIComponent(str: string): string {
    let result = ""
    for (let i = 0; i < str.length; i++) {
        const ch = str.charAt(i).toString()
        if (isUriComponentSafe(ch)) {
            result += ch
        } else {
            const code = str.charCodeAt(i)
            // Percent-encode as two uppercase hex digits
            result += "%" + code.toString(16).toUpperCase().padStart(2, '0')
        }
    }
    return result
}