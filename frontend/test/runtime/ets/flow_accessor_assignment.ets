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

let stored: int = 0;
get total(): int { return stored; }
set total(value: int) { stored = value + 10; }

function main(): void {
    // The loop graph must not treat the accessor's method group as storage.
    for (let index = 0; index < 3; index++) {
        total = index;
    }
    arktest.assertEQ(total, 12);
}
