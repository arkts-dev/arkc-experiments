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

interface ArrayEntry<T> { value: Array<T>; role: int }
interface TextEntry<T> { value: T; role: string }

type Entry<T> = ArrayEntry<T> | TextEntry<T>;

function read<T>(entry: Entry<T>, sample: T): T {
    return sample;
}

function conditional(flag: boolean): string {
    let selected: string = "";
    const result = read(
        flag ? {value: "ok", role: (selected = "first")} : {value: "ok", role: (selected = "second")},
        "ok");
    arktest.assertEQ(result, "ok");
    return selected;
}

function main(): void {
    arktest.assertEQ(read({value: "ok", role: "implicit"}, "ok"), "ok");
    arktest.assertEQ(read<string>({value: "ok", role: "explicit"}, "ok"), "ok");
    arktest.assertEQ(conditional(true), "first");
    arktest.assertEQ(conditional(false), "second");
}
