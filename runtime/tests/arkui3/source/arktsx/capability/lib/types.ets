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

import { ExtensionError } from "./errors"

/**
 * The value types of the extension language. Every one of them is a pandasm
 * type verified end to end — see @arktsx/assembler's hostcall.test.ets for the
 * host-call and register facts, and the i64 comparison encoding below.
 *
 * `i64` exists because a front end may need 64-bit integers: DEAL's `int` is a
 * `long`, so compiling it to `i32` would diverge silently on overflow. Its
 * comparisons lower to `cmp.64` + a signed jump, which leaves -1/0/1 in the
 * accumulator (measured for all six operators, over negatives and values past
 * 2^31).
 */
export enum ValueType {
    I32,
    I64,
    F64,
    BOOL,
    STRING,
    VOID,
}

export function parseValueType(name: string, line: int, column: int, phase: string = "parse"): ValueType {
    if (name === "i32") return ValueType.I32
    if (name === "i64") return ValueType.I64
    if (name === "f64") return ValueType.F64
    if (name === "bool") return ValueType.BOOL
    if (name === "string") return ValueType.STRING
    if (name === "void") return ValueType.VOID
    throw new ExtensionError(phase, `unknown type '${name}' (expected i32, i64, f64, bool, string or void)`, line, column)
}

/** The language's name for a type, for error messages. */
export function typeName(type: ValueType): string {
    switch (type) {
        case ValueType.I32: return "i32"
        case ValueType.I64: return "i64"
        case ValueType.F64: return "f64"
        case ValueType.BOOL: return "bool"
        case ValueType.STRING: return "string"
        case ValueType.VOID: return "void"
        default: return "?"
    }
}

/** The pandasm type a value type lowers to. `bool` is an i32 holding 0 or 1. */
export function pandasmType(type: ValueType): string {
    switch (type) {
        case ValueType.I32: return "i32"
        case ValueType.I64: return "i64"
        case ValueType.F64: return "f64"
        case ValueType.BOOL: return "i32"
        case ValueType.STRING: return "std.core.String"
        default: return "void"
    }
}

