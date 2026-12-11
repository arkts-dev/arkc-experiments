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

class Reading { value: double = 0; }

function store(row: Reading, input: int): Object {
    const result: Object = (row.value = input);
    return result;
}

function main(): void {
    const row = new Reading();
    const result = store(row, 7);
    arktest.assertTrue(result instanceof double);
    arktest.assertEQ(result, row.value);
    arktest.assertEQ(row.value, 7.0);
}
