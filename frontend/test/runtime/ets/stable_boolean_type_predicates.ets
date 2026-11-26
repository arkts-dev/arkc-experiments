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

class Item { value: int = 7; read(): int { return this.value; } }
function positive(value: Object): int {
    const item = value instanceof Item;
    const copied = item;
    if (copied) { return value.read(); }
    return 0;
}
function negative(value: Object): int {
    const other = !(value instanceof Item);
    if (other) { return 0; }
    return value.read();
}
function literal(value: string): int {
    const selected = value === "yes";
    if (selected) {
        const exact: "yes" = value;
        return exact.length;
    }
    return 0;
}
function readonly(value: Readonly<Object>): int {
    const item = value instanceof Item;
    if (item) { return value.value; }
    return 0;
}
function main() {
    arktest.assertEQ(positive(new Item()), 7);
    arktest.assertEQ(positive(new Object()), 0);
    arktest.assertEQ(negative(new Item()), 7);
    arktest.assertEQ(negative(new Object()), 0);
    arktest.assertEQ(literal("yes"), 3);
    arktest.assertEQ(literal("no"), 0);
    arktest.assertEQ(readonly(new Item()), 7);
    arktest.assertEQ(readonly(new Object()), 0);
}
