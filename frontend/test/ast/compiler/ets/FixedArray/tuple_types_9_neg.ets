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


function main(): void {
    let a: [number, string, FixedArray<...Int>] = [2, "a", 3];
}


/* @@? 18:29 Error Semantic error ESE0223: Type 'FixedArray' requires exactly one type argument. */
/* @@? 18:40 Error Syntax error ESY0138: Invalid Type. */
/* @@? 18:40 Error Syntax error ESY0228: Unexpected token, expected '>'. */
/* @@? 18:40 Error Syntax error ESY0229: Unexpected token, expected ',' or ']'. */
/* @@? 18:40 Error Syntax error ESY0227: Unexpected token '>'. */
/* @@? 18:43 Error Syntax error ESY0227: Unexpected token 'Int'. */
/* @@? 18:43 Error Semantic error ESE395839: Class cannot be used as an object. */
/* @@? 18:43 Error Semantic error ESE0025: Invalid left-hand side of assignment expression */
/* @@? 18:47 Error Syntax error ESY0227: Unexpected token ']'. */
/* @@? 18:49 Error Syntax error ESY0072: Invalid left-hand side in assignment expression. */
