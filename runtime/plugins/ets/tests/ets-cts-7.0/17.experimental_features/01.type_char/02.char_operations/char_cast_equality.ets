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

/*---
desc: >-
    Comparing a char with a value cast to char | undefined compares
    character values. Undefined compares unequal. Casting null or a
    boxed integer to that union throws ClassCastError.
---*/

function cmp(a: char, b: Any): boolean {
    return a == (b as char | undefined)
}

function main(): int {
    let suite = new arktest.ArkTestsuite("char_checkcast_equality");

    suite.addTest("cmp with Char same value returns true", () => {
        arktest.assertTrue(cmp(c'a', c'a'))
    });

    suite.addTest("cmp with Char different value returns false", () => {
        arktest.assertFalse(cmp(c'a', c'b'))
    });

    suite.addTest("cmp with Char boundary null char", () => {
        arktest.assertTrue(cmp(c'\u0000', c'\u0000'))
    });

    suite.addTest("cmp with Char boundary max char", () => {
        arktest.assertTrue(cmp(c'\uFFFF', c'\uFFFF'))
    });

    suite.addTest("undefined is permitted and unequal", () => {
        arktest.assertFalse(cmp(c'a', undefined))
    });

    suite.addTest("null fails the cast", () => {
        arktest.expectThrow(() => { cmp(c'a', null) }, e => e instanceof ClassCastError)
    });

    suite.addTest("an integer with the same code point fails the cast", () => {
        arktest.expectThrow(() => { cmp(c'a', 97) }, e => e instanceof ClassCastError)
    });

    return suite.run();
}
