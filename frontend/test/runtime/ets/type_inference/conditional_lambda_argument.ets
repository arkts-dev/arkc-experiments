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

function apply(f: (s: string) => string): string { return f("input"); }

function choose(first: boolean): string {
    return apply(first ? s => s : s => s + "!");
}

function measure(f: (i: int) => int, input: Object): int { return -1; }
function measure(f: (s: string) => int, input: string): int { return f(input); }

function length(first: boolean, second: boolean): int {
    return measure(first ? s => s.length : second ? s => s.length + 1 : s => s.length + 2, "input");
}

function main() {
    arktest.assertEQ(apply(s => s), "input");
    arktest.assertEQ(choose(true), "input");
    arktest.assertEQ(choose(false), "input!");
    arktest.assertEQ(length(true, true), 5);
    arktest.assertEQ(length(false, true), 6);
    arktest.assertEQ(length(false, false), 7);
}
