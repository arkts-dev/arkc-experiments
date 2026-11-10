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
import { writeFileSync } from "arktsx.io"
import {
    ExtensionGenerator, ExtensionStore,
    ExtensionTestCase, runExtensionTests, ValueType, recordNameFor,
} from "arktsx.capability"
import { hostAuthority, HOST_RECORD, arg1, arg2, arg3 } from "./support"

const ARITHMETIC = `module mathx

fn abs(x: i32) -> i32 {
  if x < 0 {
    return 0 - x
  }
  return x
}

fn sumTo(n: i32) -> i32 {
  let total = 0
  let i = 1
  while i <= n {
    total = total + i
    i = i + 1
  }
  return total
}

fn twice(x: i32) -> i32 {
  return x * 2
}

fn quad(x: i32) -> i32 {
  return twice(twice(x))
}

fn inRange(x: i32, lo: i32, hi: i32) -> bool {
  return x >= lo && x <= hi
}
`

const FLOATS = `module floatx

fn average(a: f64, b: f64) -> f64 {
  let sum = a + b
  return sum / 2.0
}

fn negate(x: f64) -> f64 {
  return -x
}

fn scaled(a: f64, b: f64) -> f64 {
  return a * a + b * 2.5
}
`

const WITH_HOST = `module usehost

extern maxOf(a: i32, b: i32) -> i32 = "${HOST_RECORD}.maxOf"
extern minOf(a: i32, b: i32) -> i32 = "${HOST_RECORD}.minOf"

fn maxOfThree(a: i32, b: i32, c: i32) -> i32 {
  return maxOf(maxOf(a, b), c)
}

fn clamp(x: i32, lo: i32, hi: i32) -> i32 {
  let upper = minOf(x, hi)
  return maxOf(upper, lo)
}
`

const WITH_STRINGS = `module stringx

extern greet(name: string) -> string = "${HOST_RECORD}.greet"
extern stringLength(text: string) -> i32 = "${HOST_RECORD}.stringLength"

fn shout(name: string) -> string {
  return greet(name)
}

fn nameLength(name: string) -> i32 {
  let greeting = greet(name)
  return stringLength(greeting)
}
`

export function main(): void {
    suite("capability execution") {
        test("i32: branches, loops, unary minus, internal calls") {
            const generator = new ExtensionGenerator(hostAuthority())
            const math = generator.build(ARITHMETIC)
            Assert.equal(math.invokeInt("abs", arg1(-5)), 5)
            Assert.equal(math.invokeInt("abs", arg1(0)), 0)
            Assert.equal(math.invokeInt("abs", arg1(7)), 7)
            Assert.equal(math.invokeInt("sumTo", arg1(10)), 55)
            Assert.equal(math.invokeInt("sumTo", arg1(0)), 0)
            Assert.equal(math.invokeInt("quad", arg1(3)), 12)
            Assert.isTrue(math.invokeBool("inRange", arg3(5, 1, 10)))
            Assert.isFalse(math.invokeBool("inRange", arg3(11, 1, 10)))
            Assert.isFalse(math.invokeBool("inRange", arg3(0, 1, 10)))
        }

        test("f64: literals, arithmetic, comparison, negation") {
            const generator = new ExtensionGenerator(hostAuthority())
            const floats = generator.build(FLOATS)
            Assert.equal(floats.invokeDouble("average", arg2(3.0, 4.0)), 3.5)
            Assert.equal(floats.invokeDouble("negate", arg1(2.5)), -2.5)
            Assert.equal(floats.invokeDouble("scaled", arg2(2.0, 4.0)), 14.0)
        }

        test("f64: whole-number literals survive as floats") {
            const generator = new ExtensionGenerator(hostAuthority())
            const extension = generator.build(`module whole
fn half(x: f64) -> f64 {
  return x / 2.0
}
fn identity(x: f64) -> f64 {
  return x * 1.0
}
`)
            Assert.equal(extension.invokeDouble("half", arg1(5.0)), 2.5)
            Assert.equal(extension.invokeDouble("identity", arg1(3.0)), 3.0)
        }

        test("host calls: granted symbols, nested and in a let") {
            const generator = new ExtensionGenerator(hostAuthority())
            const extension = generator.build(WITH_HOST)
            Assert.equal(extension.invokeInt("maxOfThree", arg3(4, 9, 6)), 9)
            Assert.equal(extension.invokeInt("clamp", arg3(15, 0, 10)), 10)
            Assert.equal(extension.invokeInt("clamp", arg3(-3, 0, 10)), 0)
            Assert.equal(extension.invokeInt("clamp", arg3(5, 0, 10)), 5)
        }

        test("strings: literal, parameter, host round trip") {
            const generator = new ExtensionGenerator(hostAuthority())
            const extension = generator.build(WITH_STRINGS)
            Assert.equal(extension.invokeString("shout", arg1("ada")), "hello, ada")
            Assert.equal(extension.invokeInt("nameLength", arg1("bob")), 10)
        }

        test("string constants survive quoting and newlines") {
            const generator = new ExtensionGenerator(hostAuthority())
            const extension = generator.build(`module quoted
extern stringLength(text: string) -> i32 = "${HOST_RECORD}.stringLength"
fn quotedLength() -> i32 {
  let text = "say \\"hi\\"\\nnow"
  return stringLength(text)
}
`)
            Assert.equal(extension.invokeInt("quotedLength"), 12)   // say "hi" (8) + newline + now (3)
        }

        test("record names are unique per generation and stable per source") {
            const generator = new ExtensionGenerator(hostAuthority())
            const first = generator.compile(ARITHMETIC)
            const second = generator.compile(ARITHMETIC)
            const other = generator.compile(ARITHMETIC + "\nfn extra() -> i32 {\n  return 1\n}\n")
            Assert.equal(first.recordName, second.recordName)
            Assert.isTrue(first.recordName !== other.recordName)
            Assert.equal(first.recordName, recordNameFor("mathx", ARITHMETIC))
            Assert.isTrue(first.recordName.startsWith("Cap_Mathx_"))
            first.close()
            second.close()
            other.close()
        }

        test("the generated program is inspectable text") {
            const generator = new ExtensionGenerator(hostAuthority())
            const source = generator.generate(WITH_HOST)
            Assert.isTrue(source.programText.includes(".record Cap_Usehost_"))
            Assert.isTrue(source.programText.includes(`.record ${HOST_RECORD} <external>`))
            Assert.isTrue(source.programText.includes(`call.short ${HOST_RECORD}.maxOf:(i32,i32), `))
            Assert.isTrue(source.functionNames.length === 2)
        }

        test("persistence: save, reload from disk with no assembler, invoke") {
            const generator = new ExtensionGenerator(hostAuthority())
            const store = new ExtensionStore("/tmp/arktsx-capability-store")
            const artifact = generator.compile(WITH_HOST)
            store.save(artifact)
            artifact.close()

            Assert.isTrue(store.has("usehost"))
            Assert.isTrue(store.list().includes("usehost"))

            // No generator, no host, no assembler — two files and a linker.
            const reloaded = store.load("usehost")
            Assert.equal(reloaded.recordName, recordNameFor("usehost", WITH_HOST))
            Assert.equal(reloaded.invokeInt("maxOfThree", arg3(1, 2, 3)), 3)
            Assert.equal(reloaded.invokeInt("clamp", arg3(42, 0, 10)), 10)
            Assert.isTrue(reloaded.has("clamp"))
            Assert.isFalse(reloaded.has("nope"))
        }

        test("a module name that is not an identifier never becomes a path") {
            const store = new ExtensionStore("/tmp/arktsx-capability-store")
            // A module name is joined into a file path, and the names a caller
            // passes are strings from outside the store. Each of these would
            // read or link a file from somewhere else entirely if it got as far
            // as `sourcePath`, so all of them have to be refused first.
            for (const name of ["../escape", "..", "/etc/passwd", "a/b", "", "1leading"]) {
                let refused = ""
                try {
                    store.load(name)
                } catch (error) {
                    refused = `${error}`
                }
                Assert.isTrue(refused.length > 0, `'${name}' should be refused`)
            }
        }

        test("a saved artifact is refused when its bytecode is replaced") {
            const generator = new ExtensionGenerator(hostAuthority())
            const store = new ExtensionStore("/tmp/arktsx-capability-store-digest")
            const artifact = generator.compile(WITH_HOST)
            store.save(artifact)
            artifact.close()

            // Reloading what was written works...
            Assert.equal(store.load("usehost").invokeInt("maxOfThree", arg3(1, 2, 3)), 3)

            // ...and the same file, corrupted, does not: the bytecode is linked
            // rather than compiled, so it is checked against the digest recorded
            // beside its source before any of it reaches the linker.
            writeFileSync(store.bytecodePath("usehost"), "not bytecode")
            let refused = ""
            try {
                store.load("usehost")
            } catch (error) {
                refused = `${error}`
            }
            Assert.isTrue(refused.length > 0)
        }

        test("self-test reports counterexamples, not just a boolean") {
            const generator = new ExtensionGenerator(hostAuthority())
            const extension = generator.build(WITH_HOST)
            const report = runExtensionTests(extension, [
                new ExtensionTestCase("maxOfThree", arg3(1, 2, 3), "3"),
                new ExtensionTestCase("clamp", arg3(15, 0, 10), "10"),
                new ExtensionTestCase("clamp", arg3(15, 0, 10), "9"),
            ])
            Assert.equal(report.passed(), 2)
            Assert.equal(report.failed(), 1)
            Assert.isFalse(report.ok())
            Assert.isTrue(report.summary().includes("expected 9, got 10"))
        }

        test("float expectations compare numerically, not as text") {
            const generator = new ExtensionGenerator(hostAuthority())
            const extension = generator.build(FLOATS)
            const report = runExtensionTests(extension, [
                new ExtensionTestCase("average", arg2(1.0, 2.0), "1.5000000", ValueType.F64),
                new ExtensionTestCase("average", arg2(1.0, 2.0), "9.0", ValueType.F64),
            ])
            Assert.equal(report.passed(), 1)
            Assert.equal(report.failed(), 1)
        }
    }
}
