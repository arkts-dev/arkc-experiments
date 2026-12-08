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

interface S { read(x: string): int }
interface N { read(x: int): int }
class Both implements S, N {
    read(x: string): int { return 0; }
    read(x: int): int { return x; }
}
function value(input: S): int {
    if (input instanceof N) { return input.read(5); }
    return 0;
}
interface PlainRead { read(x: Object): int }
interface CallbackRead { read(x: string, callback: () => void): int }
class BothRead implements PlainRead, CallbackRead {
    read(x: Object): int { return 1; }
    read(x: string, callback: () => void): int { callback(); return 2; }
}

let callbackCalls: int = 0;
function readWithBlock(input: PlainRead): int {
    if (input instanceof CallbackRead) {
        return input.read("value") { callbackCalls++; };
    }
    return 0;
}
function readBeforeBlock(input: PlainRead): int {
    if (input instanceof CallbackRead) {
        const result = input.read("value");
        { callbackCalls += 10; }
        return result;
    }
    return 0;
}
function main() {
    arktest.assertEQ(value(new Both()), 5);
    arktest.assertEQ(readWithBlock(new BothRead()), 2);
    arktest.assertEQ(callbackCalls, 1);
    arktest.assertEQ(readBeforeBlock(new BothRead()), 1);
    arktest.assertEQ(callbackCalls, 11);
}
