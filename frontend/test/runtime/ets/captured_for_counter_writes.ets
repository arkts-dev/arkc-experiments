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

function main(): void {
    const reads: (() => int)[] = [];
    const writes: (() => int)[] = [];
    for (let i = 0; i < 2; i++) {
        reads.push(() => i);
        writes.push(() => ++i);
    }

    arktest.assertEQ(writes[0](), 1);
    arktest.assertEQ(reads[0](), 1);
    arktest.assertEQ(writes[0](), 2);
    arktest.assertEQ(reads[1](), 1);
    arktest.assertEQ(writes[1](), 2);
    arktest.assertEQ(reads[1](), 2);
}
