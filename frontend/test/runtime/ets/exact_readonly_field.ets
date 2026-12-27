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

interface Label<T> { readonly name?: T }
class Storage<T> {
    readonly name: T
    constructor(value: T) { this.name = value }
}
class Absent extends Storage<string | undefined> implements Label<string> {
    constructor() { super(undefined) }
}

class Base {}
class Derived extends Base {}
interface View { readonly item: Base }
class Getter implements View {
    get item(): Derived { return new Derived() }
}

function read(view: View): Base { return view.item }

function main(): void {
    let absent: Label<string> = new Absent()
    let view: View = new Getter()
    arktest.assertEQ(absent.name, undefined)
    arktest.assertTrue(read(view) instanceof Derived)
}
