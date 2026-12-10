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
function examine(flag: boolean, value: string | undefined): int {
    const copy: string | undefined = flag ? value : value;
    const present = value !== undefined;
    value = undefined;
    return present ? tag(copy) : 0;
}
function ordinary(value: string | undefined): int {
    const copy: string | undefined = value;
    const present = value !== undefined;
    value = undefined;
    return present ? tag(copy) : 0;
}
function replaced(flag: boolean, value: string | undefined, replacement: string | undefined): int {
    const copy: string | undefined = flag ? value : value;
    value = replacement;
    const present = value !== undefined;
    value = undefined;
    return present ? tag(copy) : 0;
}

function repeated(n: int, value: string | undefined): int {
    let copy: string | undefined = undefined;
    let present = false;
    do {
        copy = value;
        present = value !== undefined;
        value = undefined;
    } while (--n > 0);
    return present ? tag(copy) : 0;
}

function retested(n: int, value: string | undefined, replacement: string | undefined): int {
    let copy: string | undefined = value;
    let present = value !== undefined;
    for (let i = 0; i < n; ++i) {
        present = value !== undefined;
        if (i == 0) {
            copy = value;
        }
        value = replacement;
    }
    return present ? tag(copy) : 0;
}

function main(): void {
    arktest.assertEQ(ordinary("a"), 1);
    arktest.assertEQ(examine(true, "a"), 1);
    arktest.assertEQ(examine(false, "a"), 1);
    arktest.assertEQ(replaced(true, undefined, "a"), 2);
    arktest.assertEQ(replaced(false, undefined, "a"), 2);
    arktest.assertEQ(repeated(1, "a"), 1);
    arktest.assertEQ(repeated(2, "a"), 0);
    arktest.assertEQ(retested(2, undefined, "a"), 2);
}
