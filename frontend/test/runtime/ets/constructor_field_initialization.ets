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

class Base {
    x: int = 7
}

class Derived extends Base {
    x: int
    readonly value: int = 1

    constructor() { this(2) }

    constructor(n: int) {
        this.x = n
        this.value = n
        this.value = n + 1
    }
}

class ViaHelper {
    text: string
    static shared: string

    constructor() { this.init() }
    private init(): void { this.text = "instance" }
    static { ViaHelper.initShared() }
    static initShared(): void { ViaHelper.shared = "static" }
}

class Defaults {
    static x: int
    static y: int
    static {
        Defaults.x = Defaults.y + 1
        Defaults.y = Defaults.x + 1
    }
}

function main(): void {
    arktest.assertEQ(Defaults.x, 1)
    arktest.assertEQ(Defaults.y, 2)
    let derived = new Derived()
    let base: Base = derived
    arktest.assertEQ(base.x, 2)
    arktest.assertEQ(derived.value, 3)
    arktest.assertEQ(new ViaHelper().text, "instance")
    arktest.assertEQ(ViaHelper.shared, "static")
}
