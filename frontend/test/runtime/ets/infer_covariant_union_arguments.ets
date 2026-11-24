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


class Holder<out T> {
    public readonly value: T;
    constructor(value: T) { this.value = value; }
}
function get<T>(a: Holder<T>): T { return a.value; }
function read(arm: Holder<string> | Holder<int>): string | int { return get(arm); }
function main() {
    arktest.assertEQ(read(new Holder<string>("ok")) as string, "ok");
    arktest.assertEQ(read(new Holder<int>(7)) as int, 7);
}
