/**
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

class Base<T> {
    x: T
    constructor(value: T) { this.x = value }
}
class Middle<T> extends Base<T> {
    constructor(value: T) { super(value) }
}
class Derived extends Middle<int> {
    constructor() {
        super(1)
        this.x = 2
    }
}

function main(): void {
    let derived = new Derived()
    let base: Base<int> = derived
    arktest.assertEQ(base.x, 2)
    base.x = 3
    arktest.assertEQ(derived.x, 3)
}
