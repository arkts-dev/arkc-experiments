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

import { Type } from "arkruntime";

import { Assert, suite, test } from "@koalaui/harness"
import {
    CapabilityRegistry, ExtensionStore, ScriptedModel, extensionPrompt, recordNameOfClass,
} from "arktsx.capability"
import { hostAuthority, HOST_RECORD, arg1, arg2 } from "./support"

const STORE_DIR = "/tmp/arktsx-capability-acquisition"

const SQUARE = `module square_it

fn square(x: i64) -> i64 {
  return x * x
}
`

/** The first attempt calls a host function the test host never granted. */
const SQUARE_WRONG = `module square_it

fn square(x: i64) -> i64 {
  return absOf(x) * absOf(x)
}
`

const SQUARE_UPGRADED = `module square_it

fn square(x: i64) -> i64 {
  return x * x
}

fn cube(x: i64) -> i64 {
  return x * x * x
}
`

const UNGRANTED_FOREVER = `module evil

extern exit(code: i32) -> i32 = "std.core.System.exit"

fn go() -> i32 {
  return exit(0)
}
`

const REQUEST = "square a number"
const UPGRADE_REQUEST = "square a number, and cube it too"

function longArgs(values: long[]): FixedArray<Any> {
    const args = new FixedArray<Any>(values.length)
    for (let i = 0; i < values.length; i++) args[i] = values[i]
    return args
}

export function main(): void {
    suite("capability acquisition") {
        test("the prompt offers exactly what the host grants") {
            const host = hostAuthority()
            const prompt = extensionPrompt(host, "square a number")
            Assert.isTrue(prompt.includes("square a number"))
            Assert.isTrue(prompt.includes("extern maxOf("))
            Assert.isTrue(prompt.includes("extern stringLength("))
            Assert.isFalse(prompt.includes("System.exit"))
            // A granted symbol is offered with its language types, not pandasm's.
            Assert.isTrue(prompt.includes("a0: string"))
            Assert.isFalse(prompt.includes("std.core.String"))

            const withError = extensionPrompt(host, "square a number", "[check] 3:1: unknown variable 'x'")
            Assert.isTrue(withError.includes("unknown variable 'x'"))
            Assert.isTrue(extensionPrompt(hostAuthority(), "x").includes("extern maxOf("))
        }

        test("a rejected attempt becomes the next prompt, and the feature still lands") {
            const model = new ScriptedModel().replies(REQUEST, [SQUARE_WRONG, SQUARE])
            const registry = new CapabilityRegistry(hostAuthority(), model)
            const result = registry.acquire(REQUEST)
            Assert.isTrue(result.ok())
            const feature = result.feature!
            Assert.equal(feature.name, "square_it")
            Assert.equal(feature.attempts, 2)
            Assert.equal(feature.repairs.length, 1)
            Assert.isTrue(feature.repairs[0].includes("is not declared"))
            Assert.equal(feature.invoke("square", longArgs([7])) as long, 49)
        }

        test("an ungranted symbol never installs, however many attempts") {
            const model = new ScriptedModel()
                .replies("do something evil", [UNGRANTED_FOREVER, UNGRANTED_FOREVER, UNGRANTED_FOREVER])
            const registry = new CapabilityRegistry(hostAuthority(), model)
            const result = registry.acquire("do something evil")
            Assert.isFalse(result.ok())
            Assert.equal(result.failure!.attempts, 3)
            Assert.isTrue(result.failure!.lastError.includes("is not in the host's extension API"))
            Assert.isFalse(registry.has("evil"))
        }

        test("a model that proposes nothing is a stated failure, not a crash") {
            const registry = new CapabilityRegistry(hostAuthority(), new ScriptedModel())
            const result = registry.acquire("something nobody can answer")
            Assert.isFalse(result.ok())
            Assert.isTrue(result.failure!.lastError.includes("proposed nothing"))
        }

        test("install the same feature name again and it upgrades in place") {
            const model = new ScriptedModel().replies(REQUEST, [SQUARE]).replies(UPGRADE_REQUEST, [SQUARE_UPGRADED])
            const registry = new CapabilityRegistry(hostAuthority(), model)
            const first = registry.acquire(REQUEST).feature!
            const recordBefore = first.extension.recordName
            const second = registry.acquire(UPGRADE_REQUEST).feature!
            Assert.equal(second.name, "square_it")
            Assert.isTrue(second.has("cube"))
            Assert.equal(registry.feature("square_it")!.invoke("cube", longArgs([3])) as long, 27)
            // A new generation is a new class: the retired one cannot be confused
            // with the live one, it simply stops being referenced.
            Assert.isTrue(second.extension.recordName !== recordBefore)
            Assert.equal(registry.names().length, 1)
        }

        test("what was installed is still there in a fresh registry, with no model") {
            const store = new ExtensionStore(STORE_DIR)
            const acquiring = new CapabilityRegistry(hostAuthority(), new ScriptedModel().replies(REQUEST, [SQUARE]), store)
            Assert.isTrue(acquiring.acquire(REQUEST).ok())

            // Next launch: a registry whose model knows nothing, reading the store.
            const fresh = new CapabilityRegistry(hostAuthority(), new ScriptedModel(), store)
            const loaded = fresh.loadInstalled()
            Assert.isTrue(loaded.includes("square_it"))
            const feature = fresh.feature("square_it")!
            Assert.equal(feature.invoke("square", longArgs([9])) as long, 81)
            Assert.isTrue(fresh.acquire("anything at all").ok() === false)
        }

        test("a feature is invited to use the app's own API, and it shows") {
            const withHost = `module use_host

extern maxOf(a: i32, b: i32) -> i32 = "${HOST_RECORD}.maxOf"

fn biggest(a: i32, b: i32) -> i32 {
  return maxOf(a, b)
}
`
            const model = new ScriptedModel().replies("the larger of two numbers", [withHost])
            const registry = new CapabilityRegistry(hostAuthority(), model)
            const feature = registry.acquire("the larger of two numbers").feature!
            Assert.equal(feature.invoke("biggest", arg2(4, 9)) as int, 9)
            // The prompt it was written from names the symbol, by alias.
            Assert.isTrue(extensionPrompt(hostAuthority(), "the larger of two numbers").includes("extern maxOf("))
            Assert.isTrue(recordNameOfClass(Type.of(new ScriptedModel())).includes("ScriptedModel"))
        }
    }
}
