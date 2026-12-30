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

@Target([AnnotationTargets.INTERFACE_PROPERTY])
@Retention("SOURCE")
@interface anno{ }

// ============================================================================
// Top-Level Declarations
// ============================================================================

// NAMESPACE
@anno
namespace TestNamespace {
    @anno
    let namespaceVar: number = 1;
}

// VARIABLE
@anno
let topLevelVar: number = 1;

// TYPE_ALIAS
@anno
type TypeAlias = number;

// ENUMERATION
@anno
enum TestEnum {
    A = 1,
    B = 2
}

// FUNCTION
@anno
function testFunction(): void { }

// FUNCTION_WITH_RECEIVER (extension function)
class ReceiverClass {
    value: number = 1;
}

@anno
function testExtension(this: ReceiverClass): void { }

// CLASS
@anno
class TestClass {
    // CLASS_FIELD
    @anno
    classField: number = 1;

    // CLASS_METHOD
    @anno
    classMethod(): void { }

    // CLASS_GETTER
    @anno
    get classGetter(): number {
        return 1;
    }

    // CLASS_SETTER
    @anno
    set classSetter(value: number) { }
}

// INTERFACE
@anno
interface TestInterface {
    // INTERFACE_PROPERTY
    @anno
    interfaceProperty: number;

    // INTERFACE_METHOD
    @anno
    interfaceMethod(): void;

    // INTERFACE_GETTER
    @anno
    get interfaceGetter(): number;

    // INTERFACE_SETTER
    @anno
    set interfaceSetter(value: number);
}

// STRUCT
@anno
struct TestStruct { }

// ============================================================================
// Other Targets
// ============================================================================

// LAMBDA
@anno
(a: number): number => a + 1;

// TYPE (generic type parameter and type annotation)
class GenericClass<@anno T > {
    genericField: @anno T;
}

// PARAMETER (function parameter and lambda parameter)
function genericFunction<T>(@anno param: T): void { }

let lambdaParameter = (@anno a: number, @anno b: number): number => a + b;
/* @@? 25:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'NAMESPACE'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 27:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'VARIABLE'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 32:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'VARIABLE'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 36:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'TYPE_ALIAS'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 40:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'ENUMERATION'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 47:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'FUNCTION'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 55:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'FUNCTION_WITH_RECEIVER'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 59:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'CLASS'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 62:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'CLASS_FIELD'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 66:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'CLASS_METHOD'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 70:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'CLASS_GETTER'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 76:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'CLASS_SETTER'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 81:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'INTERFACE'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 88:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'INTERFACE_METHOD'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 92:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'INTERFACE_GETTER'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 96:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'INTERFACE_SETTER'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 101:1 Error Semantic error ESE0364: A 'struct' declaration requires a UI compiler plugin. */
/* @@? 101:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'CLASS'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 109:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'LAMBDA'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 113:21 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'TYPE'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 114:20 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'TYPE'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 118:30 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'PARAMETER'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 120:25 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'PARAMETER'. Allowed targets are INTERFACE_PROPERTY. */
/* @@? 120:42 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'PARAMETER'. Allowed targets are INTERFACE_PROPERTY. */
