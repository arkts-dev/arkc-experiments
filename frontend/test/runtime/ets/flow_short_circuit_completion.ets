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

class Item { readNumber(): int { return 7; } }
function fail(): never { throw new Error("missing"); }
function fill(value: Item | undefined): int {
    value ?? (value = new Item());
    return value.readNumber();
}
function chosen(value: Item): int {
    value ?? fail();
    return value.readNumber();
}
function branch(value: Item | undefined): int {
    value == undefined ? fail() : value.readNumber();
    return value.readNumber();
}
function main() {
    arktest.assertEQ(fill(undefined), 7);
    arktest.assertEQ(fill(new Item()), 7);
    arktest.assertEQ(chosen(new Item()), 7);
    arktest.assertEQ(branch(new Item()), 7);
}
