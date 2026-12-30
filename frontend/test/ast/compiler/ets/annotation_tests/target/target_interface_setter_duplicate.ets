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

@Target({targets: [AnnotationTargets.INTERFACE_SETTER, AnnotationTargets.INTERFACE_GETTER, AnnotationTargets.INTERFACE_SETTER]})
@Retention("SOURCE")
@interface anno{ }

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

@anno
let topLevelVar: number = 1;
/* @@? 16:92 Error Semantic error ESE263981: Duplicate annotation target 'INTERFACE_SETTER'. */
/* @@? 21:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'INTERFACE'. Allowed targets are INTERFACE_SETTER, INTERFACE_GETTER. */
/* @@? 24:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'INTERFACE_PROPERTY'. Allowed targets are INTERFACE_SETTER, INTERFACE_GETTER. */
/* @@? 28:6 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'INTERFACE_METHOD'. Allowed targets are INTERFACE_SETTER, INTERFACE_GETTER. */
/* @@? 40:2 Error Semantic error ESE495032: Annotation 'anno' cannot be applied to 'VARIABLE'. Allowed targets are INTERFACE_SETTER, INTERFACE_GETTER. */
