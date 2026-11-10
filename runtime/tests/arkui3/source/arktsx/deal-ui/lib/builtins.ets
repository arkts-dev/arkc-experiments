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

// The names the language's own function table answers to.
//
// A call to anything else evaluates to nothing: there is no error channel in an
// expression, and a screen has to render something. That is the right behaviour
// at run time and the wrong place to leave the mistake — `turn = nextTurn(turn)`
// with no `nextTurn` assigns null, so the next write assigns null too and the
// screen says "null to play" while every line still reads correctly.
//
// So the list lives here, in one place, for the two things that need to agree
// about it: the dispatch in `runtime.ets` decides what a call *does*, and
// `check.ets` reports a call that is not one of these. A name that reached the
// dispatch but not this list would make the checker complain about a call that
// works, which is why the test suite runs every name here through the evaluator.

/** Every function the language has, in the order a message lists them. */
export const BUILTIN_FUNCTIONS: string[] = [
    "abs", "ceil", "contains", "endsWith", "floor", "int", "length",
    "number", "replace", "round", "split", "startsWith", "substring", "trim",
]

/** Whether `name` is one of the language's own functions. */
export function isBuiltinFunction(name: string): boolean {
    for (let i = 0; i < BUILTIN_FUNCTIONS.length; i++) {
        if (BUILTIN_FUNCTIONS[i] === name) {
            return true
        }
    }
    return false
}

/** The same list as text, for a finding that has to name what does exist. */
export function builtinFunctionNames(): string {
    let text = ""
    for (let i = 0; i < BUILTIN_FUNCTIONS.length; i++) {
        if (i > 0) {
            text += ", "
        }
        text += BUILTIN_FUNCTIONS[i]
    }
    return text
}
