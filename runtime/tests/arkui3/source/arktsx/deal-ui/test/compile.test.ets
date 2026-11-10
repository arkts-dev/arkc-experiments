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

import { Assert, suite, test } from "@koalaui/harness"
import { Libc } from "arktsx.libc"
import { ValueType } from "arktsx.capability"
import {
    DealCompilation, DealCompiler, DealCompilerOptions, Value, ValueKind,
    applyViewAction, initialStateFrom, parseDealUi,
} from "../lib/index"
import { lowerToCapability } from "../lib/deal"
import { parseDealFile } from "../lib/deal-ast"
import { DealDiagnostic } from "../lib/deal-diagnostics"

/**
 * The two tiers must agree. Every test here runs the *same* action twice — once
 * through `applyViewAction` (the interpreter) and once through the compiled
 * bytecode — and compares the resulting state field by field. A compile that
 * only "works" is not the bar; equivalence is.
 */

const SOURCE = `state {
  total = 0
  count = 0
  label = "cart"
  items = []
}

update Reset {
  total = 0
}

update AddOne {
  total = total + 1
  count = count + 1
}

update AddAmount {
  total = total + payload.amount
}

update Bump {
  if (total > 10) {
    total = 0
  } else {
    total = total + 5
  }
}

update Rename {
  label = label + "!"
}

update AppendItem {
  items = append(items, 1)
}

update Divide {
  total = total / payload.amount
}

update MixedMath {
  total = total + 0.5
}
`

const BIG = `state {
  total = 3000000000
}

update AddOne {
  total = total + 1
}
`

function options(): DealCompilerOptions {
    const options = new DealCompilerOptions()
    options.payloadTypes.set("amount", ValueType.I64)
    return options
}

function payloadWith(amount: int): Value {
    const payload = Value.ofObject()
    payload.set("amount", Value.ofInt(amount.toLong()))
    return payload
}

/** Structural equality, so a mismatch names the field rather than a pointer. */
function sameValue(left: Value | undefined, right: Value | undefined): boolean {
    if (left === undefined || right === undefined) {
        return left === right
    }
    if (left.kind !== right.kind) {
        return false
    }
    if (left.kind === ValueKind.StringValue) return left.stringValue === right.stringValue
    if (left.kind === ValueKind.Bool) return left.boolValue === right.boolValue
    if (left.kind === ValueKind.IntValue) return left.longValue === right.longValue
    if (left.kind === ValueKind.DoubleValue) return left.doubleValue === right.doubleValue
    if (left.kind === ValueKind.ArrayValue) {
        if (left.elements.length !== right.elements.length) return false
        for (let i = 0; i < left.elements.length; i++) {
            if (!sameValue(left.elements[i], right.elements[i])) return false
        }
        return true
    }
    if (left.kind === ValueKind.ObjectValue) {
        if (left.fields.size !== right.fields.size) return false
        let equal = true
        left.fields.forEach((value: Value, key: string): void => {
            if (!sameValue(value, right.get(key))) equal = false
        })
        return equal
    }
    return true
}

function describe(value: Value | undefined): string {
    if (value === undefined) return "<absent>"
    if (value.kind === ValueKind.StringValue) return `"${value.stringValue}"`
    if (value.kind === ValueKind.Bool) return `${value.boolValue}`
    if (value.kind === ValueKind.IntValue) return `${value.longValue}`
    if (value.kind === ValueKind.DoubleValue) return `${value.doubleValue}`
    if (value.kind === ValueKind.ArrayValue) return `[${value.elements.length}]`
    return "{}"
}

/** The state's fields, named rather than discovered: the comparison should say what it compared. */
const STATE_FIELDS: string[] = ["total", "count", "label", "items"]

/** Run one action through both tiers and require identical states. */
function bothTiersAgree(compilation: DealCompilation, action: string, payload?: Value, source?: string): void {
    const program = parseDealUi(source ?? SOURCE)
    const interpreted = applyViewAction(program.logic, initialStateFrom(program.logic), action, payload)
    const compiled = compilation.applyAction(action, initialStateFrom(program.logic), payload)
    for (const field of STATE_FIELDS) {
        const expected = interpreted.get(field)
        const actual = compiled.get(field)
        Assert.isTrue(sameValue(expected, actual),
            `'${action}' disagreed on '${field}': interpreted ${describe(expected)}, compiled ${describe(actual)}`)
    }
}

export function main(): void {
    // First entry in discovery order. Loading the Libc native module registers
    // it as InteropNativeModule before any later suite can need it.
    Libc.initCrashHandlers()
    suite("DEAL logic compiled to bytecode") {
        test("every compilable action agrees with the interpreter") {
            const compilation = new DealCompiler(options()).compile(SOURCE)
            // A `handles` that is false should say why, or the test only reports
            // that something changed.
            Assert.isTrue(compilation.handles("Reset"), compilation.skipReason("Reset") ?? "")
            Assert.isTrue(compilation.handles("AddOne"), compilation.skipReason("AddOne") ?? "")
            Assert.isTrue(compilation.handles("AddAmount"), compilation.skipReason("AddAmount") ?? "")
            Assert.isTrue(compilation.handles("Bump"), compilation.skipReason("Bump") ?? "")
            Assert.isTrue(compilation.handles("Rename"), compilation.skipReason("Rename") ?? "")

            bothTiersAgree(compilation, "Reset")
            bothTiersAgree(compilation, "AddOne")
            bothTiersAgree(compilation, "AddAmount", payloadWith(7))
            bothTiersAgree(compilation, "Bump")
            bothTiersAgree(compilation, "Rename")
        }

        test("a branch taken is a branch taken, both ways") {
            const compilation = new DealCompiler(options()).compile(SOURCE)
            const program = parseDealUi(SOURCE)
            // Drive `total` past the threshold the `if` tests, then let the
            // compiled branch decide — the interpreter must decide the same.
            const primed = initialStateFrom(program.logic)
            primed.set("total", Value.ofInt(11))
            const interpreted = applyViewAction(program.logic, primed, "Bump", undefined)
            const compiled = compilation.applyAction("Bump", primed, undefined)
            Assert.equal(interpreted.get("total")!.longValue, 0)
            Assert.equal(compiled.get("total")!.longValue, 0)
        }

        test("DEAL's int stays 64-bit: a compiled counter does not wrap at 2^31") {
            const compilation = new DealCompiler().compile(BIG)
            Assert.isTrue(compilation.handles("AddOne"))
            const program = parseDealUi(BIG)
            const state = initialStateFrom(program.logic)
            Assert.equal(state.get("total")!.longValue, 3000000000)
            Assert.equal(compilation.applyAction("AddOne", state).get("total")!.longValue, 3000000001)
        }

        test("what the back end cannot reproduce exactly is skipped, with a reason") {
            const compilation = new DealCompiler(options()).compile(SOURCE)
            Assert.isFalse(compilation.handles("AppendItem"))
            Assert.isFalse(compilation.handles("Divide"))
            Assert.isFalse(compilation.handles("MixedMath"))
            Assert.isTrue(compilation.skipReason("AppendItem")!.includes("append()"))
            Assert.isTrue(compilation.skipReason("Divide")!.includes("division"))
            Assert.isTrue(compilation.skipReason("MixedMath")!.includes("promote"))
        }

        test("an undeclared payload type is a skip, not a guess") {
            const compilation = new DealCompiler().compile(SOURCE)
            Assert.isFalse(compilation.handles("AddAmount"))
            Assert.isTrue(compilation.skipReason("AddAmount")!.includes("payloadTypes"))
            // The actions that read no payload are unaffected.
            Assert.isTrue(compilation.handles("AddOne"))
        }

        test("an action the compiler does not handle leaves the state alone") {
            const compilation = new DealCompiler(options()).compile(SOURCE)
            const program = parseDealUi(SOURCE)
            const state = initialStateFrom(program.logic)
            const untouched = compilation.applyAction("AppendItem", state)
            Assert.isTrue(sameValue(state, untouched))
        }

        test("string concatenation runs through the runtime, in both tiers") {
            const compilation = new DealCompiler(options()).compile(SOURCE)
            const program = parseDealUi(SOURCE)
            const compiled = compilation.applyAction("Rename", initialStateFrom(program.logic))
            Assert.equal(compiled.get("label")!.stringValue, "cart!")
        }

        test("skips are reported per action, so the interpreter can take them") {
            const compilation = new DealCompiler(options()).compile(SOURCE)
            Assert.isTrue(compilation.compiledActions().length === 5)
            Assert.isTrue(compilation.skipped.length === 3)
        }

        /**
         * The compiled tier refuses by *name and place*, not by prose alone. What
         * this back end cannot lower is a phase boundary — the program is well
         * formed and this compiler has no instruction for it — so the code is the
         * spec's back-end range (E6xxx) and the position is the construct's own.
         */
        test("a back-end refusal carries a code and a position") {
            checkBackEnd([
                // A statement the lowerer has no instruction for: E6000.
                new BackEndRow("export function f(): null {\n  for (let i: int = 0; i < 2; i = i + 1) {\n  }\n}\n",
                    "E6000", 2),
                // Types this back end cannot represent: E6005.
                new BackEndRow("export function f(xs: int[]): int {\n  return 0;\n}\n", "E6005", 1),
                new BackEndRow("export function f(s: string | null): int {\n  return 0;\n}\n", "E6005", 1),
                // A name this compiler cannot resolve: E2001, at the name.
                new BackEndRow("export function f(x: int): int {\n  y = x;\n  return x;\n}\n", "E2001", 2),
                // A binding with no body is the foreign-function surface: E6006.
                new BackEndRow("export function log(x: string): null;\n", "E6006", 1),
                // `void` is not a DEAL type at all: E3004, the language's own class.
                new BackEndRow("export function f(): void {\n}\n", "E3004", 1),
            ])
        }
    }
}

/** One row: a module this back end must refuse, and the code and line it must name. */
class BackEndRow {
    readonly source: string
    readonly code: string
    readonly line: int

    constructor(source: string, code: string, line: int) {
        this.source = source
        this.code = code
        this.line = line
    }
}

function checkBackEnd(rows: BackEndRow[]): void {
    let wrong = ""
    for (const row of rows) {
        let found: DealDiagnostic | undefined = undefined
        try {
            lowerToCapability(parseDealFile(row.source, "m"))
        } catch (error) {
            if (error instanceof DealDiagnostic) found = error as DealDiagnostic
        }
        if (found === undefined) {
            wrong += `\n  ${row.code}@${row.line}: nothing refused`
            continue
        }
        if (found.errorCode !== row.code || found.line !== row.line) {
            wrong += `\n  expected ${row.code}@${row.line}, got ${found.errorCode}@${found.line}: ${found.detail}`
        }
    }
    Assert.isTrue(wrong.length === 0, `the back-end diagnostics were not as expected:${wrong}`)
}
