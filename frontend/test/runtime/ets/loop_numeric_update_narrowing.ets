/**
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

function sum(data: int[], offset?: int): int {
    offset = offset ?? 0;
    let result = 0;
    while (offset < data.length) {
        result += data[offset++];
    }
    while (offset > 0) {
        result += data[--offset];
    }
    return result;
}

function main(): void {
    arktest.assertEQ(sum([1, 2, 3]), 12);
    arktest.assertEQ(sum([1, 2, 3], 1), 11);
}
