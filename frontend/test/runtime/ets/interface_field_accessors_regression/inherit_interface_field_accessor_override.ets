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

interface IName {
    name: string
}

class Animal implements IName {
    name: string = "Animal"
}

class Dog extends Animal {
    constructor() { this.name = "Dog" }
}

function main(): void {
    let d: Dog = new Dog();
    let a: IName = d;
    arktest.assertEQ(a.name, "Dog");

    a.name = "Cat";
    arktest.assertEQ(d.name, "Cat");
    arktest.assertEQ(a.name, "Cat");
}
