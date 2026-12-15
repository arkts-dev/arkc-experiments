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

function inspect(x: Any): int {
    if (typeof x === "object") {
        const obj: Object | null = x;
        if (obj === null) { return 1; }
        return 2;
    }
    if (typeof x === "function") { return 3; }
    return 4;
}

enum E { V = 0 }

function main() {
    arktest.assertEQ(inspect(null), 1);
    arktest.assertEQ(inspect(new Object()), 2);
    arktest.assertEQ(inspect(E.V), 2);
    arktest.assertEQ(inspect(() => 1), 3);
    arktest.assertEQ(inspect(undefined), 4);
    arktest.assertEQ(inspect(0), 4);
}
