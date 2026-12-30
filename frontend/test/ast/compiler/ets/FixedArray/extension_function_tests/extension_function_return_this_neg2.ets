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

class A {}
class B {}

function f1(this : B): FixedArray<this> {
    return this;
}


/* @@? 19:35 Error Syntax error ESY0044: The 'this' type is not allowed here. */
/* @@? 19:35 Error Semantic error ESE0283: An array element cannot have type 'this'. */
/* @@? 20:12 Error Semantic error ESE0091: Cannot return a value of type 'B' where 'FixedArray<extension_function_return_this_neg2>' is required. */