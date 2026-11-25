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

function unreachableReplacement(value: Item | undefined): int {
    if (value == undefined) { return 0; }
    while (true) {
        const result = value.read();
        break;
        value = undefined;
    }
    return value.read();
}

function leavingReplacement(again: boolean, value: Item | undefined): int {
    if (value == undefined) { return 0; }
    let result = value.read();
    while (again) {
        result = value.read();
        value = undefined;
        break;
    }
    return value == undefined ? result : value.read();
}

function nestedExit(again: boolean, value: Item | undefined): int {
    if (value == undefined) { return 0; }
    let result = 0;
    outer: while (again) {
        result = value.read();
        while (true) {
            value = undefined;
            break outer;
        }
    }
    return value == undefined ? result : value.read();
}

function finalizerExit(value: Item | undefined): int {
    if (value == undefined) { return 0; }
    let result = 0;
    while (true) {
        result = value.read();
        try { continue; } finally { value = undefined; break; }
    }
    arktest.assertEQ(value, undefined);
    return result;
}

function firstDoBody(value: Item | undefined): int {
    if (value == undefined) { return 0; }
    let result = 0;
    do {
        result = value.read();
        value = undefined;
    } while (false);
    arktest.assertEQ(value, undefined);
    return result;
}

function noBody(value: Item | undefined): int {
    if (value == undefined) { return 0; }
    while (false) { value = undefined; }
    for (; false;) { value = undefined; }
    return value.read();
}

function forInitializer(again: boolean): int {
    let value: Item | undefined = undefined;
    let result = 0;
    for (value = new Item(); again;) {
        result = value.read();
        break;
        value = undefined;
    }
    return result + value.read();
}

function main() {
    arktest.assertEQ(unreachableReplacement(new Item()), 7);
    arktest.assertEQ(unreachableReplacement(undefined), 0);
    arktest.assertEQ(leavingReplacement(true, new Item()), 7);
    arktest.assertEQ(leavingReplacement(false, new Item()), 7);
    arktest.assertEQ(nestedExit(true, new Item()), 7);
    arktest.assertEQ(nestedExit(false, new Item()), 7);
    arktest.assertEQ(finalizerExit(new Item()), 7);
    arktest.assertEQ(firstDoBody(new Item()), 7);
    arktest.assertEQ(noBody(new Item()), 7);
    arktest.assertEQ(forInitializer(true), 14);
    arktest.assertEQ(forInitializer(false), 7);
}
