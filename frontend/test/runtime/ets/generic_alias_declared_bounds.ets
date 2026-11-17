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

class Cell<T extends string> {
    value: T;
    constructor(value: T) { this.value = value; }
}
type TextCell<T extends string> = Cell<T>;
type ForwardBound<T extends U, U extends string> = Cell<T>;
type DefaultCell<T extends string = string> = TextCell<T>;
function main(): void {
    let first: TextCell<string> = new Cell<string>("first");
    let second: ForwardBound<string, string> = new Cell<string>("second");
    let third: DefaultCell = new Cell<string>("third");
    arktest.assertEQ(first.value, "first");
    arktest.assertEQ(second.value, "second");
    arktest.assertEQ(third.value, "third");
}
