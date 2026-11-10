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

/**
 * Character-by-character string equality using charCodeAt.
 * Workaround for Panda runtime string interning bug: after ~150 interned strings,
 * === on strings with identical content may return false because pointers diverge.
 */
export function stringsEqual(a: string, b: string): boolean {
    const lenA = a.length
    const lenB = b.length
    if (lenA !== lenB) return false
    for (let i = 0; i < lenA; i++) {
        if (a.charCodeAt(i) !== b.charCodeAt(i)) return false
    }
    return true
}

/**
 * Map.get with char-by-char fallback for string keys.
 * Uses stringsEqual to work around Panda string interning bug.
 */
export function mapGetStringKey<V>(map: Map<string, V>, key: string): V | undefined {
    for (const k of map.keys()) {
        if (stringsEqual(k, key)) {
            return map.get(k)
        }
    }
    return undefined
}

/**
 * Map.has with char-by-char fallback for string keys.
 */
export function mapHasStringKey<V>(map: Map<string, V>, key: string): boolean {
    for (const k of map.keys()) {
        if (stringsEqual(k, key)) {
            return true
        }
    }
    return false
}

/**
 * Map.delete with char-by-char fallback for string keys.
 * Returns true if a matching key was found and deleted.
 */
export function mapDeleteStringKey<V>(map: Map<string, V>, key: string): boolean {
    for (const k of map.keys()) {
        if (stringsEqual(k, key)) {
            map.delete(k)
            return true
        }
    }
    return false
}
