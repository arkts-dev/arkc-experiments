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

// `std/json`, as a host module on the bridge — the language's own library, written
// the way an application writes one.
//
// It is a *data* codec, and that is the whole point of its shape: it walks DEAL
// values and emits JSON-shaped ones, tagging a class instance as an object
//
//   { "__kind": "class", "__classname": "@module/Class", ...fields }
//
// and decoding to plain tables, tags and all — so a parsed document's `item` reads
// as a `table` whose `__classname` says which class it came from. Reconstructing an
// instance is what the per-class `C$fromJson` is for (the `@jsonable` pragma), not
// what a codec does.
//
// Bytes and functions have no JSON representation and are refused with the code and
// the wording the language's own suite pins: E8001 "unsupported type for JSON
// encoding: bytes".
//
// The encoding is written out here rather than routed through `jsonx` — the
// package's usual JSON writer — because the shape is not an arbitrary one: the
// language's corpus reads `__kind`/`__classname` back verbatim and compares whole
// documents as text, so the field order and the escaping have to be exactly this.
// It is the tagged encoding the corpus specifies, not a general encoder.
//
// The two functions declare *no* argument types, and exactly one declared result:
// `stringify` takes whatever the program hands it — a scalar, an array, a null —
// which is not a shape DEAL's type language can name, so the host owns the check and
// the message. `parse` declares no result for the same reason: the document decides.

import { Value, ValueKind } from "./runtime"
import { HostError, HostModule, hostFunction, param, textType } from "./deal-host"

/** The module, ready to be part of a host. */
export function jsonModule(): HostModule {
    return new HostModule("std/json", [
        hostFunction("stringify", [param("value")], textType(), (args: Value[]): Value => {
            return Value.ofString(encode(args[0]))
        }),
        hostFunction("parse", [param("text", textType())], undefined, (args: Value[]): Value => {
            return decode(args[0].stringValue)
        }),
    ])
}

// --- encoding ----------------------------------------------------------------

/** The JSON text for a value, or the refusal that says why there is none. */
export function encode(value: Value): string {
    return encodeAt(value, [])
}

/**
 * How deep a document may nest. The reader and the writer both recurse per level,
 * and the source of a document is a program value — written by hand or by a model —
 * so an unbounded depth is a stack the program gets to choose. The repo's own
 * scanners guard the same way (`lib/parser.ets` keeps a depth limit for this).
 */
const MAX_DEPTH = 256

/** DEAL's `int` range: a whole number past it is a `number`, not an int. */
const INT32_MAX = 2147483647
const INT32_MIN = -2147483648

/**
 * [path] is the chain of containers currently being written: a value that appears
 * in its own ancestry is a cycle, and JSON has no way to write one.
 */
function encodeAt(value: Value, path: Value[]): string {
    const kind = value.kind
    if (kind === ValueKind.Null) return "null"
    if (kind === ValueKind.Bool) return value.boolValue ? "true" : "false"
    if (kind === ValueKind.IntValue) return `${value.longValue}`
    if (kind === ValueKind.DoubleValue) return numberText(value.doubleValue)
    if (kind === ValueKind.StringValue) return quote(value.stringValue)
    if (kind === ValueKind.Bytes) {
        throw new HostError("E8001", "unsupported type for JSON encoding: bytes")
    }
    if (kind === ValueKind.Function || kind === ValueKind.Action) {
        throw new HostError("E8001", "unsupported type for JSON encoding: function")
    }
    if (kind !== ValueKind.ArrayValue && kind !== ValueKind.ObjectValue) {
        throw new HostError("E8001", `unsupported type for JSON encoding: ${kind}`)
    }
    if (path.length >= MAX_DEPTH) {
        throw new HostError("E8001", `JSON nesting past ${MAX_DEPTH} levels`)
    }
    for (const seen of path) {
        if (seen === value) {
            throw new HostError("E8001", "cyclic value cannot be encoded as JSON")
        }
    }
    path.push(value)
    let written = ""
    if (kind === ValueKind.ArrayValue) {
        const parts: string[] = []
        for (const element of value.elements) {
            parts.push(encodeAt(element, path))
        }
        written = `[${parts.join(",")}]`
    } else if (value.className.length === 0 && !value.hasStringKeys()
        && value.intCount() > 0 && value.isArrayShaped()) {
        // The table JSON described as an array is written back as one, which is what
        // makes `stringify(parse("[1,2]"))` the same document it started as. A table
        // with *string* keys as well is a hybrid, and an object is the encoding that
        // can carry both — so it falls through to the object arm below, where the
        // integer keys are spelled as the decimal strings JSON requires.
        const parts: string[] = []
        for (const at of value.intKeysAscending()) {
            parts.push(encodeAt(value.intAt(at)!, path))
        }
        written = `[${parts.join(",")}]`
    } else {
        const parts: string[] = []
        if (value.className.length > 0) {
            // The tag the corpus reads back: `__kind` says what this is, and
            // `__classname` says which class, in `@module/Class` form.
            parts.push(`"__kind":"class"`)
            parts.push(`"__classname":${quote(value.className)}`)
        }
        value.fields.forEach((field: Value, key: string): void => {
            parts.push(`${quote(key)}:${encodeAt(field, path)}`)
        })
        for (const at of value.intKeysAscending()) {
            parts.push(`${quote(`${at}`)}:${encodeAt(value.intAt(at)!, path)}`)
        }
        written = `{${parts.join(",")}}`
    }
    path.pop()
    return written
}

/** A number as JSON writes it: a double that is whole still reads as a number. */
function numberText(value: double): string {
    if (Number.isNaN(value) || !Number.isFinite(value)) {
        throw new HostError("E8001", "unsupported type for JSON encoding: non-finite number")
    }
    return `${value}`
}

/** A string, quoted and escaped. */
function quote(text: string): string {
    let written = "\""
    for (let i = 0; i < text.length; i++) {
        const code = text.charCodeAt(i).toInt()
        const character = text.substring(i, i + 1)
        if (character === "\"") written += "\\\""
        else if (character === "\\") written += "\\\\"
        else if (code === 10) written += "\\n"
        else if (code === 13) written += "\\r"
        else if (code === 9) written += "\\t"
        else if (code < 32) written += `\\u${hex4(code)}`
        else written += character
    }
    return written + "\""
}

function hex4(code: int): string {
    const digits = "0123456789abcdef"
    let written = ""
    for (let shift = 12; shift >= 0; shift = shift - 4) {
        written += digits.substring((code >> shift) & 15, ((code >> shift) & 15) + 1)
    }
    return written
}

/** The value a JSON document describes — what `std/json.parse` and `C$fromJson` read. */
export function decode(text: string): Value {
    return new JsonReader(text).document()
}

// --- decoding ----------------------------------------------------------------

/**
 * A JSON document, read into DEAL values: objects become tables (their keys kept
 * as written, `__kind` and `__classname` included), arrays become arrays, and a
 * number with a fraction or an exponent becomes a `number` — everything else is an
 * `int`, because that is what it looks like.
 */
class JsonReader {
    private readonly text: string
    private at: int = 0
    /** Nesting, so a document of `[[[[…` cannot run the stack out. */
    private depth: int = 0

    constructor(text: string) {
        this.text = text
    }

    document(): Value {
        const value = this.value()
        this.skip()
        if (this.at < this.text.length) {
            throw this.invalid("trailing text")
        }
        return value
    }

    private value(): Value {
        this.skip()
        const character = this.peek()
        if (character === "{") return this.readObject()
        if (character === "[") return this.readArray()
        if (character === "\"") return Value.ofString(this.readString())
        if (this.literal("true")) return Value.ofBool(true)
        if (this.literal("false")) return Value.ofBool(false)
        if (this.literal("null")) return Value.ofNull()
        return this.readNumber()
    }

    private readObject(): Value {
        this.enter()
        this.at = this.at + 1
        const table = Value.ofObject()
        this.skip()
        if (this.peek() === "}") {
            this.at = this.at + 1
            this.depth = this.depth - 1
            return table
        }
        while (true) {
            this.skip()
            const key = this.readString()
            this.skip()
            this.expect(":")
            table.set(key, this.value())
            this.skip()
            const character = this.peek()
            if (character === ",") {
                this.at = this.at + 1
                continue
            }
            this.expect("}")
            this.depth = this.depth - 1
            return table
        }
    }

    /** One level deeper, or the refusal that says the document is unreasonable. */
    private enter(): void {
        this.depth = this.depth + 1
        if (this.depth > MAX_DEPTH) {
            throw this.invalid(`nesting past ${MAX_DEPTH} levels`)
        }
    }

    private readArray(): Value {
        this.enter()
        this.at = this.at + 1
        // A JSON array describes a DEAL **table** whose keys are integers (v1.2).
        // The language has one container rather than two, and a table's integer
        // keys are a key space of their own — which is what makes
        // `json.parse("[10,20,30]")` assignable to a `table`, keeps those keys out
        // of `keys()`, and leaves a declared `T[]` boundary able to read the value
        // as a sequence while checking every element.
        const table = Value.ofObject()
        const list: Value[] = []
        this.skip()
        if (this.peek() === "]") {
            this.at = this.at + 1
            this.depth = this.depth - 1
            return table
        }
        while (true) {
            list.push(this.value())
            this.skip()
            const character = this.peek()
            if (character === ",") {
                this.at = this.at + 1
                continue
            }
            this.expect("]")
            this.depth = this.depth - 1
            for (let i = 0; i < list.length; i++) {
                table.setInt(i, list[i])
            }
            return table
        }
    }

    private readString(): string {
        this.expect("\"")
        let text = ""
        while (true) {
            if (this.at >= this.text.length) {
                throw this.invalid("unterminated string")
            }
            const character = this.peek()
            this.at = this.at + 1
            if (character === "\"") {
                return text
            }
            if (character !== "\\") {
                text += character
                continue
            }
            const escape = this.peek()
            this.at = this.at + 1
            if (escape === "\"") text += "\""
            else if (escape === "\\") text += "\\"
            else if (escape === "/") text += "/"
            else if (escape === "b") text += "\b"
            else if (escape === "f") text += "\f"
            else if (escape === "n") text += "\n"
            else if (escape === "r") text += "\r"
            else if (escape === "t") text += "\t"
            else if (escape === "u") {
                const code = this.hex4()
                text += String.fromCharCode(code)
            } else {
                throw this.invalid(`unknown escape \\${escape}`)
            }
        }
    }

    private hex4(): int {
        let value = 0
        for (let i = 0; i < 4; i++) {
            const character = this.peek()
            const digit = digitOf(character)
            if (digit < 0) {
                throw this.invalid("a \\u escape needs four hex digits")
            }
            value = value * 16 + digit
            this.at = this.at + 1
        }
        return value
    }

    private readNumber(): Value {
        const start = this.at
        while (this.at < this.text.length && isNumberCharacter(this.peek())) {
            this.at = this.at + 1
        }
        const written = this.text.substring(start, this.at)
        if (written.length === 0) {
            throw this.invalid("a value")
        }
        const numeric = Double.parseFloat(written)
        const whole = !written.includes(".") && !written.includes("e") && !written.includes("E")
        // A whole number is an `int` only while it fits one. Past that it is a
        // `number`: DEAL's `int` is 32-bit, and handing a program an int it could
        // never have computed would be laundering a value across the boundary that
        // no arithmetic path can produce.
        if (whole && numeric >= INT32_MIN.toDouble() && numeric <= INT32_MAX.toDouble()) {
            return Value.ofInt(numeric.toLong())
        }
        return Value.ofDouble(numeric)
    }

    private literal(word: string): boolean {
        if (this.text.substring(this.at, this.at + word.length) !== word) {
            return false
        }
        this.at = this.at + word.length
        return true
    }

    private expect(character: string): void {
        if (this.peek() !== character) {
            throw this.invalid(`'${character}'`)
        }
        this.at = this.at + 1
    }

    private skip(): void {
        while (this.at < this.text.length) {
            const character = this.peek()
            if (character === " " || character === "\t" || character === "\n" || character === "\r") {
                this.at = this.at + 1
                continue
            }
            return
        }
    }

    private peek(): string {
        return this.at < this.text.length ? this.text.substring(this.at, this.at + 1) : ""
    }

    private invalid(what: string): HostError {
        return new HostError("E8001", `invalid JSON: expected ${what} at offset ${this.at}`)
    }
}

function digitOf(character: string): int {
    if (character >= "0" && character <= "9") return character.charCodeAt(0).toInt() - 48
    if (character >= "a" && character <= "f") return character.charCodeAt(0).toInt() - 87
    if (character >= "A" && character <= "F") return character.charCodeAt(0).toInt() - 55
    return -1
}

function isNumberCharacter(character: string): boolean {
    return (character >= "0" && character <= "9")
        || character === "-" || character === "+" || character === "."
        || character === "e" || character === "E"
}
