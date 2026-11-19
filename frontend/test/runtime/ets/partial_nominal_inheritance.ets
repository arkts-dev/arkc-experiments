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


interface Item<T> { value: T }
class Base<T> {}
class Derived<T> extends Base<T> implements Item<T> {
    value: T;
    constructor(value: T) { super(); this.value = value; }
}
function read(value: Partial<Item<string>>): string | undefined { return value.value; }
function main(): void {
    let value: Partial<Derived<string>> = {};
    value.value = "inherited";
    arktest.assertEQ(read(value), "inherited");
    let parent: Partial<Base<string>> = value;
    arktest.assertTrue(parent != null);
}
