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

let count: int = 0;
function read(first: boolean): int {
    try {
        if (first) { return 1; }
        return 2;
    } finally {
        try { count += 1; } finally { count += 10; }
    }
}
function main() {
    arktest.assertEQ(read(true), 1);
    arktest.assertEQ(count, 11);
    arktest.assertEQ(read(false), 2);
    arktest.assertEQ(count, 22);
}
