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

function choose(a: string, b: string): string {
    return a;
}

function read(initial: string | undefined, n: int): int {
    let count = 0;
    for (let i = 0; i < n; ++i) {
        const copy = initial;
        const present = copy !== undefined;
        const label = choose(initial ?? (initial = "empty"), "other");
        if (present) {
            count += copy.length;
        }
        count += label.length;
        initial = undefined;
    }
    return count;
}

function main(): void {
    arktest.assertEQ(read("a", 2), 7);
    arktest.assertEQ(read(undefined, 2), 10);
}
