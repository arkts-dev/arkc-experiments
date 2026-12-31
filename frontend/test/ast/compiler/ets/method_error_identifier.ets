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

void function () { };

class BindFuncExpr {
    let callback1 = function () { }
    callback1 = callback1 || function () { }
}


/* @@? 16:1 Error Semantic error ESE134683: 'void' names a type and cannot be used as a value. */
/* @@? 16:6 Error Syntax error ESY0227: Unexpected token 'function'. */
/* @@? 16:15 Error Syntax error ESY0112: Expected an identifier. */
/* @@? 19:5 Error Syntax error ESY0227: Unexpected token 'let'. */
/* @@? 19:21 Error Syntax error ESY0320: ArkTS does not support function expressions. Use an arrow function. */
/* @@? 20:5 Error Semantic error ESE0351: The name 'callback1' is already declared in this scope. */
/* @@? 20:17 Error Semantic error ESE0143: Cannot resolve name 'callback1'. */
/* @@? 20:30 Error Syntax error ESY0320: ArkTS does not support function expressions. Use an arrow function. */
