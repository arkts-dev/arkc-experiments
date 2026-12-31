/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

// Negative test cases for readonly union types - these should fail compilation

// Error: readonly on a non-applicable primitive type in a union
function test_negative_1(param: readonly number | string): void {
}

// Error: readonly on a non-applicable object type in a union
class MyObject {}
function test_negative_2(param: readonly MyObject | string): void {
}

// Error: readonly on a non-applicable type, even if another member is applicable
function test_negative_5(param: readonly boolean | string[]): void {
}

// Error: readonly on void type
function test_negative_6(param: readonly void | number): void {
}

// Error: readonly on function type
function test_negative_7(param: readonly (() => void) | string): void {
}

function main(): void {
    // Keep checking call arity even when a parameter type is invalid.
    test_negative_1(42, "test");
    test_negative_2(new MyObject(), "test");
    test_negative_5(true, ["test"]);
    test_negative_6(undefined, 42);
    test_negative_7(() => {}, "test");
}

/* @@? 19:33 Error Semantic error ESE936924: Cannot apply 'readonly' to 'Double'. Expected a resizable array or tuple type. */
/* @@? 24:33 Error Semantic error ESE936924: Cannot apply 'readonly' to 'MyObject'. Expected a resizable array or tuple type. */
/* @@? 28:33 Error Semantic error ESE936924: Cannot apply 'readonly' to 'Boolean'. Expected a resizable array or tuple type. */
/* @@? 32:33 Error Semantic error ESE936924: Cannot apply 'readonly' to 'undefined'. Expected a resizable array or tuple type. */
/* @@? 36:55 Error Syntax error ESY0141: The 'readonly' type modifier requires a resizable array or tuple type. */
/* @@? 41:5 Error Semantic error ESE0124: Expected 1 argument, got 2. */
/* @@? 42:5 Error Semantic error ESE0124: Expected 1 argument, got 2. */
/* @@? 43:5 Error Semantic error ESE0124: Expected 1 argument, got 2. */
/* @@? 44:5 Error Semantic error ESE0124: Expected 1 argument, got 2. */
/* @@? 45:5 Error Semantic error ESE0124: Expected 1 argument, got 2. */
