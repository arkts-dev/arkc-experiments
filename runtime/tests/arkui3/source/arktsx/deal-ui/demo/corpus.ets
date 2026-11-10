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

// Reading the language's own corpus, the way its own harness reads it.
//
// Every case in `../deal/test` opens with classification headers — `// @spec:`,
// `// @description:`, `// @expected:`, `// @features:` — which are *metadata for
// the harness*, not source. Lexically they look exactly like compiler directives
// (`// @deal-version 1.2` is the same shape), so the language's front end refuses
// them as unrecognized directives, and it is right to: the reference harness
// strips them before the compiler sees a byte of the file
// (`ConformanceHarnessMetadata.stripClassificationHeaders`).
//
// Anything that measures against the corpus has to do the same, and this is that
// step, in one place. The lines are *blanked* rather than removed: the positions
// the corpus records in its expectations (`line`, `column` in an `.expect.json`,
// the line an `@expected` sits on) are positions in the file as written, so
// deleting lines would shift every one of them.

import { readFileSync } from "arktsx.io"

/** The exact prefixes both reference harnesses match, in metadata order. */
const HEADER_PREFIXES: string[] = [
    "// @spec:", "// @description:", "// @expected:", "// @features:", "// @issue:", "// @profile:",
]

/** Whether one line is a classification header (leading whitespace ignored). */
export function isClassificationHeader(line: string): boolean {
    const trimmed = line.trim()
    for (const prefix of HEADER_PREFIXES) {
        if (trimmed.startsWith(prefix)) return true
    }
    return false
}

/**
 * The source as the compiler should see it: classification headers blanked, every
 * other line — and every line's number — left exactly as it was.
 */
export function stripClassificationHeaders(source: string): string {
    let out = ""
    let at = 0
    while (at < source.length) {
        const newline = source.indexOf("\n", at)
        const end = newline < 0 ? source.length : newline
        const line = source.substring(at, end)
        if (isClassificationHeader(line)) {
            out += ""                      // the line stays, its text does not
        } else {
            out += line
        }
        if (newline < 0) break
        out += "\n"
        at = newline + 1
    }
    return out
}

/**
 * The expectation a feature test keeps beside itself, in `record.sidecar.json`:
 * `"expected": { "compile-error": "E1044" }`. The newer part of the corpus records
 * expectations this way rather than in an `@expected:` header, and a measurement
 * that ignored it would score those cases as stating nothing.
 */
export function sidecarExpectation(path: string): string {
    const directory = path.substring(0, path.lastIndexOf("/"))
    let text = ""
    try {
        text = readFileSync(`${directory}/record.sidecar.json`)
    } catch (error) {
        return ""
    }
    const at = text.indexOf("\"expected\"")
    if (at < 0) return ""
    const rest = text.substring(at)
    for (const kind of ["compile-error", "runtime-error", "compile-ok", "runtime-ok"]) {
        const key = `\"${kind}\"`
        const found = rest.indexOf(key)
        if (found < 0) continue
        const tail = rest.substring(found + key.length)
        const quote = tail.indexOf("\"")
        if (quote < 0) return kind
        const close = tail.indexOf("\"", quote + 1)
        if (close < 0) return kind
        return `${kind} ${tail.substring(quote + 1, close)}`
    }
    return ""
}

/**
 * The expectation a case states, from either place the corpus keeps one: the
 * `// @expected:` header, or a `record.sidecar.json` beside it. A feature test
 * keeps the sidecar beside the case while its source sits one level down in
 * `src/`, so the directory above is asked too. `""` is the honest answer for a
 * fixture, a companion file, or a case that claims nothing — and the runners
 * treat it as such rather than as agreement.
 */
export function caseExpectation(path: string, headerKind: string, headerCode: string): string {
    if (headerKind.length > 0) {
        return headerCode.length > 0 ? `${headerKind} ${headerCode}` : headerKind
    }
    const beside = sidecarExpectation(path)
    if (beside.length > 0) return beside
    const slash = path.lastIndexOf("/")
    return slash < 0 ? "" : sidecarExpectation(path.substring(0, slash))
}

/**
 * The reader an interpreter should use on corpus files: reads a module's text the
 * way the harness does — with the classification headers blanked — because an
 * imported companion file carries them too, and the front end is right to refuse
 * `// @spec:` as an unrecognized directive.
 */
export function corpusReader(): (path: string) => string | undefined {
    return (path: string): string | undefined => {
        try {
            return stripClassificationHeaders(readFileSync(path))
        } catch (error) {
            return undefined
        }
    }
}

/** One case from the corpus, ready to parse: metadata stripped, path kept. */
export class CorpusCase {
    readonly path: string
    readonly source: string
    /** The `@expected:` directive's kind and code, read before the strip. */
    readonly expectedKind: string
    readonly expectedCode: string

    constructor(path: string, raw: string) {
        this.path = path
        this.source = stripClassificationHeaders(raw)
        const kind = expectedKindOf(raw)
        this.expectedKind = kind
        this.expectedCode = expectedCodeOf(raw)
    }

    static read(path: string): CorpusCase | undefined {
        try {
            return new CorpusCase(path, readFileSync(path))
        } catch (error) {
            return undefined
        }
    }

    /** `runtime-ok`, `compile-error`, `companion`, … or `""` when it says nothing. */
    static kindOf(source: string): string {
        return expectedKindOf(source)
    }
}

function expectedKindOf(raw: string): string {
    const words = expectedWords(raw)
    return words.length > 0 ? words[0] : ""
}

function expectedCodeOf(raw: string): string {
    const words = expectedWords(raw)
    return words.length > 1 ? words[1] : ""
}

/** The words on the `@expected:` line: the kind, then the code if there is one. */
function expectedWords(raw: string): string[] {
    const at = raw.indexOf("@expected:")
    if (at < 0) return []
    const rest = raw.substring(at + "@expected:".length)
    const newline = rest.indexOf("\n")
    const line = newline < 0 ? rest : rest.substring(0, newline)
    const words: string[] = []
    for (const word of line.split(" ")) {
        const trimmed = word.trim()
        if (trimmed.length > 0) words.push(trimmed)
    }
    return words
}

