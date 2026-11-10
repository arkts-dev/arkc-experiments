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

// The runtime a *compiled* DEAL program calls into.
//
// Every DEAL back end ships one — `runtime.lua`, `runtime.js` in the compiler
// tree — because the language's values need an implementation on the target.
// This is the ArkTS one, in the smallest form the compiled tier needs today.
//
// It is deliberately *not* a second implementation of the language's semantics:
// the interpreter in `runtime.ets` calls these same functions, so a compiled
// expression and an interpreted one cannot disagree about what `length` means.

/**
 * What compiled DEAL code may call. Every entry here is granted to a generated
 * program explicitly (see `compile.ets`), which is what keeps the authority
 * boundary visible: this class *is* the compiled tier's reachable surface.
 */
export class DealRuntime {
    /**
     * DEAL's `length` on a string counts Unicode scalar values, not UTF-16 code
     * units — the interpreter's own rule (DEAL:
     * stdlib/string/length-unicode-scalar), shared rather than restated.
     */
    static stringLength(text: String): long {
        return scalarLength(text).toLong()
    }

    /** `+` where either side is a string, for the cases where both are. */
    static concat(left: String, right: String): String {
        return left + right
    }

    /**
     * A number, or a boolean, as `+` and a template write it. The interpreter's
     * `valueToString` calls these, so a compiled join and an interpreted one
     * format identically — which is the whole reason they are here and not
     * inline in the lowering.
     */
    static intToString(value: long): String {
        return value.toString()
    }

    static numberToString(value: double): String {
        return value.toString()
    }

    static boolToString(value: boolean): String {
        return value ? "true" : "false"
    }
}

/**
 * The single implementation of "how many characters is this", in scalars.
 * `runtime.ets`'s `lengthOf` delegates here, so the two tiers share it.
 */
export function scalarLength(text: string): int {
    let scalars: int = 0
    let index: int = 0
    while (index < text.length) {
        index += widthAt(text, index)
        scalars++
    }
    return scalars
}

/** UTF-16 width of the scalar starting at `index`: 2 for a surrogate pair. */
function widthAt(text: string, index: int): int {
    if (!isHighSurrogate(text.charCodeAt(index).toInt())) {
        return 1
    }
    if (index + 1 >= text.length) {
        return 1
    }
    return isLowSurrogate(text.charCodeAt(index + 1).toInt()) ? 2 : 1
}

export function isHighSurrogate(code: int): boolean {
    return code >= 0xD800 && code <= 0xDBFF
}

export function isLowSurrogate(code: int): boolean {
    return code >= 0xDC00 && code <= 0xDFFF
}
