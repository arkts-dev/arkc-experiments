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

let trace = 0;
function tag(value: Word): Word {
    trace = trace * 10 + 1;
    return value;
}
function test(value: string): string {
    trace = trace * 10 + 2;
    return value;
}

function match(value: Word, payload: string): string {
    switch (tag(value)) {
        case Word.B: return "member";
        default: return "default";
        case test(payload): return "payload";
    }
}

function fallthrough(value: Word): string {
    let result = "";
    switch (tag(value)) {
        case Word.A: result += "first";
        case test("b"): result += " second"; break;
        default: result += "unexpected";
    }
    return result;
}

function main() {
    arktest.assertEQ(match(Word.A, "a"), "default");
    arktest.assertEQ(trace, 12);
    trace = 0;
    arktest.assertEQ(match(Word.B, "a"), "member");
    arktest.assertEQ(trace, 1);
    trace = 0;
    arktest.assertEQ(match(Word.A, "b"), "default");
    arktest.assertEQ(trace, 12);
    trace = 0;
    arktest.assertEQ(match(Word.C, "c"), "default");
    arktest.assertEQ(trace, 12);
    trace = 0;
    arktest.assertEQ(match(Word.C, "b"), "default");
    arktest.assertEQ(trace, 12);
    trace = 0;
    arktest.assertEQ(fallthrough(Word.A), "first second");
    arktest.assertEQ(trace, 1);
}
