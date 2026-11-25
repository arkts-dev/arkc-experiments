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

enum RuntimeCase { FIRST, SECOND }
class CaseKeys {
    reads: int = 0;
    get first(): string { this.reads++; return "first"; }
    get second(): string { this.reads++; return "second"; }
}
function mutableKey(value: string, key: string): int {
    switch (value) { case key: return 1; default: return 0; }
}
function enumKey(value: RuntimeCase, key: RuntimeCase): int {
    switch (value) { case key: return 1; default: return 0; }
}
function genericKey<T>(value: T, key: T): int {
    switch (value) { case key: return 1; default: return 0; }
}
function memberKey(value: string, keys: CaseKeys): int {
    switch (value) {
        case keys.first: return 1;
        default: return 0;
        case keys.second: return 2;
    }
}
function makeKey(value: int): string { return "key:" + value; }
function main() {
    arktest.assertEQ(mutableKey("first", "first"), 1);
    arktest.assertEQ(mutableKey("first", "second"), 0);
    arktest.assertEQ(enumKey(RuntimeCase.FIRST, RuntimeCase.FIRST), 1);
    arktest.assertEQ(enumKey(RuntimeCase.FIRST, RuntimeCase.SECOND), 0);
    arktest.assertEQ(genericKey<int>(3, 3), 1);
    arktest.assertEQ(genericKey<int>(3, 4), 0);
    arktest.assertEQ(genericKey<string>("first", "first"), 1);
    arktest.assertEQ(genericKey<string>("first", "second"), 0);
    arktest.assertEQ(genericKey<string>(makeKey(3), makeKey(3)), 1);
    arktest.assertEQ(genericKey<string>(makeKey(3), makeKey(4)), 0);
    arktest.assertEQ(genericKey<null>(null, null), 1);
    arktest.assertEQ(genericKey<undefined>(undefined, undefined), 1);
    arktest.assertEQ(genericKey<int | undefined>(3, undefined), 0);
    arktest.assertEQ(genericKey<int | undefined>(undefined, undefined), 1);
    const first = new CaseKeys();
    arktest.assertEQ(memberKey("first", first), 1);
    arktest.assertEQ(first.reads, 1);
    const second = new CaseKeys();
    arktest.assertEQ(memberKey("second", second), 2);
    arktest.assertEQ(second.reads, 2);
    const neither = new CaseKeys();
    arktest.assertEQ(memberKey("neither", neither), 0);
    arktest.assertEQ(neither.reads, 2);
}
