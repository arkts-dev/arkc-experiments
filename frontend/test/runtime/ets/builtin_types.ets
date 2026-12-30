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

module builtin_types;
import * as C from std.core

class String {}
class Object {}
class BigInt {}
class Double {}
class Number {}
class std {}

type Names = [string, number, bigint, object]
function across(x: Names): [C.String, C.Double, C.BigInt, C.Object] { return x }

enum Label: string { V = "v" }
enum Measure: number { Pi = 3.14 }

function stop(): never { throw new C.Error("unreachable") }
function select(first: boolean): int { return first ? 42 : stop() }

@Retention("SOURCE")
@interface Tag {}
function tagged(a: @Tag int, b: @Tag string): @Tag number { return a + b.length }

function main() {
    arktest.assertEQ(tagged(40, "42"), 42)
    arktest.assertEQ(select(true), 42)
    arktest.assertEQ(Label.V.valueOf(), "v")
    arktest.assertEQ(Measure.Pi.valueOf(), 3.14)
    const strings = new string[1]("test")
    arktest.assertEQ(strings[0].length, 4)
    arktest.assertTrue(new object() instanceof C.Object)

    const n: number = 1.5
    let a: Names = ["word", n, 3n, "last"]
    let q = across(a)
    arktest.assertEQ(q[0].length, 4)
    arktest.assertEQ(q[1], 1.5)
    arktest.assertEQ(q[2], 3n)
    arktest.assertTrue(q[3] instanceof string)
}
