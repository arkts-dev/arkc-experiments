/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

function foo<T>(this: T): T{
    return this;
}

function main() {
    let x: number = 5
    let a = x.foo
}

/* @@? 22:15 Error Semantic error ESE0087: Property 'foo' does not exist on type 'Double'. */

function fromMap(value: Map<int, string>): void {
    value.foo;
}
/* @@? 28:11 Error Semantic error ESE0087: Property 'foo' does not exist on type 'Map<Int,String>'. */
