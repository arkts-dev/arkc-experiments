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

interface C extends ] {}

interface C extends A B {}

interface C extends {}

class A implements {}

class A implements I; {}

interface I implements A {}

interface I {
    override f(): void {}
// This should be the last test to show the absent of the '}'.



/* @@? 16:21 Error Syntax error ESY0122: Expected a type name. */
/* @@? 18:1 Error Semantic error ESE0369: Identifier 'C' has already been declared. */
/* @@? 18:23 Error Syntax error ESY0228: Expected ','. */
/* @@? 18:23 Error Semantic error ESE0371: Cannot find type 'B'. */
/* @@? 20:1 Error Semantic error ESE0369: Identifier 'C' has already been declared. */
/* @@? 20:21 Error Syntax error ESY0122: Expected a type name. */
/* @@? 22:20 Error Syntax error ESY0185: An 'implements' clause cannot be empty. */
/* @@? 24:7 Error Semantic error ESE0369: Identifier 'A' has already been declared. */
/* @@? 24:21 Error Syntax error ESY0227: Unexpected token ';'. */
/* @@? 26:13 Error Syntax error ESY0177: An interface cannot have an 'implements' clause. */
/* @@? 28:1 Error Semantic error ESE0369: Identifier 'I' has already been declared. */
/* @@? 29:5 Error Syntax error ESY0189: An interface member cannot use 'override'. */
/* @@? 47:1 Error Syntax error ESY0228: Expected '}'. */
