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

class Item { read(): int { return 1; } }
function read(again: boolean, value: Item | undefined): int {
    do {
        value = new Item();
        if (again) { again = false; continue; }
        again = false;
    } while (again && value.read() > 0);
    return value.read();
}
function update(): int {
    let value: Item | undefined = undefined;
    let count = 0;
    outer: for (let i = 0; i < 2; i += value.read()) {
        try { count += 1; continue outer; } finally { value = new Item(); }
    }
    return count;
}
function loopScoped(): int {
    let count = 0;
    for (let value: Item | undefined = undefined; count < 2; count += value.read()) {
        value = new Item();
        continue;
    }
    return count;
}
function main() {
    arktest.assertEQ(read(true, undefined), 1);
    arktest.assertEQ(read(false, undefined), 1);
    arktest.assertEQ(update(), 2);
    arktest.assertEQ(loopScoped(), 2);
}
