/**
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

module typed_type_operators

enum Kind { Start = "start" }

let evaluations = 0;
function evaluated(x: Any): Any { evaluations++; return x; }
function done(): void { evaluations++; }
function matches(value: Any): boolean { return evaluated(value) instanceof string | undefined; }
function acceptsAny(value: Any): boolean { return evaluated(value) instanceof Any; }
function tag(value: Any): string { return typeof evaluated(value); }
function voidTest(): boolean { return done() instanceof undefined; }

function negate<T extends long>(n: T): long { return -n; }
function promoted(n: byte): int { return +n; }
function inverse(n: double): long { return ~n; }
function big(n: bigint): bigint { return ~(-n); }

function main(): void {
    arktest.assertTrue(matches(undefined));
    arktest.assertTrue(matches("start"));
    arktest.assertFalse(matches(null));
    arktest.assertFalse(matches(Kind.Start));
    arktest.assertTrue(acceptsAny(null));
    arktest.assertEQ(tag(Kind.Start), "object");
    arktest.assertEQ(tag(12), "int");
    arktest.assertTrue(voidTest());
    arktest.assertEQ(evaluations, 8);

    arktest.assertEQ(negate<long>(9007199254740993), -9007199254740993);
    arktest.assertEQ(promoted(-128), -128);
    const inverted: long = -13;
    arktest.assertEQ(inverse(12.75), inverted);
    const n: bigint = 9007199254740993n;
    arktest.assertTrue(big(n) == 9007199254740992n);
}
