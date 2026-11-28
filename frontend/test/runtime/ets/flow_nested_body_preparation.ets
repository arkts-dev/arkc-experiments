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

let constructions: int = 0;
class Item {
    value: int;
    constructor(value: int) { this.value = value; constructions++; }
    read(): int { return this.value; }
}

function nestedBodies(value: Item | undefined): int {
    if (value == undefined) { return 0; }
    const before = constructions;
    let repeat = true;
    while (repeat) {
        arktest.assertEQ(value.read(), 3);
        value = ((): Item => {
            let inner: Item | undefined = new Item(4);
            let once = true;
            while (once) {
                arktest.assertEQ(inner.read(), 4);
                inner = new Item(5);
                once = false;
            }
            // The first contextual arrow result fails; the second is valid.
            const make: (() => string) | (() => Item) = () => new Item(6);
            return make();
        })();
        repeat = false;
    }
    arktest.assertEQ(constructions - before, 3);
    return value.read();
}

class Initializer {
    static total: int = 0;
    static {
        let value: Item | undefined = new Item(10);
        for (let index = 0; index < 2; index++) {
            arktest.assertTrue(value.read() >= 10);
            value = ((): Item => new Item(10 + index))();
        }
        Initializer.total = value.read();
    }
}

function main(): void {
    arktest.assertEQ(nestedBodies(new Item(3)), 6);
    arktest.assertEQ(Initializer.total, 11);
}
