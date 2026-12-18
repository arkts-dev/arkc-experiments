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

module array_spread_length

class Values extends Array<int> {
    reads: int = 0;

    override get length(): int {
        this.reads++;
        return super.length;
    }
}

function copy(xs: Array<int>): Array<int> {
    return [...xs];
}

function main() {
    const xs = new Values();
    arktest.assertEQ(copy(xs).length, 0);
    // Allocation and the first loop test can each read length once.
    arktest.assertTrue(xs.reads <= 2);
}
