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

module typed_generic_literal_methods

interface Select<T> {
    first<A>(tag: T, values: A[]): A
    last<B>(...values: B[]): B
}

function main() {
    const selector: Select<string> = {
        first<U>(tag: string, values: U[]): U {
            arktest.assertEQ(tag, "head");
            return values[0];
        },
        last<U>(...values: U[]): U {
            return values[values.length - 1];
        }
    };
    arktest.assertEQ(selector.first<int>("head", [42, 0]), 42);
    arktest.assertEQ(selector.last<string>("a", "b"), "b");
}
