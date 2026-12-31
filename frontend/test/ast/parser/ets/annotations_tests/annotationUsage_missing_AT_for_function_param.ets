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
@interface MyAnno {
    testProperty1: string
}

function foo(MyAnno({testProperty1: ""}) x: int) {
}

function foo(MyAnno({testProperty1: ""}) x: int, MyAnno({testProperty1: ""}) y: string) {
}

function foo(MyAnno({testProperty1: ""}) x: int, MyAnno({testProperty1: ""}) y: string) {
}

/* @@? 19:10 Error Semantic error ESE0017: A concrete function or method requires a body. */
/* @@? 19:20 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 19:20 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 19:20 Error Semantic error ESE0062: An object literal requires a target type. */
/* @@? 19:42 Error Syntax error ESY0227: Unexpected token 'x'. */
/* @@? 19:45 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 19:45 Error Semantic error ESE134683: 'int' names a type and cannot be used as a value. */
/* @@? 19:48 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 19:50 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 22:20 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 22:20 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 22:20 Error Semantic error ESE0062: An object literal requires a target type. */
/* @@? 22:42 Error Syntax error ESY0227: Unexpected token 'x'. */
/* @@? 22:45 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 22:45 Error Semantic error ESE134683: 'int' names a type and cannot be used as a value. */
/* @@? 22:48 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 22:50 Error Syntax error ESY0227: Unexpected token 'MyAnno'. */
/* @@? 22:50 Error Semantic error ESE0230: Expected '@' before the annotation name. */
/* @@? 22:78 Error Syntax error ESY0227: Unexpected token 'y'. */
/* @@? 22:81 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 22:81 Error Semantic error ESE134683: 'string' names a type and cannot be used as a value. */
/* @@? 22:87 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 22:89 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 25:20 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 25:20 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 25:20 Error Semantic error ESE0062: An object literal requires a target type. */
/* @@? 25:42 Error Syntax error ESY0227: Unexpected token 'x'. */
/* @@? 25:45 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 25:45 Error Semantic error ESE134683: 'int' names a type and cannot be used as a value. */
/* @@? 25:48 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 25:50 Error Syntax error ESY0227: Unexpected token 'MyAnno'. */
/* @@? 25:50 Error Semantic error ESE0230: Expected '@' before the annotation name. */
/* @@? 25:78 Error Syntax error ESY0227: Unexpected token 'y'. */
/* @@? 25:81 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 25:81 Error Semantic error ESE134683: 'string' names a type and cannot be used as a value. */
/* @@? 25:87 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 25:89 Error Syntax error ESY0227: Unexpected token '{'. */
