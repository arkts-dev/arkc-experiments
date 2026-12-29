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

class CallableInference {
    private static $_invoke(value: string) { return value; }
    public static $_invoke() { return CallableInference("inferred"); }
}

class ReceiverInference {
    value: int = 0;
    constructor() { this.identity().value = 42; }
}

function identity(this: ReceiverInference) { return this; }

class InferredBase {
    value: string = "base";
    read() { return this.value; }
}

class InferredDerived extends InferredBase {
    constructor() { this.value = "derived"; }
    read() { return this.value; }
}

function main(): void {
    arktest.assertEQ(CallableInference(), "inferred");
    arktest.assertEQ(new ReceiverInference().value, 42);
    let instance: InferredBase = new InferredDerived();
    arktest.assertEQ(instance.read(), "derived");
}
