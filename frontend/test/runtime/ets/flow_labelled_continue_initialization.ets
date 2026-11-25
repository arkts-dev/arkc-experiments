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
function read(skip: boolean): int {
    let result: Item;
    done: do {
        if (skip) { result = new Item(3); continue done; }
        result = new Item(5);
    } while (false);
    return result.read();
}
function onlyContinue(): int {
    let result: Item;
    done: do { result = new Item(7); continue done; } while (false);
    return result.read();
}
function finalizer(): int {
    let result: Item;
    done: do {
        try { continue done; } finally { result = new Item(11); }
    } while (false);
    return result.read();
}
function overriddenLabel(): never {
    done: do {
        try { continue done; } finally { throw new Error("label"); }
    } while (false);
}
function overriddenUnlabelled(): never {
    do {
        try { continue; } finally { throw new Error("unlabelled"); }
    } while (false);
}
class Holder {
    item: Item;
    constructor(skip: boolean) {
        done: do {
            if (skip) { this.item = new Item(13); continue done; }
            this.item = new Item(17);
        } while (false);
    }
}
function separateLabelName(): int {
    let repeat = 3;
    let count = 0;
    repeat: do {
        count++;
        if (count < repeat) { continue repeat; }
        break repeat;
    } while (true);
    return count + repeat;
}
interface Runner { run(): int; }
function copiedLoop(): int {
    const runner: Runner = {
        run: (): int => {
            const values: Array<int> = [2, 3, 5];
            let total = 0;
            repeat: for (let value of values) {
                total += value;
                continue repeat;
            }
            return total;
        }
    };
    return runner.run();
}
function evaluate(f: () => int): int { return f(); }
function trailingLoop(): int {
    const result = evaluate() {
        for (let i = 0; i < 5; i++) { break; }
        let x = 0;
        while (x < 5) { x++; continue; }
        repeat: do {
            x--;
            continue repeat;
        } while (x > 0);
        // The continue reaches the test; its false edge reaches this switch.
        switch (x) { case 0: break; }
        return 19;
    };
    return result;
}
function main() {
    arktest.assertEQ(trailingLoop(), 19);
    arktest.assertEQ(copiedLoop(), 10);
    arktest.assertEQ(separateLabelName(), 6);
    arktest.assertEQ(read(true), 3);
    arktest.assertEQ(read(false), 5);
    arktest.assertEQ(onlyContinue(), 7);
    arktest.assertEQ(finalizer(), 11);
    arktest.assertEQ(new Holder(true).item.read(), 13);
    arktest.assertEQ(new Holder(false).item.read(), 17);
    let caught = 0;
    try { overriddenLabel(); } catch (error) { caught++; }
    try { overriddenUnlabelled(); } catch (error) { caught++; }
    arktest.assertEQ(caught, 2);
}
