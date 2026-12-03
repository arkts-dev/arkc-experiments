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

function count<T extends FixedArray<string | undefined> | string>(values: T): int {
    let copy = values;
    let result = 0;
    for (let i = 0; i < copy.length; ++i) {
        let value: string;
        if (copy instanceof FixedArray<string | undefined>) { value = copy[i]!; }
        else { value = copy[i]; }
        result += value.length;
    }
    return result;
}
function main(): void {
    const values = new FixedArray<string | undefined>(1);
    values[0] = "a";
    arktest.assertEQ(count<FixedArray<string | undefined>>(values), 1);
    arktest.assertEQ(count<string>("bc"), 2);
}
