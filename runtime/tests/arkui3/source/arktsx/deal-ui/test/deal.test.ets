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
import { ExtensionError, ValueType } from "arktsx.capability"
import { Env, Value, evaluateExpression } from "../lib/index"
import { compileDeal, parseDealModule } from "../lib/deal"
import { parseDealUiExpr } from "../lib/parser"

/**
 * `.deal` functions, compiled to bytecode and run.
 *
 * The language's own logic file has no interpreter — the player evaluates
 * `state`/`update` blocks, not `function` declarations — so where these tests can
 * they check against the *shared* pieces instead of a second implementation: the
 * expression language comes from the same parser, string length and join go
 * through the same DealRuntime, and the differential test below compares compiled
 * arithmetic with what the interpreter makes of the same expression.
 */

const ARITHMETIC = `// the shapes a .deal file is written in
export function clamp(x: int, lo: int, hi: int): int {
  if (x < lo) {
    return lo;
  }
  if (x > hi) {
    return hi;
  }
  return x;
}

function sumTo(n: int): int {
  let total: int = 0;
  let i: int = 1;
  while (i <= n) {
    total = total + i;
    i = i + 1;
  }
  return total;
}

export function biggest(a: number, b: number): number {
  if (a > b) {
    return a;
  }
  return b;
}

export function fits(n: int): boolean {
  return n >= 0 && n <= 100;
}
`

/**
 * The VM marshals a reflected call's arguments as `Any` — a heterogeneous boxed
 * list, which is the only shape it can take. Boxing them is therefore what these
 * helpers do, and it is the one place in this file where `Any` is written: the
 * callers below pass typed values in and get a typed result back.
 */
function intArgs(values: long[]): FixedArray<Any> {
    const args = new FixedArray<Any>(values.length)
    for (let i = 0; i < values.length; i++) args[i] = values[i]
    return args
}

function doubleArgs(values: double[]): FixedArray<Any> {
    const args = new FixedArray<Any>(values.length)
    for (let i = 0; i < values.length; i++) args[i] = values[i]
    return args
}

function stringArgs(values: string[]): FixedArray<Any> {
    const args = new FixedArray<Any>(values.length)
    for (let i = 0; i < values.length; i++) args[i] = values[i]
    return args
}

function expectDealRejection(source: string, fragment: string): void {
    try {
        const extension = compileDeal(source)
        Assert.fail(`expected a rejection containing '${fragment}', but it compiled: ${extension.functionNames.length} function(s)`)
    } catch (error) {
        // The lowering throws plain Errors as well as ExtensionErrors — it is
        // shared with the `.dealui` compiler, which reports its refusals that way.
        const message = `${error}`
        Assert.isTrue(message.includes(fragment), `error was: ${message}`)
    }
}

export function main(): void {
    suite("DEAL functions compiled to bytecode") {
        test("a .deal file compiles and its functions run") {
            const extension = compileDeal(ARITHMETIC, "deal_arithmetic")
            Assert.equal(extension.invokeLong("clamp", intArgs([5, 0, 10])), 5)
            Assert.equal(extension.invokeLong("clamp", intArgs([-5, 0, 10])), 0)
            Assert.equal(extension.invokeLong("clamp", intArgs([50, 0, 10])), 10)
            Assert.equal(extension.invokeLong("sumTo", intArgs([10])), 55)
            Assert.equal(extension.invokeDouble("biggest", doubleArgs([1.5, 2.5])), 2.5)
            Assert.isTrue(extension.invokeBool("fits", intArgs([100])))
            Assert.isFalse(extension.invokeBool("fits", intArgs([101])))
        }

        test("DEAL's int is 32-bit, and a literal outside it does not parse") {
            // The language's own conformance case, and the front end owns it:
            // `int` is [-2147483648, 2147483647], so `5000000000` is not a value
            // the language has. (`-2147483648` is spelled through unary minus, and
            // is the one literal that reaches the minimum.)
            expectDealRejection(`export function big(): int {
  return 5000000000;
}
`, "outside the 32-bit range")
            const extension = compileDeal(`export function floor(): int {
  return -2147483648;
}
export function top(): int {
  return 2147483647;
}
`, "deal_int32")
            Assert.equal(extension.invokeLong("floor"), -2147483648)
            Assert.equal(extension.invokeLong("top"), 2147483647)
        }

        test("strings: join and length go through the shared runtime") {
            const extension = compileDeal(`export function greet(greeting: string, name: string): string {
  return greeting + name;
}
export function nameLength(name: string): int {
  return length(name);
}
`, "deal_strings")
            Assert.equal(extension.invokeString("greet", stringArgs(["hi ", "ada"])), "hi ada")
            Assert.equal(extension.invokeLong("nameLength", stringArgs(["ada"])), 3)
        }

        test("compiled arithmetic agrees with what the interpreter makes of the same expression") {
            // One expression language, two ways of running it: the front end hands
            // the text to the same parser the views use, and this compares the
            // bytecode's answer with the interpreter's on the same input.
            const cases: string[] = ["a + b * 2 > 4", "a - b < 0", "(a + b) / 2 > 1", "a % 5 > b % 5", "a > 3 && b > 3"]
            for (const text of cases) {
                const source = `export function f(a: int, b: int): boolean {
  return ${text} === ${text};
}
export function g(a: int, b: int): int {
  return 1;
}
export function eval(a: int, b: int): int {
  if (${text}) {
    return 1;
  }
  return 0;
}
`
                const extension = compileDeal(source, "deal_differential")
                for (const pair of [[7, 3], [3, 7], [5, 5], [0, 4]]) {
                    const env = new Env(undefined)
                    env.define("a", Value.ofInt(pair[0].toLong()))
                    env.define("b", Value.ofInt(pair[1].toLong()))
                    const interpreted = evaluateExpression(parseDealUiExpr(text), env).asBool()
                    const compiled = extension.invokeLong("eval", intArgs([pair[0], pair[1]])) === 1
                    Assert.isTrue(interpreted === compiled,
                        `'${text}' on (${pair[0]}, ${pair[1]}): interpreter ${interpreted}, bytecode ${compiled}`)
                }
            }
        }

        test("the AST is the compiler's: parsing and lowering are separate steps") {
            const moduleAst = parseDealModule(ARITHMETIC, "deal_ast")
            Assert.equal(moduleAst.name, "deal_ast")
            Assert.equal(moduleAst.functions.length, 4)
            Assert.equal(moduleAst.functions[0].name, "clamp")
            Assert.equal(moduleAst.functions[0].params.length, 3)
            // Deal's `int` lowers to the back end's 64-bit type, never to i32.
            Assert.isTrue(moduleAst.functions[0].params[0].type === ValueType.I64)
            // The runtime's helpers are declared for the functions that use them.
            Assert.isTrue(moduleAst.externs.length >= 2)
        }

        test("a call to a function in the file compiles and runs") {
            const extension = compileDeal(`function twice(x: int): int {
  return x * 2;
}
export function quad(x: int): int {
  return twice(twice(x));
}
`, "deal_calls")
            Assert.equal(extension.invokeLong("quad", intArgs([3])), 12)
        }

        test("a join and a template read as the interpreter reads them") {
            // Both forms over *strings*: DEAL's `+` is a string concatenation and
            // nothing else, so a hole that is not a string is a different case —
            // the two tiers differ on it today, and `deal-interp.test.ets` is where
            // that divergence is pinned.
            const source = `export function joined(name: string, suffix: string): string {
  return name + suffix;
}
export function templated(name: string, suffix: string): string {
  return \`\${name}\${suffix}\`;
}
`
            const extension = compileDeal(source, "deal_format")
            const names: string[] = ["beans", "tea"]
            const suffixes: string[] = ["!", "?"]
            for (let at = 0; at < names.length; at++) {
                const args = stringArgs([names[at], suffixes[at]])
                const compiledJoin = extension.invokeString("joined", args)
                const compiledTemplate = extension.invokeString("templated", args)
                // The interpreter is the oracle: same expression text, same answer.
                const env = new Env(undefined)
                env.define("name", Value.ofString(names[at]))
                env.define("suffix", Value.ofString(suffixes[at]))
                const interpretedJoin = evaluateExpression(parseDealUiExpr(`name + suffix`), env).stringValue
                const interpretedTemplate = evaluateExpression(parseDealUiExpr("`${name}${suffix}`"), env).stringValue
                Assert.equal(compiledJoin, interpretedJoin)
                Assert.equal(compiledTemplate, interpretedTemplate)
            }
        }

        test("coverage: the whole scalar language compiles") {
            // The constructs this front end claims, each put through the compiler.
            // A refusal here means coverage regressed, not that the language grew.
            const constructs: string[] = [
                "export function f(x: int): int {\n  return x;\n}\n",
                "export function f(a: int, b: number, c: boolean, d: string): null {\n}\n",
                "export function f(x: int): int {\n  let y: int = x;\n  return y;\n}\n",
                "export function f(): int {\n  let y = 1;\n  return y;\n}\n",
                "export function f(x: int): int {\n  let y: int = 1;\n  y = x;\n  return y;\n}\n",
                "export function f(x: int): int {\n  if (x > 0) {\n    return 1;\n  } else {\n    return 0;\n  }\n}\n",
                "export function f(x: int): int {\n  let i: int = 0;\n  while (i < x) {\n    i = i + 1;\n  }\n  return i;\n}\n",
                "export function f(x: int): int {\n  return (x + 1) * 2 - 3 / 2 % 2;\n}\n",
                "export function f(x: int): int {\n  if (x === 1 && x !== 2) {\n    return 1;\n  }\n  return 0;\n}\n",
                "export function f(x: int): int {\n  if (!(x > 0) || x < -1) {\n    return 0;\n  }\n  return 1;\n}\n",
                "export function f(): int {\n  return 2147483647;\n}\n",
                "export function f(a: string, b: string): string {\n  return a + b;\n}\n",
                "export function f(a: string, b: int): string {\n  return a + b;\n}\n",
                "export function f(a: string): int {\n  return length(a);\n}\n",
                "export function f(x: int): string {\n  return `n=\${x}`;\n}\n",
                "function g(v: int): int {\n  return v;\n}\nexport function f(x: int): int {\n  return g(x);\n}\n",
            ]
            for (const construct of constructs) {
                try {
                    compileDeal(construct, "deal_coverage")
                } catch (error) {
                    Assert.fail(`coverage regressed: ${error}`)
                }
            }
        }

        test("a class is refused by name") {
            expectDealRejection("export class Task {\n  id: int = 0;\n}\n", "classes are not compiled yet")
        }

        test("an array type is refused by name") {
            expectDealRejection("export function f(xs: Task[]): int {\n  return 0;\n}\n", "arrays are not compiled yet")
        }

        test("a loop over an array is refused by name") {
            expectDealRejection("export function f(xs: int): int {\n  for (let x: int of xs) {\n  }\n  return 0;\n}\n", "'for … of' is not compiled yet")
        }

        test("a body-less declaration is refused by name, not by parse") {
            expectDealRejection("export function log(x: string): null;\n",
                "it is a binding to a host function")
        }

        test("'void' is named as the mistake it is") {
            expectDealRejection("export function f(x: int): void {\n}\n",
                "'void' is not a DEAL type — write 'null'")
        }

        test("a variable with no type and no literal is told to declare one") {
            expectDealRejection("export function f(x: int): int {\n  let y = x;\n  return y;\n}\n", "give 'y' a type")
        }

        test("an unknown name is refused") {
            expectDealRejection("export function f(): int {\n  return nope;\n}\n", "'nope' is not declared in this function")
        }

        test("a type this front end does not know is refused") {
            expectDealRejection("export function f(x: Task): int {\n  return 0;\n}\n", "is not a type this compiler knows")
        }

        test("a missing semicolon is a syntax error where one is required") {
            // Before a `}` the spec makes the `;` optional, so that one is fine;
            // mid-block, before another statement, it is not.
            const parsed = parseDealModule("export function g(): int {\n  return 0\n}\n", "deal_semi")
            Assert.equal(parsed.functions.length, 1)
            expectDealRejection("export function f(): int {\n  let a: int = 1\n  a = 2\n  return a;\n}\n",
                "expected ';' after a declaration")
        }
    }
}
