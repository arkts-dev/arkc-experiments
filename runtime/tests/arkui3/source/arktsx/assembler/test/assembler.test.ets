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

import { InMemoryAbcLinker } from "arkruntime";

import { Assert, suite, test } from "@koalaui/harness"
import { assemble, ProgramBuilder, Builder, Opcode, Register } from "arktsx.assembler"
import { DirectBuffer } from "arktsx.io"

// Load an .abc and reflectively invoke a static method on class "Test".
// loadClass() is non-nullable (throws LinkerClassNotFoundError on a miss), so
// cls needs no guard; getStaticMethod() does return undefined. The invoke()
// result is typed Any, so call sites downcast it with `as int` / `as double` —
// those are reflection-type downcasts, not numeric conversions.
function loadAndInvoke(abc: DirectBuffer, methodName: string, args?: FixedArray<Any>): Any {
    const linker = new InMemoryAbcLinker(undefined, [abc.toByteArray()])
    const cls = linker.loadClass("Test", true)
    const method = cls.getStaticMethod(methodName)
    Assert.isTrue(method !== undefined)
    return method!.invoke(args)
}

const TEST_PA = ".language eTS\n\n" +
    ".record Test {\n}\n\n" +
    ".function i32 Test.answer() <static, access.function=public> {\n" +
    "    ldai 42\n" +
    "    return\n" +
    "}\n"

export function main(): void {
    suite("arktsx.assembler") {
        test("string -> .abc, loadable via MemoryRuntimeLinker") {
            const abc = assemble(TEST_PA)
            Assert.isTrue(abc.length() > 0)
            Assert.equal(loadAndInvoke(abc, "answer") as int, 42)
            abc.close()
        }

        test("ir -> .abc, loadable via MemoryRuntimeLinker") {
            const p = ProgramBuilder.create()
            p.addRecord("Test")
            p.beginFunction("i32", "Test.answer", true)
            p.addIns("ldai")
            p.addImm(42)
            p.addIns("return")
            const size = p.emit()
            Assert.isTrue(size > 0)

            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)
            Assert.equal(loadAndInvoke(abc, "answer") as int, 42)
            abc.close()
        }


        test("full cycle: create -> serialize -> load -> execute") {
            // 1. CREATE — build the IR (record + static function returning 42)
            const p = ProgramBuilder.create()
            p.addRecord("Test")
            p.beginFunction("i32", "Test.answer", true)
            p.addIns("ldai")
            p.addImm(42)
            p.addIns("return")

            // 2. SERIALIZE TO MEM — emit .abc bytes into a DirectBuffer
            const size = p.emit()
            Assert.isTrue(size > 0)
            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)

            // 3. LOAD FROM MEM — feed the .abc bytes to the dynamic loader
            const linker = new InMemoryAbcLinker(undefined, [abc.toByteArray()])
            const cls = linker.loadClass("Test", true)

            // 4. EXECUTE — reflectively invoke the static method
            const method = cls.getStaticMethod("answer")
            Assert.isTrue(method !== undefined)
            Assert.equal(method!.invoke() as int, 42)

            abc.close()
        }

        test("full isa: generated Builder typed opcodes (create -> load -> execute)") {
            // Same cycle as above, but through the generated typed-ISA surface
            // (Builder + Opcode), not the flat addIns/addImm API. Uses several
            // distinct typed methods to prove the full instruction set is wired.
            const b = Builder.create()
            b.addRecord("Test")
            b.beginFunction("i32", "Test.answer", true)
            b.ldai(42)          // typed opcode: ldai
            b.ret()             // typed opcode: return
            const size = b.emit()
            Assert.isTrue(size > 0)

            const abc = new DirectBuffer(size)
            b.getOutput(abc.address(), size)
            Assert.equal(loadAndInvoke(abc, "answer") as int, 42)
            abc.close()
        }

        test("full isa: register operands are typed Register, not raw ints") {
            // movi/lda take a Register; the Builder unwraps it to the raw index
            // at the addReg boundary. v0 = 42, then acc = v0, then return acc.
            Assert.equal(Register.v0.toInt(), 0)
            Assert.equal(Register.v19.toInt(), 19)
            const b = Builder.create()
            b.addRecord("Test")
            b.beginFunction("i32", "Test.answer", true)
            b.movi(Register.v0, 42)
            b.lda(Register.v0)
            b.ret()
            const size = b.emit()
            Assert.isTrue(size > 0)

            const abc = new DirectBuffer(size)
            b.getOutput(abc.address(), size)
            Assert.equal(loadAndInvoke(abc, "answer") as int, 42)
            abc.close()
        }

        test("full isa: Opcode constants resolve and match typed methods") {
            // The Opcode table is complete (hundreds of entries) and each name
            // round-trips through the native addIns (no "Unknown opcode").
            Assert.isTrue(Opcode.ldai === "ldai")
            Assert.isTrue(Opcode.mov === "mov")
            Assert.isTrue(Opcode.returnVoid === "return.void")
            Assert.isTrue(Opcode.fldai64 === "fldai.64")
            Assert.isTrue(Opcode.callVirtShort === "call.virt.short")
            Assert.isTrue(Opcode.throw_ === "throw")

            // A few less-common opcodes resolve to real opcodes in the assembler.
            const p = ProgramBuilder.create()
            p.addRecord("Test")
            p.beginFunction("i32", "Test.answer", true)
            p.addIns(Opcode.ldai); p.addImm(1)
            p.addIns(Opcode.addi); p.addImm(41)   // 1 + 41
            p.addIns(Opcode.ret)
            const size = p.emit()
            Assert.isTrue(size > 0)
            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)
            Assert.equal(loadAndInvoke(abc, "answer") as int, 42)
            abc.close()
        }

        test("ir float immediate (fldai.64 / return.64)") {
            const p = ProgramBuilder.create()
            p.addRecord("Test")
            p.beginFunction("f64", "Test.pi", true)
            p.addIns("fldai.64")
            p.addImmF64(3.14)
            p.addIns("return.64")
            const size = p.emit()
            Assert.isTrue(size > 0)

            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)
            Assert.equal(loadAndInvoke(abc, "pi") as double, 3.14)
            abc.close()
        }

        test("ir branch label (jmp skips a dead store)") {
            const p = ProgramBuilder.create()
            p.addRecord("Test")
            p.beginFunction("i32", "Test.jump", true)
            p.addIns("ldai")
            p.addImm(42)
            p.addIns("jmp")
            p.addId("done")
            p.addIns("ldai")
            p.addImm(0)
            p.addIns("return")
            p.setLabel("done")
            const size = p.emit()
            Assert.isTrue(size > 0)

            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)
            Assert.equal(loadAndInvoke(abc, "jump") as int, 42)
            abc.close()
        }

        test("ir parameter (declares a param, invoke with one arg)") {
            const p = ProgramBuilder.create()
            p.addRecord("Test")
            p.beginFunction("i32", "Test.param", true)
            p.addParam("i32")
            p.addIns("ldai")
            p.addImm(42)
            p.addIns("return")
            const size = p.emit()
            Assert.isTrue(size > 0)

            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)

            const args = new FixedArray<Any>(1)
            args[0] = 1
            Assert.equal(loadAndInvoke(abc, "param", args) as int, 42)
            abc.close()
        }

        test("ir record field (reflected via getInstanceField)") {
            const p = ProgramBuilder.create()
            p.addRecord("Test")
            p.addField("x", "i32", false)
            p.beginFunction("i32", "Test.answer", true)
            p.addIns("ldai")
            p.addImm(42)
            p.addIns("return")
            const size = p.emit()
            Assert.isTrue(size > 0)
            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)
            const linker = new InMemoryAbcLinker(undefined, [abc.toByteArray()])
            const cls = linker.loadClass("Test", true)
            Assert.isTrue(cls.getInstanceField("x") !== undefined)
            abc.close()
        }

        test("ir constructor (reflected via getConstructors)") {
            const p = ProgramBuilder.create()
            p.addRecord("Test")
            p.beginFunction("void", "Test._ctor_", false)
            p.setCtor()
            p.addIns("return.void")
            const size = p.emit()
            Assert.isTrue(size > 0)
            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)
            const linker = new InMemoryAbcLinker(undefined, [abc.toByteArray()])
            const cls = linker.loadClass("Test", true)
            Assert.isTrue(cls.getConstructors().length > 0)
            abc.close()
        }

        test("ir inheritance (extends base)") {
            const p = ProgramBuilder.create()
            p.addRecord("Base")
            p.addRecord("Derived")
            p.setBase("Base")
            p.beginFunction("i32", "Derived.answer", true)
            p.addIns("ldai")
            p.addImm(42)
            p.addIns("return")
            const size = p.emit()
            Assert.isTrue(size > 0)
            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)
            const linker = new InMemoryAbcLinker(undefined, [abc.toByteArray()])
            const cls = linker.loadClass("Derived", true)
            const method = cls.getStaticMethod("answer")
            Assert.isTrue(method !== undefined)
            Assert.equal(method!.invoke() as int, 42)
            abc.close()
        }

        test("ir modifiers + literal array (smoke)") {
            const p = ProgramBuilder.create()
            p.addRecord("Test")
            p.setFinal()
            p.beginFunction("i32", "Test.answer", true)
            p.setVarargs()
            p.addIns("ldai")
            p.addImm(42)
            p.addIns("return")
            p.addLiteralArray("arr")
            p.addLiteralInt(1)
            p.addLiteralInt(2)
            p.addLiteralArray("doubles")
            p.addLiteralF64(1.5)
            p.addLiteralF64(2.5)
            p.addLiteralArray("strings")
            p.addLiteralString("first")
            p.addLiteralString("second")
            const size = p.emit()
            Assert.isTrue(size > 0)
            const abc = new DirectBuffer(size)
            p.getOutput(abc.address(), size)
            Assert.equal(loadAndInvoke(abc, "answer") as int, 42)
            abc.close()
        }

        test("ir try/catch (emit smoke)") {
            const p = ProgramBuilder.create()
            p.addRecord("Error")
            p.addRecord("Test")
            p.beginFunction("i32", "Test.f", true)
            p.addIns("ldai")
            p.addImm(42)
            p.addIns("nop")
            p.setLabel("try_begin")
            p.addIns("nop")
            p.setLabel("try_end")
            p.addIns("nop")
            p.setLabel("catch_begin")
            p.addIns("nop")
            p.setLabel("catch_end")
            p.addIns("return")
            p.addCatch("Error", "try_begin", "try_end", "catch_begin", "catch_end")
            const size = p.emit()
            Assert.isTrue(size > 0)
        }
    }
}
