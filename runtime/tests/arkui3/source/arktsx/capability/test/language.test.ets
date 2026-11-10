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
import { ExtensionGenerator, ExtensionHost, HostFunction, ExtensionError, ValueType, typeName, pandasmType } from "arktsx.capability"

const HOST_RECORD = "arktsx.capability.test.hostlib.HostFns"

const HOST = new ExtensionHost([
    new HostFunction("maxOf", HOST_RECORD, "maxOf", ["i32", "i32"], "i32"),
    new HostFunction("greet", HOST_RECORD, "greet", ["std.core.String"], "std.core.String"),
])

/** Every rejection must name its phase and say something a repair can act on. */
function expectRejection(source: string, phase: string, fragment: string): void {
    const generator = new ExtensionGenerator(HOST)
    try {
        const extension = generator.build(source)
        Assert.fail(`expected '${phase}' rejection containing '${fragment}', but it compiled`)
    } catch (error) {
        if (!(error instanceof ExtensionError)) {
            throw error
        }
        Assert.equal(error.phase, phase)
        Assert.isTrue(error.message.includes(fragment), `error was: ${error.message}`)
    }
}

export function main(): void {
    suite("capability language") {
        test("types map onto pandasm types") {
            Assert.equal(pandasmType(ValueType.I32), "i32")
            Assert.equal(pandasmType(ValueType.F64), "f64")
            Assert.equal(pandasmType(ValueType.BOOL), "i32")
            Assert.equal(pandasmType(ValueType.STRING), "std.core.String")
            Assert.equal(typeName(ValueType.F64), "f64")
        }

        test("parse rejections carry a position") {
            expectRejection("fn a() -> i32 {\n  return 1\n}\n", "parse", "module <name>")
            expectRejection("module m\nfn a() -> i8 {\n  return 1\n}\n", "parse", "unknown type 'i8'")
            expectRejection("module m\nfn a() -> i32 {\n  return 1\n", "parse", "unterminated block")
            expectRejection("module m\nfn a() -> i32 {\n  return \"unterminated\n}\n", "parse", "unterminated string")
            expectRejection("module m\nfn a() -> i32 {\n  let x = @\n  return x\n}\n", "parse", "unexpected character")
            expectRejection("module m\nfn a() -> i32 {\n  while true {\n  }\n  return 0\n}\n", "parse", "rejected")
        }

        test("a module with no functions is not an extension") {
            expectRejection("module empty\n", "parse", "no functions")
        }

        test("check rejections: names, types, arity, returns") {
            expectRejection("module m\nfn a() -> i32 {\n  return missing\n}\n", "check", "unknown variable 'missing'")
            expectRejection("module m\nfn a() -> i32 {\n  return 1.5\n}\n", "check", "returns i32, returned f64")
            expectRejection("module m\nfn a() -> i32 {\n  let x = 1\n  let x = 2\n  return x\n}\n", "check", "'x' is already declared")
            expectRejection("module m\nfn a() -> i32 {\n  let x = 1\n  x = 2.5\n  return x\n}\n", "check", "'x' is i32, assigned f64")
            expectRejection("module m\nfn a(x: i32) -> i32 {\n  return x\n", "parse", "unterminated block")
            expectRejection("module m\nfn a() -> i32 {\n  let x = 1 + 1.0\n  return 1\n}\n", "check", "no implicit conversions")
            expectRejection("module m\nfn a(x: i32) -> i32 {\n  return x > 1\n}\n", "check", "returns i32, returned bool")
            expectRejection("module m\nfn a() -> i32 {\n  return nope(1)\n}\n", "check", "'nope' is not declared")
            expectRejection("module m\nfn a(x: i32) -> i32 {\n  return x\n", "parse", "unterminated")
            expectRejection("module m\nfn a() -> i32 {\n  let x = 0\n}\n", "check", "no path is guaranteed to return")
            expectRejection("module m\nfn a(x: i32) -> i32 {\n  if x > 0 {\n    return 1\n  }\n}\n", "check", "no path is guaranteed to return")
            expectRejection("module m\nfn a() -> void {\n  return 1\n}\n", "check", "void function cannot return a value")
            expectRejection("module m\nfn a() -> i32 {\n  return 1\n}\nfn b() -> i32 {\n  let x = a(1, 2)\n  return x\n}\n", "check", "takes 0 argument(s), got 2")
            expectRejection("module m\nfn a() -> void {\n  return\n}\nfn b() -> i32 {\n  let x = a()\n  return 1\n}\n", "check", "returns nothing and cannot be used as a value")
        }

        test("authority rejections: the host grants, the source does not invent") {
            expectRejection("module m\nextern evil() -> i32 = \"std.core.System.exit\"\nfn a() -> i32 {\n  return evil()\n}\n",
                "authority", "'evil' is not in the host's extension API")
            expectRejection("module m\nextern maxOf(a: i32, b: i32, c: i32) -> i32 = \"" + HOST_RECORD + ".maxOf\"\nfn a() -> i32 {\n  return maxOf(1, 2, 3)\n}\n",
                "authority", "takes 2 argument(s), the declaration has 3")
            expectRejection("module m\nextern maxOf(a: f64, b: f64) -> f64 = \"" + HOST_RECORD + ".maxOf\"\nfn a() -> f64 {\n  return maxOf(1.0, 2.0)\n}\n",
                "authority", "argument 1 is i32 in the host, declared f64")
            expectRejection("module m\nextern greet(name: string) -> i32 = \"" + HOST_RECORD + ".greet\"\nfn a() -> i32 {\n  return greet(\"x\")\n}\n",
                "authority", "returns std.core.String in the host, declared i32")
        }

        test("the generated program names only granted symbols") {
            const generator = new ExtensionGenerator(HOST)
            const source = generator.generate(`module granted
extern maxOf(a: i32, b: i32) -> i32 = "${HOST_RECORD}.maxOf"
fn biggest(a: i32, b: i32) -> i32 {
  return maxOf(a, b)
}
`)
            Assert.isTrue(source.programText.includes(`.record ${HOST_RECORD} <external>`))
            Assert.isFalse(source.programText.includes("std.core.System"))
        }
    }
}
