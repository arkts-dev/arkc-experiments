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
 * Shared jsonx helpers for @arktsx/qa.
 *
 * One place for the member-name rules that otherwise scatter across the
 * package: booleans are JsonType.JsonTrue/JsonFalse (there is no
 * JsonBoolean), absent strings read as "" while optString preserves
 * undefined. Numeric reads should use the stdlib try* chain directly rather
 * than new wrappers here: `el.tryGetElement(key)?.tryAsLong() ?? 0` (longs
 * are stored as true long — never `asDouble().toLong()`, which narrows
 * through double and throws RangeError past the 2^53 safe range; the try*
 * accessors return undefined on absent/wrong-typed values instead of
 * throwing).
 */

export function parseJson(text: string): jsonx.JsonElement {
    return JSON.parseJsonElement(text)
}

/** Parse or undefined — for inputs whose malformed form is a test finding, not a crash. */
export function tryParseJson(text: string): jsonx.JsonElement | undefined {
    try {
        return JSON.parseJsonElement(text)
    } catch (_) {
        return undefined
    }
}

/**
 * Bridge from typed interface instances to JsonElement: stringify then
 * parse. The framework's response objects are interface instances (see
 * ComponentHierarchyDumper); grasp handlers must return JsonElement.
 */
export function jsonOf(obj: object): jsonx.JsonElement {
    return JSON.parseJsonElement(JSON.stringify(obj))
}

/** Build a JsonElement object imperatively — grasp response shape. */
export function jsonObj(build: (el: jsonx.JsonElement) => void): jsonx.JsonElement {
    const el = new jsonx.JsonElement()
    build(el)
    return el
}

export function readString(el: jsonx.JsonElement, key: string): string {
    const v = el.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonString) {
        return ""
    }
    return v.asString()
}

export function optString(el: jsonx.JsonElement, key: string): string | undefined {
    const v = el.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonString) {
        return undefined
    }
    return v.asString()
}

export function readInt(el: jsonx.JsonElement, key: string): int {
    const v = el.tryGetElement(key)
    if (v === undefined || v.jsonType !== jsonx.JsonType.JsonNumber) {
        return 0
    }
    return Double.toInt(v.asDouble())
}

export function readBool(el: jsonx.JsonElement, key: string): boolean {
    const v = el.tryGetElement(key)
    return v !== undefined && v.jsonType === jsonx.JsonType.JsonTrue
}

export function readBoolOr(el: jsonx.JsonElement, key: string, fallback: boolean): boolean {
    const v = el.tryGetElement(key)
    if (v === undefined) {
        return fallback
    }
    return v.jsonType === jsonx.JsonType.JsonTrue
}

export function hasKey(el: jsonx.JsonElement, key: string): boolean {
    return el.tryGetElement(key) !== undefined
}
