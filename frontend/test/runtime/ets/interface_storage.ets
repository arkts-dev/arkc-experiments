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

module interface_storage
interface Base<T> {
    readonly label: T;
    value: T;
}
interface Left<T> extends Base<T> {}
interface Right<T> extends Base<T> {}
interface Item extends Left<string>, Right<string> {
    count: int;
}

function update(item: Base<string>): void {
    item.value = item.label;
}

function main(): void {
    const item: Item = { label: "new", count: 8, value: "old" };
    arktest.assertEQ(item.value, "old");
    update(item);
    arktest.assertEQ(item.value, "new");
    item.count++;
    arktest.assertEQ(item.count, 9);
}
