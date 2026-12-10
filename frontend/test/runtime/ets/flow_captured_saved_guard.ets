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

function main(): void {
    arktest.assertEQ(defer("yes")(), 1);
    arktest.assertEQ(defer(undefined)(), 0);
    arktest.assertEQ(deferWithReplacement("yes")(), 2);
}
