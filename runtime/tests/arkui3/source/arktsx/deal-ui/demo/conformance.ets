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

// The interpreter, measured against the language's own conformance corpus.
//
//   npm run deal:conformance            # the run is quiet; the summary is not
//   CLI_ARGS="@list.txt" npm run ...    # a list of case files, one per line
//
// Every case in `../deal/test/conformance` carries its own expectation as a
// directive — `// @expected: runtime-ok`, `// @expected: runtime-error E8004` —
// so "does the interpreter implement the language" is a question with an answer
// rather than an opinion. This runs each case's entry function interpreted and
// compares what happened with what the case says should happen.
//
// Only the runtime expectations are scored: `compile-error` cases are the
// *checker*'s, and the interpreter is deliberately not one. Everything else is
// counted and named, so a gap is visible instead of inferred.

import { Process, readFileSync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { DealInterpreter, DealModuleHost, DealRuntimeError, DealThrown } from "../lib/deal-interp"
import { resolveModulePath } from "../lib/deal-modules"
import { Value } from "../lib/runtime"
import { CorpusCase, corpusReader, caseExpectation } from "./corpus"

enum Expected {
    /** `runtime-ok`: it must run to completion. */
    Ok,
    /** `runtime-error CODE`: it must stop with that code. */
    Error,
    /** Not the interpreter's question: a compile-time expectation, or a fixture. */
    Skipped,
}

class Expectation {
    readonly kind: Expected
    readonly code: string

    constructor(kind: Expected, code: string) {
        this.kind = kind
        this.code = code
    }
}

/**
 * Why a case is not the interpreter's question, or `""` when it is.
 *
 * The test is *reachability*, not a list of names: a case whose imports are all
 * either the standard library or files the corpus carries beside it is one the
 * interpreter can attempt, and anything else asks for a host binding some
 * embedding program supplies — an FFI library (`native/…`), a provider another
 * fixture holds, a `candidate/` module a compiler test injects. Naming the
 * unresolvable module rather than the convention is what keeps this honest: the
 * corpus grows new host spellings, and a rule written as a path prefix list
 * silently stops skipping them and starts reporting false disagreements.
 *
 * A declaration file is never an entry either: `.d.deal` declares a binding, it
 * has no body to run, so calling into it says nothing about the interpreter.
 */
function unloadableImports(source: string, path: string): string {
    for (const specifier of importedPaths(source)) {
        if (specifier.startsWith("std/")) continue
        const resolved = resolveModulePath(specifier, path,
            (candidate: string): boolean => corpusReader()(candidate) !== undefined)
        if (resolved === undefined) {
            return `a module the corpus does not carry ('${specifier}')`
        }
    }
    return ""
}

/** The paths a file imports, in order. */
function importedPaths(source: string): string[] {
    const paths: string[] = []
    let at = source.indexOf("import ")
    while (at >= 0) {
        const from = source.indexOf(" from ", at)
        if (from < 0) break
        const quote = source.indexOf("\"", from)
        if (quote < 0) break
        const close = source.indexOf("\"", quote + 1)
        if (close < 0) break
        paths.push(source.substring(quote + 1, close))
        at = source.indexOf("import ", close)
    }
    return paths
}

/**
 * What the case says about itself, read from either place the corpus keeps its
 * expectation: the `// @expected:` header in the file, or a
 * `record.sidecar.json` beside it. The newer part of the corpus records it in
 * the sidecar, and a measurement that only read headers would score those cases
 * as stating nothing — which is the one answer that is never true of them.
 */
function expectationOf(found: CorpusCase): Expectation {
    const stated = caseExpectation(found.path, found.expectedKind, found.expectedCode)
    const words = stated.split(" ")
    if (words[0] === "runtime-ok") return new Expectation(Expected.Ok, "")
    if (words[0] === "runtime-error") {
        const code = words.length > 1 ? words[1] : ""
        // DEAL's codes are `E1001`…`E8xxx`. Anything else the corpus states —
        // `FFI_LIBRARY_LOAD`, `FFI_SYMBOL_MISSING` — is the *host's* vocabulary,
        // so it is the host's question and not the interpreter's.
        if (code.length > 0 && !code.startsWith("E")) return new Expectation(Expected.Skipped, "")
        return new Expectation(Expected.Error, code)
    }
    return new Expectation(Expected.Skipped, "")
}

/** Why a case is out of scope, or `""` when the interpreter must answer for it. */
function skipReason(found: CorpusCase, file: string, expected: Expectation): string {
    if (expected.kind === Expected.Skipped) return "a checker rule, a fixture, or a host's code"
    if (file.endsWith(".d.deal")) return "a declaration file: it declares, it does not run"
    const unreachable = unloadableImports(found.source, file)
    if (unreachable.length > 0) return unreachable
    return ""
}

/** One more of a reason. */
function count(reasons: Map<string, int>, reason: string): void {
    const seen = reasons.get(reason)
    reasons.set(reason, seen === undefined ? 1 : seen + 1)
}

/** The reasons by descending count: a skipped bucket has to be auditable. */
function printReasons(reasons: Map<string, int>): void {
    const texts: string[] = []
    const counts: int[] = []
    reasons.forEach((value: int, key: string): void => {
        texts.push(key)
        counts.push(value)
    })
    for (let printed = 0; printed < texts.length; printed++) {
        let best = -1
        for (let i = 0; i < texts.length; i++) {
            if (counts[i] < 0) continue
            if (best < 0 || counts[i] > counts[best]) best = i
        }
        if (best < 0) break
        console.log(`  ${counts[best]}x ${texts[best]}`)
        counts[best] = -1
    }
}

/** What actually happened: the code it stopped with, or nothing. */
class Outcome {
    readonly code: string
    readonly detail: string

    constructor(code: string, detail: string) {
        this.code = code
        this.detail = detail
    }

    ok(): boolean {
        return this.code.length === 0
    }
}

function runCase(source: string, path: string): Outcome {
    let interpreter: DealInterpreter
    try {
        // A host per case: its imports are other files beside it, and a module
        // initializes once per runtime — which is one case, here.
        interpreter = new DealModuleHost(corpusReader()).interpreter(source, path, "case")
    } catch (error) {
        return new Outcome("(host)", `${error}`)
    }
    const entry = entryOf(interpreter)
    if (entry.length === 0) {
        return new Outcome("(nothing to run)", "the case declares no function to call")
    }
    try {
        const noArgs: Value[] = []
        interpreter.call(entry, noArgs)
        return new Outcome("", "")
    } catch (error) {
        if (error instanceof DealRuntimeError) {
            return new Outcome((error as DealRuntimeError).errorCode, `${error}`)
        }
        if (error instanceof DealThrown) {
            // The case's own `throw`: its code is the case's business, and for a
            // runtime-error case it is the expected one.
            return new Outcome((error as DealThrown).thrownCode(), `${error}`)
        }
        return new Outcome("(host)", `${error}`)
    }
}

/** The function a case is about: its `test_…`, or `main`. */
function entryOf(interpreter: DealInterpreter): string {
    const names = interpreter.names()
    for (const name of names) {
        if (name.startsWith("test")) return name
    }
    for (const name of names) {
        if (name === "main") return name
    }
    return names.length > 0 ? names[0] : ""
}

function checkList(path: string): void {
    const list = readFileSync(path)
    const paths: string[] = []
    for (const line of list.split("\n")) {
        if (line.trim().length > 0) paths.push(line.trim())
    }
    let okCases = 0
    let okAgreed = 0
    let errorCases = 0
    let errorAgreed = 0
    let skipped = 0
    const skipReasons: Map<string, int> = new Map<string, int>()
    for (const file of paths) {
        const found = CorpusCase.read(file)
        if (found === undefined) {
            continue
        }
        const source = found.source
        const expected = expectationOf(found)
        const reason = skipReason(found, file, expected)
        if (reason.length > 0) {
            skipped = skipped + 1
            count(skipReasons, reason)
            continue
        }
        const outcome = runCase(source, file)
        if (expected.kind === Expected.Ok) {
            okCases = okCases + 1
            if (outcome.ok()) {
                okAgreed = okAgreed + 1
            } else {
                console.log(`  DISAGREE ${file}`)
                console.log(`    the case says it runs; ${outcome.code}: ${outcome.detail}`)
            }
        } else {
            errorCases = errorCases + 1
            if (outcome.code === expected.code) {
                errorAgreed = errorAgreed + 1
            } else {
                console.log(`  DISAGREE ${file}`)
                console.log(`    the case says ${expected.code}; got ${outcome.ok() ? "no error" : outcome.code}`)
                if (!outcome.ok()) {
                    console.log(`    ${outcome.detail}`)
                }
            }
        }
    }
    console.log(`runtime-ok:      ${okAgreed}/${okCases} ran to completion`)
    console.log(`runtime-error:   ${errorAgreed}/${errorCases} stopped with the expected code`)
    console.log(`skipped ${skipped} cases that are not the interpreter's question:`)
    printReasons(skipReasons)
}

export function main(): void {
    Libc.initCrashHandlers()
    const argv = Process.current().getEnv("CLI_ARGS").trim()
    if (argv.length > 1 && argv.substring(0, 1) === "@") {
        checkList(argv.substring(1))
        return
    }
    console.log("deal conformance, interpreted:")
    console.log("  pass a list: CLI_ARGS=\"@cases.txt\"")
}
