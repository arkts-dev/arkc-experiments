/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

@Retention("SOURCE")
@interface MyAnno {
    testProperty1: string
    testProperty2: number
}

@MyAnno({testProperty1: "Bob", testProperty2: 1})
@MyAnno({testProperty1: "Jim", testProperty2: 0})
type t1 = int

function main() : void {
    @MyAnno({testProperty1: "Bob", testProperty2: 1})
    @MyAnno({testProperty1: "Jim", testProperty2: 0})
    type t2<T> = Array<T>
}


/* @@? 23:2 Error Semantic error ESE0041: Annotation 'MyAnno' is already present here. */
/* @@? 29:5 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@? 29:5 Error Syntax error ESY0028: This declaration cannot have annotations. */
