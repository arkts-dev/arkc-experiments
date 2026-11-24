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

class InferenceHolder<out T> {
    readonly value: T;
    constructor(value: T) { this.value = value; }
}
type Choices = InferenceHolder<"value0"> | InferenceHolder<"value1"> | InferenceHolder<"value2"> | InferenceHolder<"value3"> | InferenceHolder<"value4"> | InferenceHolder<"value5"> | InferenceHolder<"value6"> | InferenceHolder<"value7"> | InferenceHolder<"value8"> | InferenceHolder<"value9"> | InferenceHolder<"value10"> | InferenceHolder<"value11"> | InferenceHolder<"value12"> | InferenceHolder<"value13"> | InferenceHolder<"value14"> | InferenceHolder<"value15">;
function inspect<T>(value: InferenceHolder<T> | T): T | undefined { return undefined; }
function read(value: Choices): string | undefined { return inspect(value); }
function main(): void {
    arktest.assertEQ(read(new InferenceHolder<"value0">("value0")), undefined);
    arktest.assertEQ(read(new InferenceHolder<"value15">("value15")), undefined);
}
