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

// What the DEAL front end compiles today, measured rather than claimed.
//
//   npm run deal:coverage
//
// Every row is a real source put through the real pipeline; the answer is what
// the compiler said. A row that reads "refused" is not a bug list — those are
// the messages a writer (or a model) gets back, and the point of printing them is
// that coverage cannot quietly rot: the day one of them starts compiling, this
// table changes.

import { Process, readFileSync } from "arktsx.io"
import { compileDeal } from "../lib/deal"
import { parseDealFile } from "../lib/deal-ast"
import { CorpusCase, caseExpectation } from "./corpus"

class Feature {
    readonly name: string
    readonly source: string

    constructor(name: string, source: string) {
        this.name = name
        this.source = source
    }
}

function fn(body: string, signature: string = "export function f(x: int): int"): string {
    return `${signature} {\n  ${body}\n}\n`
}

const FEATURES: Feature[] = [
    // --- declarations ------------------------------------------------------
    new Feature("function, typed params, return", "export function f(x: int): int {\n  return x;\n}\n"),
    new Feature("every builtin type", "export function f(a: int, b: number, c: boolean, d: string): null {\n}\n"),
    new Feature("a body-less declaration", "export function log(x: string): null;\n"),
    new Feature("class with fields and defaults",
        "export class Task {\n  id: int = 0;\n  done?: boolean;\n}\n"),
    new Feature("an import", "import * as console from \"std/console\";\nexport function f(x: int): int {\n  return x;\n}\n"),
    new Feature("a compiler directive", "// @ui-update\nexport function f(x: int): int {\n  return x;\n}\n"),

    // --- types -------------------------------------------------------------
    new Feature("an array type", "export function f(xs: int[]): int {\n  return 0;\n}\n"),
    new Feature("a nullable type", "export function f(s: string | null): int {\n  return 0;\n}\n"),
    new Feature("the prefix nullable spelling", "export function f(s: null | string): int {\n  return 0;\n}\n"),
    new Feature("a function type", "export function f(g: (x: int) => int): int {\n  return 0;\n}\n"),
    new Feature("an async function type", "export function f(g: async (x: int) => string): int {\n  return 0;\n}\n"),
    new Feature("a module-qualified type", "export function f(m: M.Imported): int {\n  return 0;\n}\n"),

    // --- statements --------------------------------------------------------
    new Feature("let with a type", "export function f(x: int): int {\n  let y: int = x + 1;\n  return y;\n}\n"),
    new Feature("let over a literal", "export function f(): int {\n  let y = 1;\n  return y;\n}\n"),
    new Feature("assignment", "export function f(x: int): int {\n  let y: int = 1;\n  y = x;\n  return y;\n}\n"),
    new Feature("if / else if / else",
        "export function f(x: int): int {\n  if (x > 0) {\n    return 1;\n  } else if (x < 0) {\n    return -1;\n  } else {\n    return 0;\n  }\n}\n"),
    new Feature("while", "export function f(x: int): int {\n  let i: int = 0;\n  while (i < x) {\n    i = i + 1;\n  }\n  return i;\n}\n"),
    new Feature("the C-style for",
        "export function f(x: int): int {\n  let s: int = 0;\n  for (let i: int = 0; i < x; i = i + 1) {\n    s = s + i;\n  }\n  return s;\n}\n"),
    new Feature("for … of",
        "export function f(xs: int[]): int {\n  let s: int = 0;\n  for (let x: int of xs) {\n    s = s + x;\n  }\n  return s;\n}\n"),
    new Feature("break and continue",
        "export function f(x: int): int {\n  while (x > 0) {\n    if (x === 3) {\n      break;\n    }\n    continue;\n  }\n  return x;\n}\n"),
    new Feature("throw and try / catch",
        "export function f(x: int): int {\n  try {\n    throw x;\n  } catch (e) {\n    return 0;\n  }\n}\n"),
    new Feature("delete a table field", "export function f(t: table): null {\n  delete t.key;\n}\n"),
    new Feature("has()", "export function f(t: table): boolean {\n  return has (t.key);\n}\n"),
    new Feature("a nested function declaration",
        "export function f(x: int): int {\n  function g(v: int): int {\n    return v;\n  }\n  return g(x);\n}\n"),

    // --- expressions -------------------------------------------------------
    new Feature("arithmetic, ** and %",
        "export function f(x: int): int {\n  return (x + 1) * 2 - 3 / 2 % 2 + x ** 2;\n}\n"),
    new Feature("=== !== < <= > >=",
        "export function f(x: int): int {\n  if (x === 1 && x !== 2 && x <= 3 && x >= 0 && x < 4 && x > -1) {\n    return 1;\n  }\n  return 0;\n}\n"),
    new Feature("|| ! and unary minus",
        "export function f(x: int): int {\n  if (!(x > 0) || x < -1) {\n    return 0;\n  }\n  return 1;\n}\n"),
    new Feature("the int32 boundary", "export function f(): int {\n  return -2147483648;\n}\n"),
    new Feature("an int literal past int32", "export function f(): int {\n  return 5000000000;\n}\n"),
    new Feature("string + string",
        "export function f(a: string, b: string): string {\n  return a + b;\n}\n"),
    new Feature("string + number (a join)", "export function f(a: string, b: int): string {\n  return a + b;\n}\n"),
    new Feature("length(string)", "export function f(a: string): int {\n  return length(a);\n}\n"),
    new Feature("a template literal", "export function f(x: int): string {\n  return `n=${x}`;\n}\n"),
    new Feature("a template with a nested template",
        "export function f(a: string, b: string): string {\n  return `${a}${`(${b})`}`;\n}\n"),
    new Feature("a call to a function in the file",
        "function g(v: int): int {\n  return v;\n}\nexport function f(x: int): int {\n  return g(x);\n}\n"),
    new Feature("a call through a member", "export function f(x: int): int {\n  return lib.g(x);\n}\n"),
    new Feature("a field access", "export function f(t: table): int {\n  return t.n;\n}\n"),
    new Feature("an index", "export function f(xs: int[]): int {\n  return xs[0];\n}\n"),
    new Feature("an array literal", "export function f(): int {\n  let xs: int[] = [1, 2, 3,];\n  return xs[0];\n}\n"),
    new Feature("a record literal", "export function f(): int {\n  let r: table = { a: 1, b: 2, };\n  return 1;\n}\n"),
    new Feature("a function expression",
        "export function f(x: int): int {\n  let g = function (v: int): int {\n    return v;\n  };\n  return x;\n}\n"),
    new Feature("await in an async function",
        "export async function f(x: int): null {\n  let v: int = await g(x);\n}\n"),
    new Feature("a semicolon left out before '}'",
        "export function f(x: int): int {\n  return x\n}\n"),
]

/** Parse a real file and say what happened: the honest coverage question. */
function checkFile(path: string): void {
    // Read the way the language's own harness reads: classification headers are
    // metadata, and the front end is right to refuse them as directives.
    const found = CorpusCase.read(path)
    if (found === undefined) {
        console.log(`  ${path}: cannot read`)
        return
    }
    const source = found.source
    try {
        const file = parseDealFile(source, "check", path.endsWith(".d.deal"))
        console.log(`  parsed   ${path} — ${file.functions.length} function(s), ${file.classes.length} class(es), ${file.imports.length} import(s)`)
    } catch (error) {
        console.log(`  REFUSED  ${path} — ${error}`)
    }
}

/**
 * What the corpus says about a file. Its cases carry their own expectation as a
 * directive — `// @expected: runtime-ok`, `compile-error` — so the honest
 * question is not "how many parsed" but "did the front end agree with the case".
 */
enum Expected {
    /** No directive, or a support file: nothing is claimed either way. */
    Unstated,
    /** `runtime-ok`, `runtime-error`, `compile-ok`: it has to get past the front end. */
    MustParse,
    /** `compile-error`: some phase has to refuse it — early is allowed. */
    MustBeRefused,
}

/**
 * What the case says about itself — from its `// @expected:` header, or from the
 * `record.sidecar.json` the newer part of the corpus keeps beside it (see
 * `corpus.ets`). Reading only headers would file every feature test as claiming
 * nothing, which is the one thing a case with a sidecar does not do.
 */
function expectationOf(found: CorpusCase): Expected {
    const stated = caseExpectation(found.path, found.expectedKind, found.expectedCode)
    const kind = stated.split(" ")[0]
    if (kind === "compile-error") return Expected.MustBeRefused
    if (kind === "runtime-ok") return Expected.MustParse
    if (kind === "runtime-error") return Expected.MustParse
    if (kind === "compile-ok") return Expected.MustParse
    return Expected.Unstated
}

/**
 * Every file in a list, parsed: the conformance question, asked of a corpus
 * rather than of a list of constructs someone chose. Reported per expectation,
 * because a refusal is a failure only where the case says the file is valid.
 */
function checkList(path: string): void {
    const list = readFileSync(path)
    const paths: string[] = []
    for (const line of list.split("\n")) {
        if (line.trim().length > 0) paths.push(line.trim())
    }
    console.log(`the corpus at ${path}: ${paths.length} file(s)`)
    let mustParse = 0
    let mustParseParsed = 0
    let mustRefuse = 0
    let mustRefuseRefused = 0
    let unstated = 0
    let unstatedParsed = 0
    const shapes: string[] = []
    const counts: int[] = []
    for (const file of paths) {
        const found = CorpusCase.read(file)
        if (found === undefined) {
            continue
        }
        const source = found.source
        const expected = expectationOf(found)
        let parsed = true
        let message = ""
        try {
            parseDealFile(source, "check", file.endsWith(".d.deal"))
        } catch (error) {
            parsed = false
            message = `${error}`
        }
        if (expected === Expected.MustParse) {
            mustParse = mustParse + 1
            if (parsed) {
                mustParseParsed = mustParseParsed + 1
            } else {
                // A valid file the front end refuses is the finding that matters,
                // and there are few enough of them to name each.
                console.log(`  MISS ${file}\n       ${message}`)
            }
        } else if (expected === Expected.MustBeRefused) {
            mustRefuse = mustRefuse + 1
            if (!parsed) mustRefuseRefused = mustRefuseRefused + 1
        } else {
            unstated = unstated + 1
            if (parsed) {
                unstatedParsed = unstatedParsed + 1
            } else {
                console.log(`  MISS ${file}\n       ${message}`)
            }
        }
        if (!parsed) {
            const shape = shapeOf(message)
            let found = shapes.indexOf(shape)
            if (found < 0) {
                shapes.push(shape)
                counts.push(0)
                found = shapes.length - 1
            }
            counts[found] = counts[found] + 1
        }
    }
    console.log(`must parse:      ${mustParseParsed}/${mustParse}`)
    console.log(`must be refused: ${mustRefuseRefused}/${mustRefuse} refused by the front end (a later phase may take the rest)`)
    console.log(`unstated:        ${unstatedParsed}/${unstated}`)
    console.log("what a refusal said, most common first:")
    // Printed by descending count, which the heading has always claimed: the
    // table is read top-down to decide what to implement next, so the order is
    // part of the answer, not decoration.
    const left: int[] = []
    for (const count of counts) left.push(count)
    for (let printed = 0; printed < shapes.length; printed++) {
        let best = -1
        for (let i = 0; i < shapes.length; i++) {
            if (left[i] < 0) continue
            if (best < 0 || left[i] > left[best]) best = i
        }
        if (best < 0) break
        console.log(`  ${left[best]}x ${shapes[best]}`)
        left[best] = -1
    }
}

/** A failure message with its position removed, so like failures group. */
function shapeOf(message: string): string {
    let shape = message
    const at = shape.indexOf("(line ")
    if (at >= 0) shape = shape.substring(0, at)
    const colon = shape.indexOf(": ")
    if (colon < 0) return shape
    const limit = colon + 2 + 60 < shape.length ? colon + 2 + 60 : shape.length
    return shape.substring(0, limit)
}

export function main(): void {
    const argv = Process.current().getEnv("CLI_ARGS").trim()
    if (argv.length > 1 && argv.substring(0, 1) === "@") {
        checkList(argv.substring(1))
        return
    }
    if (argv.length > 0) {
        console.log("deal parser against real files:")
        for (const path of argv.split(" ")) {
            if (path.length > 0) checkFile(path)
        }
        return
    }
    // Two phases, two answers. The front end reads syntax and nothing else; the
    // compiler takes the subset it has types and instructions for. A construct
    // the parser reads and the compiler refuses is a *phase* boundary, not a gap
    // in the language — which is the whole point of keeping them apart.
    let parsed = 0
    let compiled = 0
    console.log("deal coverage:  parsed  compiled  construct")
    for (const feature of FEATURES) {
        let reads = false
        let builds = false
        let why = ""
        try {
            parseDealFile(feature.source, "coverage")
            reads = true
            parsed = parsed + 1
        } catch (error) {
            why = `parse: ${error}`
        }
        if (reads) {
            try {
                compileDeal(feature.source, "coverage")
                builds = true
                compiled = compiled + 1
            } catch (error) {
                why = `compile: ${error}`
            }
        }
        console.log(`  ${reads ? "yes" : "no "}     ${builds ? "yes" : "no "}       ${feature.name}${builds ? "" : "  — " + why}`)
    }
    console.log(`parsed ${parsed}/${FEATURES.length}, compiled ${compiled}/${FEATURES.length}`)
}
