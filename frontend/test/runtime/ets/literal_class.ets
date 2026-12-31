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

module literal_class
import { Type } from "arkruntime"

interface Visible {
    enabled: boolean
    readonly code: int
}

literal class Base<T> {
    readonly label?: T
    count: int = 20 + 22
}

literal class Row extends Base<string> implements Visible {
    readonly code: int
    enabled: boolean
    value: int
    readonly detail?: int
    note?: int
    readonly fixed: int = 7
    maybe: int | undefined
}

literal class Child extends Row {}
literal class Choices extends Base<string> {}
class Ordinary extends Base<string> {}

literal class Amount {
    readonly units: bigint
    fraction?: double
}

let calls = 0

function next(): int {
    return ++calls
}

function fail(): int {
    throw new Error("stop")
}

function main(): void {
    const literal: Child = {
        note: next(), value: next(), detail: next(), code: next(),
        maybe: undefined, label: "base", enabled: true
    }
    arktest.assertEQ(calls, 4)
    arktest.assertEQ(literal.note, 1)
    arktest.assertEQ(literal.value, 2)
    arktest.assertEQ(literal.detail, 3)
    arktest.assertEQ(literal.code, 4)
    arktest.assertEQ(literal.maybe, undefined)
    arktest.assertEQ(literal.label, "base")
    arktest.assertEQ(literal.count, 42)
    arktest.assertEQ(literal.fixed, 7)
    const visible: Visible = literal
    visible.enabled = false
    arktest.assertFalse(literal.enabled)
    arktest.assertEQ(visible.code, 4)

    const other: Child = { code: 9, enabled: true, maybe: 1, value: 10, count: 11 }
    arktest.assertEQ(other.count, 11)
    arktest.assertEQ(other.label, undefined)
    arktest.assertEQ(other.detail, undefined)
    arktest.assertEQ(other.note, undefined)
    arktest.assertEQ(new Ordinary().count, 42)
    arktest.assertEQ(new Base<string>().label, undefined)
    const base: Base<int> = { label: 17 }
    arktest.assertEQ(base.label, 17)
    try {
        const aborted: Row = { note: next(), code: fail(), value: next(), enabled: false, maybe: 1 }
        arktest.assertTrue(false)
    } catch (e) {
        arktest.assertEQ(e.message, "stop")
    }
    arktest.assertEQ(calls, 5)
    const preset: Choices = { label: "chosen" }
    arktest.assertEQ(preset.label, "chosen")
    const amount: Amount = { fraction: 0.125, units: 9007199254740993n }
    arktest.assertTrue(amount.units > 9007199254740992n)
    arktest.assertEQ(amount.fraction, 0.125)

    let rejected = false
    try {
        Type.from<Child>().createInstance()
    } catch (e) {
        rejected = true
    }
    arktest.assertTrue(rejected)
    const empty = Type.from<Choices>().createInstance() as Choices
    arktest.assertEQ(empty.label, undefined)
    arktest.assertEQ(empty.count, 42)
}
