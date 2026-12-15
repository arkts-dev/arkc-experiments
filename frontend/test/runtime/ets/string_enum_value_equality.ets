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

enum Word { A = "a", B = "a", C = "c" }
enum Other { A = "a", C = "c" }
type Alias = Word;
let trace = 0;
function word(value: Word): Word { trace = trace * 10 + 1; return value; }
function text(value: string): string { trace = trace * 10 + 2; return value; }
function equal(left: Word, right: Word): boolean {
    return word(left) === word(right);
}
function enumCase(value: string): int {
    switch (text(value)) {
        case word(Word.B): return 1;
        case word(Word.C): return 2;
        default: return 0;
    }
}
function stringCase(value: Word): int {
    switch (word(value)) {
        case text("a"): return 1;
        case text("c"): return 2;
        default: return 0;
    }
}
function duplicateCase(value: Word): int {
    switch (value) {
        case Word.B: return 1;
        case Word.A: return 2;
        default: return 0;
    }
}
function otherCase(value: Word): int {
    switch (value) {
        case Other.A: return 1;
        default: return 0;
    }
}
function bounded<T extends Word>(value: T): int {
    switch (value) {
        case "a": return 1;
        default: return 0;
    }
}
function alias(value: Alias): int {
    switch (value) {
        case "a": return 1;
        default: return 0;
    }
}
function equality(left: Word, right: string): void {
    arktest.assertFalse(left == right);
    arktest.assertFalse(right == left);
    arktest.assertFalse(left === right);
    arktest.assertFalse(right === left);
    arktest.assertTrue(left != right);
    arktest.assertTrue(right !== left);
}
function main() {
    arktest.assertFalse(equal(Word.A, Word.B));
    arktest.assertEQ(trace, 11);
    trace = 0;
    arktest.assertFalse(equal(Word.A, Word.C));
    arktest.assertEQ(trace, 11);
    trace = 0;
    arktest.assertEQ(enumCase("a"), 0);
    arktest.assertEQ(trace, 211);
    trace = 0;
    arktest.assertEQ(stringCase(Word.B), 0);
    arktest.assertEQ(trace, 122);
    trace = 0;
    arktest.assertEQ(enumCase("c"), 0);
    arktest.assertEQ(trace, 211);
    trace = 0;
    arktest.assertEQ(stringCase(Word.C), 0);
    arktest.assertEQ(trace, 122);
    trace = 0;
    arktest.assertEQ(enumCase("z"), 0);
    arktest.assertEQ(trace, 211);
    arktest.assertEQ(duplicateCase(Word.A), 2);
    arktest.assertEQ(otherCase(Word.B), 0);
    arktest.assertEQ(bounded(Word.A), 0);
    arktest.assertEQ(alias(Word.B), 0);
    equality(Word.A, "a");
    equality(Word.B, "a");
    arktest.assertFalse(Word.A === Other.A);
    arktest.assertFalse(Word.A === Other.C);
}
