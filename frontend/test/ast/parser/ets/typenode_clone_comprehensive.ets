/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

// Comprehensive test case for TypeNode::Clone() implementations
// This test covers all TypeNode subclasses that were missing Clone implementations
// and caused assertion failures in ValidateGenericTypeAliasForClonedNode

// Test 1: TSTypeLiteral Clone
type ObjectType = { n: number, s: string, b: boolean };

// Test 2: References to the standard number, string and boolean types
type NumType = number;
type StrType = string;
type BoolType = boolean;

// Test 3: A reference to void in a function type
type VoidFunc = () => void;

// Test 4: Named type in an alias constraint
type Field = string;

// Test 5: TSIndexedAccessType Clone
type IndexedType<K extends Field> = ObjectType[K];

// Test 6: TSTupleType Clone
type TupleType = [a: number, b: string];

// Test 7: TSMappedType Clone
type MappedType = { [K in Field]: string };

// Test 8: TSFunctionType Clone
type FuncType<K extends Field> = (v: ObjectType[K]) => void;

// Test 9: TSLiteralType Clone (string literals)
type LiteralType<K extends string> = K;

// Test 10: TSUnionType Clone
type UnionType = string | number | boolean;

// Test 11: BrokenTypeNode Clone (created for invalid syntax)
// This will create BrokenTypeNode instances that need proper cloning
type InvalidType<K extends InvalidMap> = K;

// Test 12: Complex nested type with multiple Clone implementations
type ComplexType<K extends Field = Field> = {
    kind: K,
    value: ObjectType[K],
    handler: (v: ObjectType[K]) => void,
    tuple: [K, ObjectType[K]],
    mapped: { [P in K]: ObjectType[P] }
};

// Test instantiation to trigger ValidateGenericTypeAliasForClonedNode
let test1: ComplexType<string>;
let test2: ComplexType<string>;
let test3: ComplexType<string>;

/* @@? 21:19 Error Syntax error ESY177354: ArkTS does not support inline object types. Declare a class or interface. */
/* @@? 21:30 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 21:41 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 35:47 Error Syntax error ESY49888: ArkTS does not support indexed access types. */
/* @@? 38:19 Error Semantic error ESE0371: Cannot find type 'a'. */
/* @@? 38:20 Error Syntax error ESY0227: Unexpected token ':'. */
/* @@? 38:20 Error Syntax error ESY0229: Expected ',' or ']'. */
/* @@? 38:22 Error Syntax error ESY0227: Unexpected token 'number'. */
/* @@? 38:22 Error Semantic error ESE134683: 'number' names a type and cannot be used as a value. */
/* @@? 38:28 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 38:30 Error Syntax error ESY0227: Unexpected token 'b'. */
/* @@? 38:33 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 38:33 Error Semantic error ESE134683: 'string' names a type and cannot be used as a value. */
/* @@? 38:39 Error Syntax error ESY0227: Unexpected token ']'. */
/* @@? 41:19 Error Syntax error ESY177354: ArkTS does not support inline object types. Declare a class or interface. */
/* @@? 41:21 Error Syntax error ESY97170: ArkTS does not support computed member names. */
/* @@? 44:48 Error Syntax error ESY49888: ArkTS does not support indexed access types. */
/* @@? 54:28 Error Semantic error ESE0371: Cannot find type 'InvalidMap'. */
/* @@? 57:45 Error Syntax error ESY177354: ArkTS does not support inline object types. Declare a class or interface. */
/* @@? 58:12 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 59:22 Error Syntax error ESY49888: ArkTS does not support indexed access types. */
/* @@? 59:25 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 60:28 Error Syntax error ESY49888: ArkTS does not support indexed access types. */
/* @@? 60:40 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 61:26 Error Syntax error ESY49888: ArkTS does not support indexed access types. */
/* @@? 61:30 Error Syntax error ESY0227: Unexpected token ','. */
/* @@? 62:13 Error Syntax error ESY177354: ArkTS does not support inline object types. Declare a class or interface. */
/* @@? 62:15 Error Syntax error ESY97170: ArkTS does not support computed member names. */
