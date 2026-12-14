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


function tagString(x: string): int { return 1; }
function tagAny(x: Any): int { return 2; }
overload tag { tagString, tagAny }
function defer(value: string | undefined): () => int {
    const present = value !== undefined;
    const copy = value;
    value = undefined;
    return () => present ? tag(copy) : 0;
}
function deferWithReplacement(value: string | undefined): () => int {
    const present = value !== undefined;
    let copy: string | undefined = value;
    return () => {
        copy = undefined;
        return present ? tag(copy) : 0;
    };
}

function savedBeforeCapture(value: string | undefined): () => int {
    let saved = false;
    saved = value !== undefined;
    const present = saved;
    return (): int => present ? value.length : 0;
}

function readers(value: string | undefined): Array<() => int> {
    const result = new Array<() => int>();
    for (let i = 0; i < 2; ++i) {
        const copy = value;
        const present = copy !== undefined;
        result.push((): int => present ? copy.length : 0);
        value = undefined;
    }
    return result;
}

function readCopy(value: string | undefined): int {
    let count = 0;
    for (let i = 0; i < 2; ++i) {
        const copy = value;
        const present = copy !== undefined;
        const read = (): int => present ? tag(copy) : 0;
        count += read();
    }
    return count;
}

function main(): void {
    arktest.assertEQ(savedBeforeCapture("abc")(), 3);
    const callbacks = readers("abc");
    arktest.assertEQ(callbacks[0](), 3);
    arktest.assertEQ(callbacks[1](), 0);
    arktest.assertEQ(readCopy("abc"), 2);
    arktest.assertEQ(readCopy(undefined), 0);
    arktest.assertEQ(defer("yes")(), 1);
    arktest.assertEQ(defer(undefined)(), 0);
    arktest.assertEQ(deferWithReplacement("yes")(), 2);
}
