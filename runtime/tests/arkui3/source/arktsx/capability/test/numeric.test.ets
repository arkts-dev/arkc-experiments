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

import { Assert, suite, test } from "@koalaui/harness"
import { ExtensionGenerator, ExtensionError, parseExtension, moduleAstToJson, parseValueType, pandasmType, ValueType } from "arktsx.capability"
import { hostAuthority, arg1, arg2, arg3 } from "./support"

const NUMERIC = `module numeric

fn scale3(x: i64) -> i64 {
  return x * 3
}

fn plus(a: i64, b: i64) -> i64 {
  return a + b
}

fn minus(a: i64, b: i64) -> i64 {
  return a - b
}

fn over(a: i64, b: i64) -> i64 {
  return a / b
}

fn remainder(a: i64, b: i64) -> i64 {
  return a % b
}

fn negated(x: i64) -> i64 {
  return -x
}

fn less(a: i64, b: i64) -> bool { return a < b }
fn lessEq(a: i64, b: i64) -> bool { return a <= b }
fn greater(a: i64, b: i64) -> bool { return a > b }
fn greaterEq(a: i64, b: i64) -> bool { return a >= b }
fn same(a: i64, b: i64) -> bool { return a == b }
fn differs(a: i64, b: i64) -> bool { return a != b }

fn intRemainder(a: i32, b: i32) -> i32 {
  return a % b
}

fn doubleRemainder(a: f64, b: f64) -> f64 {
  return a % b
}

fn bigLiteral() -> i64 {
  return 5000000000L
}
`

function longArg(value: long): FixedArray<Any> {
    const args = new FixedArray<Any>(1)
    args[0] = value
    return args
}

function longPair(first: long, second: long): FixedArray<Any> {
    const args = new FixedArray<Any>(2)
    args[0] = first
    args[1] = second
    return args
}

export function main(): void {
    suite("capability numerics") {
        test("i64 is 64-bit, not a widened i32") {
            const generator = new ExtensionGenerator(hostAuthority())
            const numeric = generator.build(NUMERIC)
            // 3e9 * 3 overflows 32 bits: an i32 lowering would not reach this.
            Assert.equal(numeric.invokeLong("scale3", longArg(3000000000)), 9000000000)
            Assert.equal(numeric.invokeLong("plus", longPair(4000000000, 3000000000)), 7000000000)
            Assert.equal(numeric.invokeLong("minus", longPair(3000000000, 4000000000)), -1000000000)
            Assert.equal(numeric.invokeLong("over", longPair(9000000000, 3)), 3000000000)
            Assert.equal(numeric.invokeLong("remainder", longPair(9000000000, 7)), 9000000000 % 7)
            Assert.equal(numeric.invokeLong("negated", longArg(4000000000)), -4000000000)
            Assert.equal(numeric.invokeLong("bigLiteral"), 5000000000)
        }

        test("i64 comparisons lower to cmp.64 and agree with the language's own") {
            const generator = new ExtensionGenerator(hostAuthority())
            const numeric = generator.build(NUMERIC)
            const pairs: long[][] = [[3, 5], [5, 3], [5, 5], [-5, 3], [-3, -5], [9000000000, 4000000000]]
            for (const pair of pairs) {
                const a = pair[0]
                const b = pair[1]
                const args = longPair(a, b)
                Assert.isTrue(numeric.invokeBool("less", args) === (a < b))
                Assert.isTrue(numeric.invokeBool("lessEq", args) === (a <= b))
                Assert.isTrue(numeric.invokeBool("greater", args) === (a > b))
                Assert.isTrue(numeric.invokeBool("greaterEq", args) === (a >= b))
                Assert.isTrue(numeric.invokeBool("same", args) === (a === b))
                Assert.isTrue(numeric.invokeBool("differs", args) === (a !== b))
            }
        }

        test("remainder works on every numeric type") {
            const generator = new ExtensionGenerator(hostAuthority())
            const numeric = generator.build(NUMERIC)
            Assert.equal(numeric.invokeInt("intRemainder", arg2(17, 5)), 2)
            Assert.equal(numeric.invokeInt("intRemainder", arg2(-5, 2)), -1)
            Assert.equal(numeric.invokeDouble("doubleRemainder", arg2(7.5, 2.0)), 1.5)
            Assert.equal(numeric.invokeLong("remainder", longPair(17, 5)), 2)
        }

        test("i64 is a first-class type: pandasm i64, wire kind long") {
            Assert.equal(pandasmType(ValueType.I64), "i64")
            Assert.equal(parseValueType("i64", 1, 1), ValueType.I64)
            const json = moduleAstToJson(parseExtension(NUMERIC))
            Assert.isTrue(json.includes(`"kind":"long"`))
            Assert.isTrue(json.includes(`"type":"i64"`))
            Assert.isTrue(json.includes(`"returns":"i64"`))
        }

        test("a literal too large for i32 becomes 64-bit, with or without the suffix") {
            const generator = new ExtensionGenerator(hostAuthority())
            const extension = generator.build("module m\nfn big() -> i64 {\n  return 5000000000\n}\nfn bigger() -> i64 {\n  return 5000000000L\n}\n")
            Assert.equal(extension.invokeLong("big"), 5000000000)
            Assert.equal(extension.invokeLong("bigger"), 5000000000)
        }

        test("an integer literal takes the width of its context, a variable does not") {
            const generator = new ExtensionGenerator(hostAuthority())
            // A literal adapts: this is the same value written either way.
            const adapted = generator.build("module m\nfn f(a: i64) -> i64 {\n  return a + 1\n}\n")
            Assert.equal(adapted.invokeLong("f", longArg(4000000000)), 4000000001)

            // A typed value never does, in either direction.
            try {
                generator.build("module m\nfn f(a: i64, b: i32) -> i64 {\n  return a + b\n}\n")
                Assert.fail("expected a rejection")
            } catch (error) {
                if (!(error instanceof ExtensionError)) {
                    throw error
                }
                Assert.equal(error.phase, "check")
                Assert.isTrue(error.message.includes("no implicit conversions"))
            }
            // An explicitly 64-bit literal is a typed value, not an adaptable
            // one, so it is refused against an i32 the same way a variable is.
            try {
                generator.build("module m\nfn f(a: i32) -> i32 {\n  return a + 1L\n}\n")
                Assert.fail("expected a rejection")
            } catch (error) {
                if (!(error instanceof ExtensionError)) {
                    throw error
                }
                Assert.equal(error.phase, "check")
                Assert.isTrue(error.message.includes("no implicit conversions"), `error was: ${error.message}`)
            }

            // And a plain i32 expression cannot be returned from an i64 function.
            try {
                generator.build("module m\nfn f(a: i32) -> i64 {\n  return 1 + a\n}\n")
                Assert.fail("expected a rejection")
            } catch (error) {
                if (!(error instanceof ExtensionError)) {
                    throw error
                }
                Assert.equal(error.phase, "check")
                Assert.isTrue(error.message.includes("returns i64, returned i32"), `error was: ${error.message}`)
            }
        }
    }
}
