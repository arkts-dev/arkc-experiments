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

// Can a loaded class's static members be *linked against* — found by name, with
// the types the caller intends to pass? An import that means "find foo.bar and
// link to its members" rests on exactly this: a signature is a FixedArray<Class>
// of parameter classes, and the VM answers whether the member exists with that
// shape. Nothing here is discovered; everything is proposed and confirmed.

import { Type } from "arkruntime";

import { Assert, suite, test } from "@koalaui/harness"
import { recordNameOfClass } from "../lib/index"
import { HostFns } from "./hostlib"

export function main(): void {
    suite("reflection: proposing a signature") {
        test("a class names itself, so a proposal does not have to be told") {
            // What a proposed link would name is derived from the class, not
            // written down anywhere — this is the whole reason a `.d.deal` can
            // say `import { maxOf } from <class>` and be resolved at load.
            Assert.equal(recordNameOfClass(Type.of(new HostFns())), "arktsx.capability.test.hostlib.HostFns")
        }

        test("a member is found by name and parameter classes, or not at all") {
            const cls = Type.of(new HostFns())
            const names = cls.getStaticMethods()
            let declaresMaxOf = false
            for (let i = 0; i < names.length; i++) {
                if (names[i].getName() === "maxOf") {
                    declaresMaxOf = true
                }
            }
            Assert.isTrue(declaresMaxOf)

            // The same name is found or refused by the *shape* proposed, which
            // is what makes a proposal a check rather than a guess.
            const maxOfInt = cls.getStaticMethod("maxOf", [Type.PRIMITIVE_INT, Type.PRIMITIVE_INT])
            Assert.isTrue(maxOfInt !== undefined)
            // `HostFns` declares no i64 overload: the lookup discriminates by
            // type, not by name. Without this the test above would pass for a
            // lookup that ignored its signature argument entirely.
            const maxOfLong = cls.getStaticMethod("maxOf", [Type.PRIMITIVE_LONG, Type.PRIMITIVE_LONG])
            Assert.isTrue(maxOfLong === undefined)
            const mix = cls.getStaticMethod("mix", [Type.PRIMITIVE_DOUBLE, Type.PRIMITIVE_DOUBLE])
            Assert.isTrue(mix !== undefined)
        }
    }
}
