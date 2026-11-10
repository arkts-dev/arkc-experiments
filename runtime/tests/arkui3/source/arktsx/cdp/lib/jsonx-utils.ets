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

// Readers that paper over jsonx's typing quirks — the same helpers live in
// arktsx/qa/lib/jsonx-utils.ets, but cdp must not depend on qa (that would
// invert the dependency graph). Only readers, no builders: construction uses
// `new jsonx.JsonElement()` + `setElement` / `JsonElement.createX` directly.

/** Read a string field; throws with the key in the message when absent or not a string. */
export function readString(element: jsonx.JsonElement, key: string): string {
    const value = element.tryGetElement(key)
    if (value === undefined || value.jsonType != jsonx.JsonType.JsonString) {
        throw new Error(`expected string field '${key}'`)
    }
    return value.asString()
}

/** Read a string field; undefined when absent or not a string. */
export function optString(element: jsonx.JsonElement, key: string): string | undefined {
    const value = element.tryGetElement(key)
    if (value === undefined || value.jsonType != jsonx.JsonType.JsonString) {
        return undefined
    }
    return value.asString()
}

/**
 * Read an integer field. JSON numbers parse as doubles in jsonx (and
 * asInteger() throws on doubles), so the value is read as a double and
 * narrowed with Double.toInt().
 */
export function readInt(element: jsonx.JsonElement, key: string): int {
    const value = element.tryGetElement(key)
    if (value === undefined || value.jsonType != jsonx.JsonType.JsonNumber) {
        throw new Error(`expected number field '${key}'`)
    }
    return Double.toInt(value.asDouble())
}

/** Read a double field; throws with the key in the message when absent. */
export function readDouble(element: jsonx.JsonElement, key: string): double {
    const value = element.tryGetElement(key)
    if (value === undefined || value.jsonType != jsonx.JsonType.JsonNumber) {
        throw new Error(`expected number field '${key}'`)
    }
    return value.asDouble()
}

/**
 * Read a boolean field. jsonx has no JsonBoolean: true and false are the
 * distinct types JsonTrue / JsonFalse.
 */
export function readBool(element: jsonx.JsonElement, key: string): boolean {
    const value = element.tryGetElement(key)
    if (value === undefined) {
        throw new Error(`expected boolean field '${key}'`)
    }
    return value.jsonType == jsonx.JsonType.JsonTrue
}

/** Read a boolean field; false when absent or not JSON-true (tolerant variant). */
export function optBool(element: jsonx.JsonElement, key: string): boolean {
    const value = element.tryGetElement(key)
    if (value === undefined) {
        return false
    }
    return value.jsonType == jsonx.JsonType.JsonTrue
}

/**
 * The params object of an event, or an empty element when the event carries
 * none — callers can index into the result unconditionally.
 */
export function optParams(event: jsonx.JsonElement): jsonx.JsonElement {
    const params = event.tryGetElement("params")
    if (params !== undefined) {
        return params
    }
    return new jsonx.JsonElement()
}
