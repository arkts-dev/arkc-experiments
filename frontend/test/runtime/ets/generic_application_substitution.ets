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

class SubstitutionPair<A, B> {
    first: A;
    second: B;
    constructor(first: A, second: B) { this.first = first; this.second = second; }
    readFirst(): A { return this.first; }
    readSecond(): B { return this.second; }
}
class SubstitutionChild<T> extends SubstitutionPair<string, T> {
    constructor(value: T) { super("child", value); }
}
function constructPair<T>(value: T): SubstitutionPair<string, T> {
    return new SubstitutionChild<T>(value);
}
function readReadonly(value: Readonly<SubstitutionPair<string, int>>): int { return value.second; }
function main(): void {
    let numeric = constructPair<int>(17);
    let textual = constructPair<string>("text");
    arktest.assertEQ(numeric.first, "child");
    arktest.assertEQ(numeric.readSecond(), 17);
    arktest.assertEQ(textual.readFirst(), "child");
    arktest.assertEQ(textual.second, "text");
    arktest.assertEQ(readReadonly(numeric), 17);
    let optional: Partial<SubstitutionPair<string, int>> = {second: 23};
    arktest.assertEQ(optional.second, 23);
    arktest.assertEQ(optional.first, undefined);
}
