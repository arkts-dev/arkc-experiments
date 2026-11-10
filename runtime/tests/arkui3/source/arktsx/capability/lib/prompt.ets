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

import { ExtensionHost, HostFunction } from "./host"
import { ExtensionError } from "./errors"

/**
 * What is asked of a model, and the only thing a model is asked.
 *
 * Building the prompt here rather than at the call site is deliberate: the
 * prompt *is* the language's public description, so the place a request is
 * phrased is the place the language is documented — and the authority list in it
 * is generated from the same table the compiler checks, so a prompt cannot offer
 * a symbol the gates would refuse.
 */
export function extensionPrompt(host: ExtensionHost, request: string, previousError?: string): string {
    let text = "Write one extension module in the Koala extension language.\n\n"
    text += extensionLanguageGuide()
    text += "\nHost functions you may call. Anything else is refused at compile time:\n"
    if (host.functions.length === 0) {
        text += "  (none — this module may compute, but may not call anything)\n"
    }
    for (const granted of host.functions) {
        text += `  extern ${granted.alias}(${signatureOf(granted)}) -> ${returnsAsLanguage(granted.returnType)}\n`
    }
    text += "\nThe requested feature:\n  " + request + "\n"
    const missing = previousError ?? ""
    if (missing.length > 0) {
        text += "\nThe previous attempt was rejected. Fix exactly this and keep the rest:\n  " + missing + "\n"
    }
    text += "\nReply with the module source only, no prose and no code fences.\n"
    return text
}

/** The language, in the form a writer needs it — kept beside the compiler. */
export function extensionLanguageGuide(): string {
    return `Syntax:

  module <name>

  extern <alias>(<name>: <type>, ...) -> <type> = "<record>.<method>"

  fn <name>(<name>: <type>, ...) -> <type> {
    let <name> = <expression>
    <name> = <expression>
    if <expression> { ... } else { ... }
    while <expression> { ... }
    return <expression>
  }

Types: i32 (32-bit), i64 (64-bit), f64 (double), bool, string, void.
  - a 64-bit literal is written 42L; a plain literal must fit i32
  - an integer literal takes the width of its context, a typed value never does
  - there are no implicit conversions between types
  - '/' on integers truncates; '%' takes the sign of the dividend

Operators: + - * / %  < <= > >= == !=  && || !  and calls.
  - comparisons on f64 and i64 are supported; string comparison is not
  - a non-void function must be guaranteed to return on every path

`
}

function signatureOf(granted: HostFunction): string {
    let text = ""
    for (let i = 0; i < granted.paramTypes.length; i++) {
        if (i > 0) text += ", "
        text += `a${i}: ${languageType(granted.paramTypes[i])}`
    }
    return text
}

function languageType(pandasm: string): string {
    if (pandasm === "i32") return "i32"
    if (pandasm === "i64") return "i64"
    if (pandasm === "f64") return "f64"
    if (pandasm === "std.core.String") return "string"
    return pandasm
}

function returnsAsLanguage(pandasm: string): string {
    return languageType(pandasm)
}
