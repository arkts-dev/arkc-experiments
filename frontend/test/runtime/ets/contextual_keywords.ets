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

module contextual;

@interface Names { readonly: int = 0 }
@Names({ readonly: 1 })
class readonly { value: int = 1 }
type namespace = readonly
type is = namespace
type yield = is

function first<out extends Object>(x: out): out { return x }
class Tag<out = string> {
    item: out
    constructor(value: out) { this.item = value }
}

interface Fields { readonly: int; get: int; set: int }
class C implements Fields {
    readonly: int = 15
    get: int = 11
    set: int = 16
}

interface Method { readonly(): int }
class A implements Method {
    struct: int = 17
    readonly(): int { return 18 }
}

function struct(): int { return 1 }
function var(): int { return 2 }
function finally(): int { return 3 }

function main() {
    struct()
    var()
    const c: Fields = first<C>(new C())
    arktest.assertEQ(c.readonly + c.get + c.set, 42)
    let a = new A()
    const n: yield = new readonly()
    let count = struct() + var() + finally()
    arktest.assertEQ(a.struct + a.readonly() + n.value + count, 42)
    const tag: Tag = new Tag("value")
    arktest.assertEQ(tag.item, "value")
    const xs: (readonly)[] = [n]
    arktest.assertEQ(xs[0].value, 1)
}
