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

class Container<T> {
    value: T;
    constructor(value: T) { this.value = value; }
    first(other: Container<string>) {
        return other.read();
    }
    second(other: Container<string>) {
        return other.first(other);
    }
    read() { return this.value; }

    echo<U extends T>(value: U) { return value; }
}
function main(): void {
    const cell = new Container<string>("ok");
    arktest.assertEQ(cell.second(cell), "ok");
    const literal: string = cell.echo<string>("ok");
    arktest.assertEQ(literal, "ok");
}
