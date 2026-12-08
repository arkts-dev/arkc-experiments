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

class Item { read(): int { return 7; } }
function pair(value: Item): [Item, Item] { return [value, value]; }
class Cell {
    value: int = 0;
    values(): [int] { return [1]; }
}

function elements(): [Cell, int] { return [new Cell(), 1]; }
function cell(): [Cell] { return [new Cell()]; }

function targetAfterInitializer(): int {
    let target: Cell | undefined = undefined;
    [target.value] = (target = new Cell()).values();
    return target.value;
}

function targetAfterStore(): int {
    let target: Cell | undefined = undefined;
    [target, target.value] = elements();
    return target.value;
}

function readAfterJoin(flag: boolean): int {
    let target: Cell | undefined = undefined;
    if (flag) {
        [target] = cell();
    } else {
        target = new Cell();
    }
    return target.value;
}

function main() {
    arktest.assertEQ(targetAfterInitializer(), 1);
    arktest.assertEQ(targetAfterStore(), 1);
    arktest.assertEQ(readAfterJoin(true), 0);
    arktest.assertEQ(readAfterJoin(false), 0);
    const value = new Item();
    let first: Item, second: Item;
    [first, second] = pair(value);
    arktest.assertEQ(first.read(), 7);
    arktest.assertEQ(second.read(), 7);
    let [third, fourth] = pair(value);
    arktest.assertEQ(third.read(), 7);
    arktest.assertEQ(fourth.read(), 7);
}
