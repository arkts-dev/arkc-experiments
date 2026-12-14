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

// Focused test case for primitive TypeNode Clone implementations
// Tests TSNumberKeyword, TSStringKeyword, TSBooleanKeyword, TSVoidKeyword cloning

// Simple primitive type aliases that exercise Clone
type NumAlias<T = number> = T;
type StrAlias<T = string> = T;                
type BoolAlias<T = boolean> = T;
type VoidAlias<T = void> = T;

// Generic constraints using primitives
type NumericConstraint<T extends number> = T;
type StringConstraint<T extends string> = T;
type BooleanConstraint<T extends boolean> = T;

// Function types with primitive returns (exercises TSVoidKeyword)
type VoidFunction<T> = (param: T) => void;
type NumberFunction<T> = (param: T) => number;
type StringFunction<T> = (param: T) => string;
type BooleanFunction<T> = (param: T) => boolean;

// Complex types mixing primitives
type MixedType<N extends number, S extends string, B extends boolean> = {
    numField: N,
    strField: S,
    boolField: B,
    voidMethod: () => void
};

// Test instantiation to trigger ValidateGenericTypeAliasForClonedNode
let num: NumAlias<42>;
let str: StrAlias<"test">;
let bool: BoolAlias<true>;


/* @@? 37:73 Error Syntax error ESY177354: Using object literals to declare types in place is not supported. Please declare types and interfaces explicitly! */
/* @@? 38:16 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 39:16 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 40:17 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 45:19 Error Syntax error ESY0138: Invalid Type. */
/* @@? 45:19 Error Syntax error ESY0228: Unexpected token, expected '>'. */
/* @@? 45:19 Error Syntax error ESY0227: Unexpected token '>'. */
/* @@? 45:22 Error Syntax error ESY0227: Unexpected token ';'. */
/* @@? 47:21 Error Syntax error ESY0138: Invalid Type. */
/* @@? 47:21 Error Syntax error ESY0228: Unexpected token, expected '>'. */
/* @@? 47:21 Error Syntax error ESY0227: Unexpected token '>'. */
/* @@? 47:26 Error Syntax error ESY0227: Unexpected token ';'. */