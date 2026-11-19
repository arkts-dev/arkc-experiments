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

class MethodReferenceRoot<T> {
    private value: T;
    constructor(value: T) { this.value = value; }
    read(): T { return this.value; }
}

class MethodReferenceChild extends MethodReferenceRoot<string> {
    constructor(value: string) { super(value); }
    append(value: string): string { return this.read() + value; }
}

function main(): void {
    let source = new MethodReferenceChild("bound");
    let read = source.read;
    let append = source.append;
    let other = new MethodReferenceRoot<int>(7);
    let readNumber = other.read;
    arktest.assertEQ(read(), "bound");
    arktest.assertEQ(append(" value"), "bound value");
    arktest.assertEQ(readNumber(), 7);
    arktest.assertEQ(read(), "bound");
}
