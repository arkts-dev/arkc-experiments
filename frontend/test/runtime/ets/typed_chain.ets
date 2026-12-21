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

module typed_chain

let reads: int = 0;
let args: int = 0;

class Cell {
    value: int = 6;
    child: Cell | undefined;
    add(n: int): int { return this.value + n; }
}

function load(x: Cell | null | undefined): Cell | null | undefined {
    reads++;
    return x;
}

function argument(): int {
    args++;
    return 3;
}

function result(x: Cell | null | undefined): int {
    return load(x)?.add(argument()) ?? -1;
}

function nested(x: Cell | null | undefined): int {
    return load(x)?.child?.value ?? -1;
}

function notify(cb: ((n: int) => void) | undefined): void {
    cb?.(argument());
}

function eq(x: Any, y: Any): boolean { return x == y; }
function strict(x: Any, y: Any): boolean { return x === y; }
function flag(x: boolean, y: boolean): boolean { return x != y; }
function main(): void {
    const cell = new Cell();
    arktest.assertEQ(result(null), -1);
    arktest.assertEQ(result(undefined), -1);
    arktest.assertEQ(args, 0);
    arktest.assertEQ(result(cell), 9);
    arktest.assertEQ(args, 1);
    arktest.assertEQ(reads, 3);
    arktest.assertEQ(nested(cell), -1);
    cell.child = cell;
    arktest.assertEQ(nested(cell), 6);
    arktest.assertEQ(reads, 5);
    notify(undefined);
    arktest.assertEQ(args, 1);
    notify(n => { arktest.assertEQ(n, 3); });
    arktest.assertEQ(args, 2);
    arktest.assertTrue(eq(null, undefined));
    arktest.assertFalse(strict(null, undefined));
    arktest.assertTrue(eq("hello", "he" + "llo"));
    arktest.assertTrue(flag(true, false));
    arktest.assertFalse(flag(false, false));
}
