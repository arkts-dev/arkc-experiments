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

// Where a module's source comes from, and what path a specifier names.
//
// This is the *host* half of DEAL's modules, and deliberately only that half: it
// turns `import * as lib from "./lib"` into a path and that path into text. What
// happens to the text — parsing it, running it, caching the result — belongs to
// the interpreter, which keeps this file free of the interpreting and keeps the
// two from importing each other.
//
// The resolution order is the spec's, verbatim: a relative specifier resolves
// against the importing file's directory, and the candidates are tried in order —
// `S.deal`, `S/index.deal`, `S.d.deal`, `S/index.d.deal`. A `.d.deal` is a
// declaration file: it describes a host module's shape rather than defining it,
// so the interpreter treats its body-less functions as host bindings.

import { readFileSync } from "arktsx.io"

/** What the interpreter asks for a module's text. `undefined` = no such file. */
export type DealSourceReader = (path: string) => string | undefined

/**
 * The path a specifier names, given the file that wrote it — or `undefined` when
 * nothing matches, which the interpreter reports as an unresolvable import.
 */
export function resolveModulePath(specifier: string, fromPath: string,
    exists: (path: string) => boolean): string | undefined {
    const base = specifier.startsWith("./") || specifier.startsWith("../")
        ? directoryOf(fromPath) : ""
    for (const candidate of candidatePaths(base, specifier)) {
        const path = normalized(candidate)
        if (exists(path)) {
            return path
        }
    }
    return undefined
}

/**
 * `/a/./b` reads as `/a/b`, and a leading `./` as nothing: a resolved path is a
 * path. `..` is left alone — only a filesystem knows what it means.
 */
export function normalized(path: string): string {
    let result = path.replaceAll("/./", "/")
    if (result.startsWith("./")) {
        result = result.substring(2)
    }
    return result
}

/** The spec's candidate list, in the spec's order. */
function candidatePaths(base: string, specifier: string): string[] {
    const prefix = base.length === 0 ? "" : `${base}/`
    const joined = `${prefix}${specifier}`
    const candidates: string[] = []
    // A specifier that already names a file is one: the corpus writes
    // `import * as lib from "./async_lib.deal"`, and appending the extension again
    // would look for `async_lib.deal.deal`. The spec's list is what a *bare* name
    // is completed with.
    if (joined.endsWith(".deal")) {
        candidates.push(joined)
    }
    candidates.push(`${joined}.deal`)
    candidates.push(`${joined}/index.deal`)
    candidates.push(`${joined}.d.deal`)
    candidates.push(`${joined}/index.d.deal`)
    return candidates
}

/** The directory part of a path, or `""` for a bare name. */
export function directoryOf(path: string): string {
    const slash = path.lastIndexOf("/")
    return slash < 0 ? "" : path.substring(0, slash)
}

/** Whether a path names a declaration file rather than an implementation. */
export function isDeclarationFile(path: string): boolean {
    return path.endsWith(".d.deal")
}
