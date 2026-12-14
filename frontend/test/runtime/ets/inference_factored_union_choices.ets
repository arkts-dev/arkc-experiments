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
type Choices = InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string> | InferenceHolder<string>;
function inspect<T>(value: InferenceHolder<T> | T): T | undefined { return undefined; }
function read(value: Choices): string | undefined { return inspect(value); }
function main(): void {
    arktest.assertEQ(read(new InferenceHolder<string>("value0")), undefined);
    arktest.assertEQ(read(new InferenceHolder<string>("value15")), undefined);
}
