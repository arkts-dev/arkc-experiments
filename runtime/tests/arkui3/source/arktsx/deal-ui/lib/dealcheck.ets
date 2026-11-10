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

// Checking compiled `.deal` code against stated cases.
//
// The point of a `.deal` file is behaviour, and behaviour needs a second opinion
// that does not come from the same code that was just compiled. A case file is
// that opinion — small, textual, reviewable, and independent of the front end:
//
//   { "module": "cart", "cases": [
//       {"fn": "total", "args": [1999, 10], "expect": "1800"},
//       {"fn": "label", "args": ["ada"],    "expect": "hi ada", "type": "string"},
//       {"fn": "ratio", "args": [1, 3],     "expect": "0.333", "type": "number"} ] }
//
// This is what the runtime side of [[Self_Improving_Runtime]] calls a *test
// corpus*: text, append-only, and cheap to run — so a generation can be held to
// every case that came before it, not only to the one it was asked for.
//
// The report is text, because on failure the text is the repair signal.

import { Extension, ExtensionError, ValueType } from "arktsx.capability"
import { compileDeal } from "./deal"

/** One stated expectation. */
export class DealCase {
    readonly fn: string
    readonly args: FixedArray<Any>
    readonly expected: string
    readonly resultType: ValueType

    constructor(fn: string, args: FixedArray<Any>, expected: string, resultType: ValueType) {
        this.fn = fn
        this.args = args
        this.expected = expected
        this.resultType = resultType
    }
}

export class CaseOutcome {
    readonly fn: string
    readonly passed: boolean
    readonly detail: string

    constructor(fn: string, passed: boolean, detail: string) {
        this.fn = fn
        this.passed = passed
        this.detail = detail
    }
}

export class DealReport {
    readonly outcomes: CaseOutcome[]

    constructor(outcomes: CaseOutcome[]) {
        this.outcomes = outcomes
    }

    passed(): int {
        let count = 0
        for (const outcome of this.outcomes) {
            if (outcome.passed) count = count + 1
        }
        return count
    }

    failed(): int {
        return this.outcomes.length - this.passed()
    }

    ok(): boolean {
        return this.failed() === 0
    }

    summary(): string {
        let text = `${this.passed()}/${this.outcomes.length} case(s) passed`
        for (const outcome of this.outcomes) {
            if (!outcome.passed) {
                text += `\n  FAIL ${outcome.fn}: ${outcome.detail}`
            }
        }
        return text
    }
}

/** A case file, read. Throws with the JSON path when a field is missing or wrong. */
export function parseDealCases(json: string): DealCase[] {
    let root: jsonx.JsonElement
    try {
        root = JSON.parseJsonElement(json)
    } catch (error) {
        throw new ExtensionError("cases", `not valid JSON: ${error}`)
    }
    const array = root.tryGetElement("cases")
    if (array === undefined) {
        throw new ExtensionError("cases", "missing 'cases'")
    }
    const elements = array!.tryAsArray()
    if (elements === undefined) {
        throw new ExtensionError("cases", "'cases' is not an array")
    }
    const cases: DealCase[] = []
    for (let i = 0; i < elements!.length; i++) {
        const item = elements![i]
        const fn = item.tryGetElement("fn")
        const expected = item.tryGetElement("expect")
        if (fn === undefined || expected === undefined) {
            throw new ExtensionError("cases", `case ${i}: 'fn' and 'expect' are both required`)
        }
        const name = fn!.tryAsString()
        const want = expected!.tryAsString()
        if (name === undefined || want === undefined) {
            throw new ExtensionError("cases", `case ${i}: 'fn' and 'expect' must be strings`)
        }
        // A case as JSON: numbers are 64-bit ints unless the case says number,
        // strings are strings, booleans are booleans — the same three shapes a
        // `.deal` function takes.
        const hint = item.tryGetElement("type")
        const typeName = hint === undefined ? "int" : (hint!.tryAsString() ?? "int")
        const resultType = dealResultType(typeName!)
        const raw = item.tryGetElement("args")
        const rawArgs = raw === undefined ? new Array<jsonx.JsonElement>() : (raw!.tryAsArray() ?? new Array<jsonx.JsonElement>())
        // A case declares its arguments' types when they differ from the result's —
        // a boolean-returning predicate takes ints, and reading those as booleans
        // would refuse a perfectly good case. Without `argTypes` the result type
        // stands for the arguments too, which is right for the common case.
        const declared = item.tryGetElement("argTypes")
        const argTypes: string[] = []
        if (declared !== undefined) {
            const elements = declared!.tryAsArray()
            if (elements === undefined) {
                throw new ExtensionError("cases", `case ${i}: 'argTypes' is not an array`)
            }
            for (let t = 0; t < elements!.length; t++) {
                argTypes.push(elements![t].tryAsString() ?? "int")
            }
        }
        const args = new FixedArray<Any>(rawArgs.length)
        for (let a = 0; a < rawArgs.length; a++) {
            const type = a < argTypes.length ? dealResultType(argTypes[a]) : resultType
            args[a] = caseArgument(rawArgs[a], type, i)
        }
        cases.push(new DealCase(name!, args, want!, resultType))
    }
    return cases
}

function dealResultType(name: string): ValueType {
    if (name === "string") return ValueType.STRING
    if (name === "number") return ValueType.F64
    if (name === "boolean") return ValueType.BOOL
    if (name === "int") return ValueType.I64
    throw new ExtensionError("cases", `unknown case type '${name}' (int, number, boolean, string)`)
}

/**
 * One argument as the function will receive it. The case's own type decides how
 * a JSON number is read — an `int` case passes longs, a `number` case doubles —
 * so a case can never be silently truncated by the way it was written.
 */
function caseArgument(element: jsonx.JsonElement, type: ValueType, index: int): Any {
    if (type === ValueType.STRING) {
        const text = element.tryAsString()
        if (text === undefined) {
            throw new ExtensionError("cases", `case ${index}: a string argument expected a string`)
        }
        return text!
    }
    if (type === ValueType.BOOL) {
        const flag = element.tryAsBoolean()
        if (flag === undefined) {
            throw new ExtensionError("cases", `case ${index}: a boolean argument expected true or false`)
        }
        return flag!
    }
    if (type === ValueType.F64) {
        const value = element.tryAsDouble()
        if (value === undefined) {
            throw new ExtensionError("cases", `case ${index}: a number argument expected a number`)
        }
        return value!
    }
    const whole = element.tryAsLong()
    if (whole === undefined) {
        throw new ExtensionError("cases", `case ${index}: an int argument expected a whole number`)
    }
    return whole!
}

/** Compile a `.deal` source and hold it to its cases. */
export function runDealCases(source: string, cases: DealCase[], moduleName: string = "deal_check"): DealReport {
    let extension: Extension
    try {
        extension = compileDeal(source, moduleName)
    } catch (error) {
        // A source that does not compile fails every case, and says why.
        const outcomes: CaseOutcome[] = []
        for (const testCase of cases) {
            outcomes.push(new CaseOutcome(testCase.fn, false, `did not compile: ${error}`))
        }
        return new DealReport(outcomes)
    }
    const outcomes: CaseOutcome[] = []
    for (const testCase of cases) {
        try {
            const actual = extension.invoke(testCase.fn, testCase.args)
            outcomes.push(new CaseOutcome(testCase.fn, matches(actual, testCase), describe(actual, testCase)))
        } catch (error) {
            outcomes.push(new CaseOutcome(testCase.fn, false, `threw ${error}`))
        }
    }
    return new DealReport(outcomes)
}

function matches(actual: Any, testCase: DealCase): boolean {
    if (testCase.resultType === ValueType.BOOL) {
        // A compiled `bool` is an i32 holding 0 or 1, as it is for compiled ArkTS:
        // the case says true/false and the ABI hands back a number.
        return `${(actual as int) !== 0}` === testCase.expected
    }
    if (testCase.resultType === ValueType.F64) {
        const wanted = Double.parseFloat(testCase.expected)
        const got = Double.parseFloat(`${actual}`)
        const difference = wanted > got ? wanted - got : got - wanted
        return difference < 1.0e-9
    }
    return `${actual}` === testCase.expected
}

function describe(actual: Any, testCase: DealCase): string {
    return matches(actual, testCase) ? "" : `expected ${testCase.expected}, got ${actual}`
}

/** The whole job of the CLI: a file, its cases, and a report to print. */
export function checkDealFile(source: string, casesJson: string | undefined, moduleName: string): DealReport {
    const cases = casesJson === undefined ? new Array<DealCase>() : parseDealCases(casesJson)
    if (cases.length === 0) {
        // No cases: compiling at all is the check.
        try {
            compileDeal(source, moduleName)
            return new DealReport([new CaseOutcome("(compiled)", true, "")])
        } catch (error) {
            return new DealReport([new CaseOutcome("(compiled)", false, `${error}`)])
        }
    }
    return runDealCases(source, cases, moduleName)
}
