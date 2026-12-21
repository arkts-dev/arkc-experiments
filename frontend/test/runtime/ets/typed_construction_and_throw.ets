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

module typed_construction_and_throw

let order = 0;
function mark(digit: int, value: int): int {
    order = order * 10 + digit;
    return value;
}

class Payload<T> {
    readonly value: T;
    constructor(value: T) { this.value = value; }
}

class RecordValue {
    readonly value: int;
    constructor(a: int, b: int = mark(3, 7)) {
        mark(4, 0);
        this.value = a * 10 + b;
    }
    constructor(text: string) { this.value = text.length; }
}

class Five {
    readonly value: int;
    constructor(a: int, b: int, c: int, d: int, e: int) { this.value = a + b + c + d + e; }
}

function box<T>(value: T): Payload<T> { return new Payload<T>(value); }
function omitted(value: int): RecordValue { return new RecordValue(mark(1, value)); }
function supplied(value: int): RecordValue { return new RecordValue(mark(1, value), mark(2, 8)); }
function explicitUndefined(value: int): RecordValue { return new RecordValue(mark(1, value), undefined); }
function overloaded(text: string): RecordValue { return new RecordValue(text); }
function range(): Five { return new Five(mark(1, 1), mark(2, 2), mark(3, 3), mark(4, 4), mark(5, 5)); }

function message(text: string): string { mark(6, 0); return text; }
function guarded(fail: boolean, text: string): int {
    if (fail) { throw new RangeError(message(text)); }
    return mark(7, 42);
}

function failDuringArgument(): never { throw new RangeError(message("argument")); }
function throwNever(): never { throw failDuringArgument(); }

function main(): void {
    arktest.assertEQ(box<string>("payload").value, "payload");
    arktest.assertEQ(overloaded("test").value, 4);
    arktest.assertEQ(omitted(2).value, 27);
    arktest.assertEQ(order, 134);
    order = 0;
    arktest.assertEQ(supplied(2).value, 28);
    arktest.assertEQ(order, 124);
    order = 0;
    arktest.assertEQ(explicitUndefined(2).value, 27);
    arktest.assertEQ(order, 134);
    order = 0;
    arktest.assertEQ(range().value, 15);
    arktest.assertEQ(order, 12345);

    order = 0;
    arktest.assertEQ(guarded(false, "stop"), 42);
    arktest.expectThrow(() => { guarded(true, "stop"); }, (e) => e instanceof RangeError && e.message == "stop");
    arktest.expectThrow(() => { throwNever(); }, (e) => e instanceof RangeError && e.message == "argument");
    arktest.assertEQ(order, 766);
}
