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

// The language's standard library — built as host modules, on the same bridge an
// application uses (`deal-host.ets`).
//
// DEAL's stdlib is not DEAL code: `std/*.d.deal` declares it and every backend
// supplies the bodies, exactly as a host supplies its own bindings. So `std/json`
// and `std/string` are written here with the declarations an application would write
// to publish `app/camera` — which is what keeps that seam honest, and what the
// self-improving runtime wants: a capability is a host module, whether it was written
// by hand or compiled from a generated `.deal`.
//
// The string functions count Unicode *scalar values*, not UTF-16 code units: DEAL
// defines a string as a sequence of scalars, so `length("😀")` is 1. The counting is
// `deal-runtime.ets`'s — the same function the compiled tier's `stringLength` calls,
// so one implementation of the rule reaches both tiers.

import { Libc } from "arktsx.libc"
import { Value } from "./runtime"
import {
    DealHost, HostError, HostModule, hostFunction, param,
    boolType, intType, numberType, textType, tableType, arrayOf, nullType,
} from "./deal-host"
import { scalarLength, isHighSurrogate, isLowSurrogate } from "./deal-runtime"
import { jsonModule } from "./deal-json"

/** Every standard module, in the order a host describes itself. */
export function standardModules(): HostModule[] {
    return [
        consoleModule(),
        stringModule(),
        mathModule(),
        tableModule(),
        jsonModule(),
        timeModule(),
    ]
}

/** The interpreter's default host: the language's own library, and nothing else. */
export function standardHost(): DealHost {
    return new DealHost(standardModules())
}

/** `std/console` — the one module whose effect is outside the program. */
function consoleModule(): HostModule {
    return new HostModule("std/console", [
        hostFunction("log", [param("x", textType())], nullType(), (args: Value[]): Value => {
            console.log(args[0].stringValue)
            return Value.ofNull()
        }),
        hostFunction("error", [param("x", textType())], nullType(), (args: Value[]): Value => {
            console.error(args[0].stringValue)
            return Value.ofNull()
        }),
    ], true)
}

/**
 * `std/string`. The scalar-value rule is the substance here: `substring` and
 * `length` count scalars, so a program that never mentions Unicode still gets the
 * language's rule for free.
 */
function stringModule(): HostModule {
    return new HostModule("std/string", [
        hostFunction("length", [param("s", textType())], intType(), (args: Value[]): Value => {
            return Value.ofInt(scalarLength(args[0].stringValue).toLong())
        }),
        hostFunction("substring", [param("s", textType()), param("start", intType()), param("end", intType())],
            textType(), (args: Value[]): Value => {
                return Value.ofString(scalarSubstring(args[0].stringValue,
                    args[1].longValue.toInt(), args[2].longValue.toInt()))
            }),
        hostFunction("contains", [param("s", textType()), param("part", textType())], boolType(),
            (args: Value[]): Value => Value.ofBool(args[0].stringValue.includes(args[1].stringValue))),
        hostFunction("startsWith", [param("s", textType()), param("part", textType())], boolType(),
            (args: Value[]): Value => Value.ofBool(args[0].stringValue.startsWith(args[1].stringValue))),
        hostFunction("endsWith", [param("s", textType()), param("part", textType())], boolType(),
            (args: Value[]): Value => Value.ofBool(args[0].stringValue.endsWith(args[1].stringValue))),
        hostFunction("replace", [param("s", textType()), param("old", textType()), param("to", textType())], textType(),
            (args: Value[]): Value =>
                Value.ofString(args[0].stringValue.replaceAll(args[1].stringValue, args[2].stringValue))),
        hostFunction("trim", [param("s", textType())], textType(),
            (args: Value[]): Value => Value.ofString(args[0].stringValue.trim())),
        hostFunction("split", [param("s", textType()), param("sep", textType())], arrayOf(textType()),
            (args: Value[]): Value => {
                const parts = Value.ofArray()
                for (const piece of args[0].stringValue.split(args[1].stringValue)) {
                    parts.push(Value.ofString(piece))
                }
                return parts
            }),
    ], true)
}

/** `std/math`. */
function mathModule(): HostModule {
    return new HostModule("std/math", [
        hostFunction("floor", [param("x", numberType())], numberType(),
            (args: Value[]): Value => Value.ofDouble(Math.floor(args[0].doubleValue).toDouble())),
        hostFunction("ceil", [param("x", numberType())], numberType(),
            (args: Value[]): Value => Value.ofDouble(Math.ceil(args[0].doubleValue).toDouble())),
        hostFunction("sqrt", [param("x", numberType())], numberType(),
            (args: Value[]): Value => Value.ofDouble(Math.sqrt(args[0].doubleValue).toDouble())),
        hostFunction("absInt", [param("x", intType())], intType(), (args: Value[]): Value => {
            const value = args[0].longValue
            if (value === INT32_MIN.toLong()) {
                // |−2³¹| is 2³¹, which is not an int: the suite pins this as E8004
                // rather than a silent wrap.
                throw new HostError("E8004", "int out of safe range")
            }
            return Value.ofInt(value < 0 ? -value : value)
        }),
        hostFunction("absNumber", [param("x", numberType())], numberType(),
            (args: Value[]): Value => Value.ofDouble(Math.abs(args[0].doubleValue).toDouble())),
        hostFunction("minInt", [param("a", intType()), param("b", intType())], intType(),
            (args: Value[]): Value => Value.ofInt(
                args[0].longValue < args[1].longValue ? args[0].longValue : args[1].longValue)),
        hostFunction("maxInt", [param("a", intType()), param("b", intType())], intType(),
            (args: Value[]): Value => Value.ofInt(
                args[0].longValue > args[1].longValue ? args[0].longValue : args[1].longValue)),
    ], true)
}

/** `std/table`: the keys of a table, in the order they were first written. */
function tableModule(): HostModule {
    return new HostModule("std/table", [
        hostFunction("keys", [param("t", tableType())], arrayOf(textType()), (args: Value[]): Value => {
            const keys = Value.ofArray()
            args[0].fields.forEach((_value: Value, key: string): void => {
                keys.push(Value.ofString(key))
            })
            return keys
        }),
    ], true)
}

/**
 * `std/time`. `nowMillis` is declared `(): int`, and the language's `int` is
 * signed 32-bit — so a contemporary epoch in milliseconds (≈1.8e12, past 2³¹ in
 * 1970) is *out of range*, and the language's answer to an out-of-range int is
 * E8004, not a wrapped number. The corpus pins exactly that
 * (`stdlib-edge/time-now-millis-positive`, whose name is the trap: the value is
 * positive and the case still expects the error). A `long` clock truncated to a
 * negative `int` would be the bug this shape exists to avoid.
 */
function timeModule(): HostModule {
    return new HostModule("std/time", [
        hostFunction("nowMillis", [], intType(), (args: Value[]): Value => {
            const millis = Libc.gettimeofday_us() / MICROS_PER_MILLI
            if (millis > INT32_MAX.toLong() || millis < INT32_MIN.toLong()) {
                throw new HostError("E8004", "int out of range")
            }
            return Value.ofInt(millis)
        }),
    ], true)
}

const INT32_MIN = -2147483648
const INT32_MAX = 2147483647
/** libc counts microseconds; DEAL's clock counts milliseconds. */
const MICROS_PER_MILLI: long = 1000

/** A slice by scalar index: scalars and UTF-16 units agree until a string is astral. */
function scalarSubstring(text: string, start: int, end: int): string {
    const from = unitIndexAt(text, start)
    const to = unitIndexAt(text, end)
    return to <= from ? "" : text.substring(from, to)
}

/** The UTF-16 index of the scalar at position `scalar` of the string. */
function unitIndexAt(text: string, scalar: int): int {
    let index: int = 0
    let seen: int = 0
    while (index < text.length && seen < scalar) {
        index += isHighSurrogate(text.charCodeAt(index).toInt())
            && index + 1 < text.length
            && isLowSurrogate(text.charCodeAt(index + 1).toInt()) ? 2 : 1
        seen++
    }
    return index
}
