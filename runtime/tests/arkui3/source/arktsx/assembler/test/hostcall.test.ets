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

import { AbcLinker, InMemoryAbcLinker, Type } from "arkruntime";

import { Assert, suite, test } from "@koalaui/harness"
import { assemble } from "arktsx.assembler"
import { DirectBuffer, writeBinarySync, ensureDirSync, readFileBinarySync, existsSync } from "arktsx.io"
import { HostMath } from "./hostlib"

/**
 * P0 spike for [[Self_Improving_Runtime]]: the facts a runtime capability
 * synthesiser stands on, verified rather than assumed.
 *
 *  A. assembled code can call a host class that lives in the app's own
 *     (boot-linked) bytecode — the whole design rests on this;
 *  B. the host record name is derivable from reflection, so "does this symbol
 *     exist?" can be answered against the *live* VM before emitting anything;
 *  C. strings cross the boundary in both directions;
 *  D. the frame rule: locals occupy the low registers, params the top
 *     `params.size()` registers (pandasm lays out [locals][params]);
 *  E. branches and labels;
 *  F. a persisted `.abc` reloads from a file path — the durability half.
 */

const HOST_RECORD = "arktsx.assembler.test.hostlib.HostMath"

// A host class is named by its module path, so the record name an assembled
// program must declare is `<package>.<dirs>.<file>.<Class>`. Deriving it from
// the descriptor makes the compile step verifiable against the live runtime
// instead of against a hand-maintained table.
function recordNameOf(cls: Type): string {
    const descriptor = cls.getDescriptor()   // e.g. Larktsx/assembler/test/hostlib/HostMath;
    const body = descriptor.substring(1, descriptor.length - 1)
    return body.replaceAll("/", ".")
}

// Cap.callHost(a) = HostMath.addToBase(a)          -- B.1: call into the host
// Cap.tag() = "assembled"                          -- B.2: string constant
// Cap.greetViaHost(s) = HostMath.greet(s)          -- B.3: strings both ways
// Cap.frame(a,b) = (a+b)*2 - b                     -- D: locals + params-by-name
// Cap.maxOf(a,b) = max(a,b)                        -- B.5: branch + label
const CAP_PA = ".language eTS\n\n" +
    ".record std.core.String <external>\n" +
    ".record " + HOST_RECORD + " <external>\n" +
    ".function i32 " + HOST_RECORD + ".addToBase(i32 a0) <external, access.function=public>\n" +
    ".function std.core.String " + HOST_RECORD + ".greet(std.core.String a0) <external, access.function=public>\n\n" +
    ".record Cap {\n}\n\n" +
    ".function i32 Cap.callHost(i32 a0) <static, access.function=public> {\n" +
    "    call.short " + HOST_RECORD + ".addToBase:(i32), a0\n" +
    "    return\n" +
    "}\n\n" +
    ".function std.core.String Cap.tag() <static, access.function=public> {\n" +
    "    lda.str \"assembled\"\n" +
    "    return.obj\n" +
    "}\n\n" +
    ".function std.core.String Cap.greetViaHost(std.core.String a0) <static, access.function=public> {\n" +
    "    call.short " + HOST_RECORD + ".greet:(std.core.String), a0\n" +
    "    return.obj\n" +
    "}\n\n" +
    ".function i32 Cap.frame(i32 a0, i32 a1) <static, access.function=public> {\n" +
    "    mov v0, a1\n" +
    "    lda a0\n" +
    "    add2 v0\n" +
    "    sta v1\n" +
    "    lda v1\n" +
    "    add2 v1\n" +
    "    sta v2\n" +
    "    lda v2\n" +
    "    sub2 v0\n" +
    "    return\n" +
    "}\n\n" +
    ".function i32 Cap.maxOf(i32 a0, i32 a1) <static, access.function=public> {\n" +
    "    lda a0\n" +
    "    jgt a1, take_a\n" +
    "    lda a1\n" +
    "    return\n" +
    "take_a:\n" +
    "    return\n" +
    "}\n"

const PERSIST_RECORD = "PersistCap"
const PERSIST_PA = ".language eTS\n\n" +
    ".record " + PERSIST_RECORD + " {\n}\n\n" +
    ".function i32 " + PERSIST_RECORD + ".answer() <static, access.function=public> {\n" +
    "    ldai 7\n" +
    "    return\n" +
    "}\n"

const SPIKE_DIR = "/tmp/arktsx-cap-spike"

// The invoke() result is typed Any, so call sites downcast it with `as int` /
// `as String` — reflection-type downcasts, not numeric conversions (the same
// distinction assembler.test.ets documents).
function invokeStatic(record: string, abc: DirectBuffer, methodName: string, args?: FixedArray<Any>): Any {
    const linker = new InMemoryAbcLinker(undefined, [abc.toByteArray()])
    const cls = linker.loadClass(record, true)
    const method = cls.getStaticMethod(methodName)
    Assert.isTrue(method !== undefined)
    return method!.invoke(args)
}

function i32Args(a: int, b: int): FixedArray<Any> {
    const args = new FixedArray<Any>(2)
    args[0] = a
    args[1] = b
    return args
}

function oneArg(a: Any): FixedArray<Any> {
    const args = new FixedArray<Any>(1)
    args[0] = a
    return args
}

export function main(): void {
    suite("runtime synthesis (P0 spike)") {
        test("B: host record name is derivable from reflection") {
            const derived = recordNameOf(Type.of(new HostMath()))
            console.log("SPIKE recordNameOf -> " + derived + " (getName=" + Type.of(new HostMath()).getName() + ")")
            Assert.equal(derived, HOST_RECORD)
        }

        test("A: assembled code calls a host class in the boot linker") {
            const abc = assemble(CAP_PA)
            Assert.isTrue(abc.length() > 0)
            Assert.equal(invokeStatic("Cap", abc, "callHost", oneArg(2)) as int, 42)
            abc.close()
        }

        test("C: string constant out of assembled code") {
            const abc = assemble(CAP_PA)
            Assert.equal(invokeStatic("Cap", abc, "tag") as String, "assembled")
            abc.close()
        }

        test("C: host call returning a string") {
            const abc = assemble(CAP_PA)
            Assert.equal(invokeStatic("Cap", abc, "greetViaHost", oneArg("ada")) as String,
                "host says hi to ada")
            abc.close()
        }



        test("D: parameters are read by name, v-registers are locals") {
            const abc = assemble(CAP_PA)
            Assert.equal(invokeStatic("Cap", abc, "frame", i32Args(3, 4)) as int, 10)
            Assert.equal(invokeStatic("Cap", abc, "frame", i32Args(0, 0)) as int, 0)
            abc.close()
        }

        test("D: a numeric v-register never names a parameter") {
            // The trap: parameters are addressed by name (a0, a1, ...) and sit
            // *above* every v-register, so `mov v0, v1` reads an uninitialised
            // local instead of the first parameter. The program assembles and
            // then fails the VM's bytecode verifier — an error a generator
            // would otherwise discover one whole round trip later.
            const wrong = ".language eTS\n\n" +
                ".record Bad {\n}\n\n" +
                ".function i32 Bad.f(i32 a0) <static, access.function=public> {\n" +
                "    mov v0, v1\n" +
                "    lda v0\n" +
                "    return\n" +
                "}\n"
            const abc = assemble(wrong)
            Assert.isTrue(abc.length() > 0)   // the assembler is happy...
            let rejected = false
            try {
                const linker = new InMemoryAbcLinker(undefined, [abc.toByteArray()])
                linker.loadClass("Bad", true)
            } catch (error) {
                rejected = true                  // ...the verifier is not
            }
            Assert.isTrue(rejected)
            abc.close()
        }

        test("E: branch and label") {
            const abc = assemble(CAP_PA)
            Assert.equal(invokeStatic("Cap", abc, "maxOf", i32Args(9, 4)) as int, 9)
            Assert.equal(invokeStatic("Cap", abc, "maxOf", i32Args(4, 9)) as int, 9)
            abc.close()
        }

        test("F: persisted .abc reloads from a file path") {
            ensureDirSync(SPIKE_DIR)
            const path = SPIKE_DIR + "/persist.abc"

            const abc = assemble(PERSIST_PA)
            writeBinarySync(path, abc)
            abc.close()
            Assert.isTrue(existsSync(path))

            // The durable half of the design: no assembler in the loop, just a
            // path — this is how a capability comes back on the next launch.
            const linker = new AbcLinker(undefined, [path])
            const cls = linker.loadClass(PERSIST_RECORD, true)
            const method = cls.getStaticMethod("answer")
            Assert.isTrue(method !== undefined)
            Assert.equal(method!.invoke() as int, 7)

            const bytes = readFileBinarySync(path)
            Assert.isTrue(bytes.length() > 0)
            bytes.close()
        }

        test("F: two linkers keep same-named records isolated") {
            // One generation per capability, each in its own linker, means a
            // retired version can never shadow (or be shadowed by) a live one.
            const first = assemble(".language eTS\n\n.record Dup {\n}\n\n" +
                ".function i32 Dup.answer() <static, access.function=public> {\n    ldai 1\n    return\n}\n")
            const second = assemble(".language eTS\n\n.record Dup {\n}\n\n" +
                ".function i32 Dup.answer() <static, access.function=public> {\n    ldai 2\n    return\n}\n")

            const a = new InMemoryAbcLinker(undefined, [first.toByteArray()])
            const b = new InMemoryAbcLinker(undefined, [second.toByteArray()])
            const ma = a.loadClass("Dup", true).getStaticMethod("answer")
            const mb = b.loadClass("Dup", true).getStaticMethod("answer")
            Assert.equal(ma!.invoke() as int, 1)
            Assert.equal(mb!.invoke() as int, 2)

            first.close()
            second.close()
        }
    }
}
