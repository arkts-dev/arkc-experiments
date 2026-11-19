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

class AssertionLeft {}
class AssertionRight {}
function impossibleLiteral(): bigint { return "a" as bigint; }
function impossibleClass(value: AssertionLeft): AssertionRight { return value as AssertionRight; }
function impossibleUnion(value: Int | Boolean): Double | Float { return value as Double | Float; }
function erasedLiteral(value: string): "yes" { return value as "yes"; }
function erasedLiteralUnion(value: string): "yes" | "ok" { return value as "yes" | "ok"; }
function sameString(value: string): string { return value as string; }
function strictNullish(left: null, right: undefined): boolean { return left === right; }
function unrelatedEquality(value: number | string, other: AssertionLeft): boolean { return value === other; }
function main(): void {
    arktest.expectThrow(() => { impossibleLiteral(); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { impossibleClass(new AssertionLeft()); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { impossibleUnion(1); }, (error: Error) => error instanceof ClassCastError);
    // Literal restrictions are erased to String, not checked as string contents.
    arktest.assertEQ(erasedLiteral("no"), "no");
    arktest.assertEQ(erasedLiteralUnion("no"), "no");
    arktest.assertEQ(sameString("a"), "a");
    arktest.assertFalse("a" == "b");
    arktest.assertFalse(unrelatedEquality("5 px", new AssertionLeft()));
    arktest.assertFalse(unrelatedEquality(5, new AssertionLeft()));
    arktest.assertFalse(strictNullish(null, undefined));
    let hidden: Object = 1n;
    arktest.assertTrue(1n == hidden);
    arktest.assertTrue(hidden == 1n);
    arktest.assertFalse(2n == hidden);
    arktest.assertEQ(1 as int, 1);
    arktest.assertEQ(1 as long, Int.toLong(1));
}
