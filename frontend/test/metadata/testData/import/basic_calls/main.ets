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

import { Label, MyClass, Offset, render, selectLabel } from "lib"

let result: int = render();

export class MyClass2 {
    x: MyClass = new MyClass()
    y: number = 22
}

let a = new MyClass2()
let b: int = (new MyClass()).foo()
let c: string = (new MyClass()).foo("value")

let service = new MyClass();
let first: int = service.read([1]);
let second: string = service.read([2, "text"]);
let pair: [int, int] = service.collect(3, 4);
let length: int = service.empty();
let defaultValue: int = service.optional();

let label: Label = selectLabel();
let text: string = Label.valueOf("First").valueOf();
let offset: long = Offset.Start.valueOf();
let order: int = Label.values()[0].compareTo(label);

function describe(value: Label): string {
    switch (value) {
        case Label.First: return value.valueOf();
        case Label.Last: return value.name;
    }
}
