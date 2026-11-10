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

// Shared character-code table for the parser and the element serializer.
export const CHAR_TAB: int = 9
export const CHAR_LF: int = 10
export const CHAR_CR: int = 13
export const CHAR_SPACE: int = 32
export const CHAR_DOUBLE_QUOTE: int = 34
export const CHAR_HASH: int = 35
export const CHAR_AMPERSAND: int = 38
export const CHAR_APOSTROPHE: int = 39
export const CHAR_HYPHEN: int = 45
export const CHAR_PERIOD: int = 46
export const CHAR_SLASH: int = 47
export const CHAR_DIGIT_ZERO: int = 48
export const CHAR_DIGIT_NINE: int = 57
export const CHAR_COLON: int = 58
export const CHAR_SEMICOLON: int = 59
export const CHAR_LT: int = 60
export const CHAR_EQUALS: int = 61
export const CHAR_GT: int = 62
export const CHAR_UPPER_A: int = 65
export const CHAR_UPPER_F: int = 70
export const CHAR_UPPER_Z: int = 90
export const CHAR_LBRACKET: int = 91
export const CHAR_RBRACKET: int = 93
export const CHAR_UNDERSCORE: int = 95
export const CHAR_LOWER_A: int = 97
export const CHAR_LOWER_F: int = 102
export const CHAR_LOWER_X: int = 120
export const CHAR_LOWER_Z: int = 122
export const CHAR_BOM: int = 65279

export function isXmlWhitespaceCode(code: int): boolean {
    return code === CHAR_SPACE || code === CHAR_TAB || code === CHAR_LF || code === CHAR_CR
}

export function isXmlWhitespaceText(text: string): boolean {
    for (let i: int = 0; i < text.length; i++) {
        if (!isXmlWhitespaceCode(text.charCodeAt(i))) {
            return false
        }
    }
    return true
}
