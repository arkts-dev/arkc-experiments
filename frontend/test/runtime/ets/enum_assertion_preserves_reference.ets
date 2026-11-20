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

enum AssertionNumeric { One = 1 }
enum AssertionText { One = "one" }
function numericValue(value: AssertionNumeric): int { return value as int; }
function numericEnum(value: int): AssertionNumeric { return value as AssertionNumeric; }
function textValue(value: AssertionText): string { return value as string; }
function textEnum(value: string): AssertionText { return value as AssertionText; }
function numericUnion(value: AssertionNumeric | Int): int { return value as int; }
function textUnion(value: AssertionText | string): string { return value as string; }
function enumUnion(value: AssertionNumeric | Int): AssertionNumeric { return value as AssertionNumeric; }
function main(): void {
    arktest.expectThrow(() => { numericValue(AssertionNumeric.One); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { numericEnum(1); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { textValue(AssertionText.One); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { textEnum("one"); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { numericUnion(AssertionNumeric.One); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { textUnion(AssertionText.One); }, (error: Error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { enumUnion(1); }, (error: Error) => error instanceof ClassCastError);
    arktest.assertEQ(numericUnion(1), 1);
    arktest.assertEQ(textUnion("one"), "one");
    arktest.assertTrue(enumUnion(AssertionNumeric.One) === AssertionNumeric.One);
    // Implicit assignment still performs the explicitly defined enum extraction.
    let scalar: int = AssertionNumeric.One;
    let text: string = AssertionText.One;
    arktest.assertEQ(scalar, 1);
    arktest.assertEQ(text, "one");
}
