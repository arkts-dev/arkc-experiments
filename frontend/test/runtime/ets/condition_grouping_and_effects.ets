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

function grouped(x: string | null, y: string | null): int {
    if (!(x !== null && y !== null)) { return -1; }
    return x.length + y.length;
}
function neitherNil(x: string | null | undefined): int {
    if (!(x === null || x === undefined)) { return x.length; }
    return -1;
}
function ternaryWrite(flag: boolean): int {
    let x: string | null = "before";
    let ignored = flag ? (x = null) : (x = "after");
    if (x === null) { return 0; }
    return x.length;
}
function coalesceWrite(input: string | null): int {
    let x: string | null = null;
    let ignored = input ?? (x = "set");
    if (x === null) { return 0; }
    return x.length;
}
function destructuringReadsOldValue(): void {
    let x: string | null = null;
    [x, x] = ["new", x];
    arktest.assertEQ(x, null);
    [x] = ["new"];
    arktest.assertEQ(x.length, 3);
}
function strictNumericRead<T extends int | null | undefined>(value: T): long {
    if (value !== null && value !== undefined) { return value; }
    return 0;
}
function stop(): never { throw new Error(); }
function neverLogical(): never { return stop() && 42; }
function whileExit(read: () => string): int {
    let x: string | null = null;
    while (x === null) { x = read(); }
    return x.length;
}
function forExit(read: () => string): int {
    let x: string | null = null;
    for (; x === null; ) { x = read(); }
    return x.length;
}
function breakSkipsFalseTest(): int {
    let x: string | null = null;
    while (x === null) { break; }
    return x === null ? -1 : x.length;
}
function main(): void {
    arktest.assertEQ(whileExit((): string => "next"), 4);
    arktest.assertEQ(forExit((): string => "next"), 4);
    arktest.assertEQ(breakSkipsFalseTest(), -1);
    arktest.assertEQ(strictNumericRead<int | null | undefined>(7), 7 as long);
    arktest.assertEQ(strictNumericRead<int | null | undefined>(null), 0 as long);
    arktest.assertEQ(grouped("", "xx"), 2);
    arktest.assertEQ(grouped(null, "xx"), -1);
    arktest.assertEQ(grouped("xx", null), -1);
    arktest.assertEQ(neitherNil(""), 0);
    arktest.assertEQ(neitherNil("abc"), 3);
    arktest.assertEQ(neitherNil(null), -1);
    arktest.assertEQ(neitherNil(undefined), -1);
    arktest.assertEQ(ternaryWrite(true), 0);
    arktest.assertEQ(ternaryWrite(false), 5);
    arktest.assertEQ(coalesceWrite("keep"), 0);
    arktest.assertEQ(coalesceWrite(null), 3);
    destructuringReadsOldValue();
}
