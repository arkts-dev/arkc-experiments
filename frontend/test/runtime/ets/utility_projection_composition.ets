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


class Cell<T> { value: T | null | undefined = undefined; }
type Filled<T> = Required<Cell<T>>;
function read(value: Filled<string>): string { return value.value; }
function readOptional(value: Partial<Required<Cell<string>>>): string | undefined { return value.value; }
function main(): void {
    let filled: Filled<string> = { value: "checked" };
    arktest.assertEQ(read(filled), "checked");
    let optional: Partial<Required<Cell<string>>> = {};
    arktest.assertEQ(readOptional(optional), undefined);
    let nested: Partial<Partial<Cell<string>>> = { value: null };
    let readonlyA: Readonly<Partial<Cell<string>>> = nested;
    let readonlyB: Partial<Readonly<Cell<string>>> = readonlyA;
    arktest.assertEQ(readonlyB.value, null);
}
