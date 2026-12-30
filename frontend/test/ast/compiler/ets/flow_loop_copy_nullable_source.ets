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

class Item { value: int = 1; }
function copyNullable(input: Item | undefined, limit: int): int {
    let value: Item | undefined = new Item();
    while (limit-- > 0) {
        value.value;
        value = input;
    }
    return value.value;
}

/* @@? 20:9 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@? 23:12 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

function unboundedMember<T>(input: T, limit: int): string {
    let value: T | undefined = input;
    while (limit-- > 0) { value = value; }
    if (value != null && value != undefined) {
        return value.toString();
    }
    return "nil";
}

/* @@? 33:16 Error Semantic error ESE0087: Property 'toString' does not exist on type 'NonNullable<Any>'. */
