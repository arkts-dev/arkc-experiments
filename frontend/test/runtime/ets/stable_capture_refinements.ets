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

class Item { readNumber(): int { return 1; } }
function retain(f: () => int): () => int { return f; }
function stored(value: Item | undefined): int {
    const stable = value;
    if (stable == undefined) { return 0; }
    const f = (): int => stable.readNumber();
    return f();
}
function passed(value: Item | undefined): int {
    if (value == undefined) { return 0; }
    const f = retain((): int => value.readNumber());
    return f();
}
function immediate(value: Item | undefined): int {
    value = new Item();
    return (() => value.readNumber())();
}
function main(): void {
    arktest.assertEQ(stored(new Item()), 1);
    arktest.assertEQ(stored(undefined), 0);
    arktest.assertEQ(passed(new Item()), 1);
    arktest.assertEQ(passed(undefined), 0);
    arktest.assertEQ(immediate(undefined), 1);
}
