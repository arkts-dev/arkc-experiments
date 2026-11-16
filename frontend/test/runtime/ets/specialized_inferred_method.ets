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

// Resolve the generic members before checking their source class body.
function read(): string {
    const value = new InferredMember<string>("first");
    const readValue: () => string = value.read;
    arktest.assertEQ(readValue(), "first");
    return value.replace("second");
}

class InferredMember<T> {
    value: T;
    constructor(value: T) { this.value = value; }
    read() { return this.value; }
    replace(value: T) { this.value = value; return this.read(); }
}

function readReference(): string {
    const value = new InferredReference();
    const readValue: () => string = value.read;
    return readValue();
}

class InferredReference {
    read() { return "reference"; }
}

function main(): void {
    arktest.assertEQ(read(), "second");
    arktest.assertEQ(readReference(), "reference");
}
