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

interface FirstOptional<T> {
    value?: T;
    callback?: (value: T) => void;
}
interface SecondOptional<T> {
    value?: T;
    callback?: (value: T) => void;
}
interface CombinedOptional<T> extends FirstOptional<T>, SecondOptional<T> {}
function readFirst(value: FirstOptional<string>): string | undefined { return value.value; }
function readSecond(value: SecondOptional<string>): string | undefined { return value.value; }
function main(): void {
    let seen = "";
    let present: CombinedOptional<string> = { value: "present", callback: value => { seen = value; } };
    arktest.assertEQ(present.value, "present");
    arktest.assertEQ(readFirst(present), "present");
    arktest.assertEQ(readSecond(present), "present");
    present.callback?.("called");
    arktest.assertEQ(seen, "called");
    let absent: CombinedOptional<string> = {};
    arktest.assertEQ(absent.value, undefined);
    arktest.assertEQ(readFirst(absent), undefined);
    arktest.assertEQ(readSecond(absent), undefined);
}
