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

module typed_conditionals

type Callback = (value: int) => int;
let order = 0;

function record(digit: int, value: int): int {
    order = order * 10 + digit;
    return value;
}

function makeCallback(base: int): Callback {
    record(2, 0);
    return (value: int): int => record(5, base + value);
}

function withDefaults(base: int = record(1, 3), callback: Callback = makeCallback(base),
                      tail: int = record(3, base)): Callback {
    record(4, tail);
    return callback;
}

function makeText(): string {
    record(7, 0);
    return "default";
}

function textOrNull(value: string | null = makeText()): string | null {
    return value;
}

function flagWithEffect(digit: int, flag: boolean): boolean {
    record(digit, 0);
    return flag;
}

function choose(flag: boolean, value: int): int {
    return flagWithEffect(1, flag) ? record(2, value) : record(3, value);
}

function useBooleanDefault(flag: Boolean = flagWithEffect(7, true)): boolean {
    return flag ? true : false;
}

function chooseValue(flag: boolean, value: int, text: string): int | string {
    return flag ? value : text;
}

function whenUndefined(value: string | null | undefined): int {
    return undefined === value ? record(4, 10) : record(5, 20);
}

function stop(value: int): never {
    record(6, value);
    throw new Error("unselected value");
}

function chooseOrThrow(flag: boolean, value: int): int {
    return flag ? record(5, value) : stop(value);
}

function orElse<T>(value: T | undefined, fallback: T): T {
    return value === undefined ? fallback : value;
}

function selectArray(flag: boolean, a: ValueArray<int>, b: ValueArray<int>): ValueArray<int> {
    return flag ? a : b;
}

function main(): void {
    arktest.assertEQ(orElse<string>("present", "missing"), "present");
    arktest.assertEQ(orElse<string>(undefined, "missing"), "missing");
    arktest.assertEQ(selectArray(false, [1], [2])[0], 2);
    let callback = withDefaults();
    arktest.assertEQ(order, 1234);
    arktest.assertEQ(callback(7), 10);
    arktest.assertEQ(order, 12345);

    order = 0;
    let given = (value: int): int => record(6, value + 40);
    callback = withDefaults(record(8, 10), given);
    arktest.assertEQ(order, 834);
    arktest.assertEQ(callback(7), 47);
    arktest.assertEQ(order, 8346);

    order = 0;
    callback = withDefaults(record(8, 10), undefined, record(9, 7));
    arktest.assertEQ(order, 8924);
    arktest.assertEQ(callback(7), 17);
    arktest.assertEQ(order, 89245);

    order = 0;
    arktest.assertEQ(textOrNull(null), null);
    arktest.assertEQ(order, 0);
    arktest.assertEQ(textOrNull(), "default");
    arktest.assertEQ(order, 7);

    order = 0;
    arktest.assertEQ(choose(true, 11), 11);
    arktest.assertEQ(choose(false, 12), 12);
    arktest.assertEQ(order, 1213);

    order = 0;
    arktest.assertFalse(useBooleanDefault(false));
    arktest.assertEQ(order, 0);
    arktest.assertTrue(useBooleanDefault());
    arktest.assertEQ(order, 7);
    arktest.assertEQ(chooseValue(true, 5, "two"), 5);
    arktest.assertEQ(chooseValue(false, 5, "two"), "two");

    order = 0;
    arktest.assertEQ(whenUndefined(undefined), 10);
    arktest.assertEQ(whenUndefined(null), 20);
    arktest.assertEQ(order, 45);

    order = 0;
    arktest.assertEQ(chooseOrThrow(true, 19), 19);
    arktest.expectThrow(() => { chooseOrThrow(false, 19); }, error => error.message == "unselected value");
    arktest.assertEQ(order, 56);
}
