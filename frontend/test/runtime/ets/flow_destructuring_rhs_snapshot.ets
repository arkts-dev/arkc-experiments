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

class Item {
    private value: int;
    constructor(value: int) { this.value = value; }
    read(): int { return this.value; }
}
let source: Array<Item> = [new Item(1), new Item(2)];
const replacement: Array<Item> = [new Item(3), new Item(4)];
class Sink {
    get value(): Item { return source[0]; }
    set value(value: Item) { source = replacement; }
}
function main() {
    const sink = new Sink();
    let result: Item;
    [sink.value, result] = source;
    arktest.assertEQ(result.read(), 2);
    arktest.assertEQ(source[1].read(), 4);
    checkCapture();
}

function checkCapture(): void {
    let count = 1;
    const read = () => count;
    const pair: [int] = [2];
    [count] = pair;
    arktest.assertEQ(read(), 2);
}
