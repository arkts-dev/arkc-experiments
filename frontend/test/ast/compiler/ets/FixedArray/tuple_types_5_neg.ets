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
    let a: [number, FixedArray<...number>] = [1];
}


/* @@? 18:21 Error Semantic error ESE0223: Type 'FixedArray' requires exactly one type argument. */
/* @@? 18:32 Error Syntax error ESY0138: Invalid Type. */
/* @@? 18:32 Error Syntax error ESY0228: Unexpected token, expected '>'. */
/* @@? 18:32 Error Syntax error ESY0229: Unexpected token, expected ',' or ']'. */
/* @@? 18:32 Error Syntax error ESY0227: Unexpected token '>'. */
/* @@? 18:35 Error Syntax error ESY0227: Unexpected token 'number'. */
/* @@? 18:35 Error Semantic error ESE0144: Type name 'number' used in the wrong context */
/* @@? 18:35 Error Semantic error ESE0025: Invalid left-hand side of assignment expression */
/* @@? 18:42 Error Syntax error ESY0227: Unexpected token ']'. */
/* @@? 18:44 Error Syntax error ESY0072: Invalid left-hand side in assignment expression. */
