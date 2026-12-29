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


let a: [number, FixedArray<...number>, number] = [1, 2, 3];


/* @@? 17:17 Error Semantic error ESE0223: Type 'FixedArray' requires exactly one type argument. */
/* @@? 17:28 Error Syntax error ESY0138: Invalid Type. */
/* @@? 17:28 Error Syntax error ESY0228: Unexpected token, expected '>'. */
/* @@? 17:28 Error Syntax error ESY0229: Unexpected token, expected ',' or ']'. */
/* @@? 17:28 Error Syntax error ESY0227: Unexpected token '>'. */
/* @@? 17:31 Error Syntax error ESY0227: Unexpected token 'number'. */
/* @@? 17:31 Error Semantic error ESE0144: Type name 'number' used in the wrong context */
/* @@? 17:38 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 17:40 Error Syntax error ESY0227: Unexpected token 'number'. */
/* @@? 17:40 Error Semantic error ESE0144: Type name 'number' used in the wrong context */
/* @@? 17:46 Error Syntax error ESY0227: Unexpected token ']'. */