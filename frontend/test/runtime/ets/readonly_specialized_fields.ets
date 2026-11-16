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

class ReadonlySpecializedFields<T> {
    first: T;
    second: T;
    constructor(first: T, second: T) { this.first = first; this.second = second; }
}
function join(value: Readonly<ReadonlySpecializedFields<string>>): string {
    return value.first + value.second;
}
function main(): void {
    const value = new ReadonlySpecializedFields<string>("one", "two");
    arktest.assertEQ(join(value), "onetwo");
    value.first = "three";
    arktest.assertEQ(join(value), "threetwo");
}
