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

class A {
    public x : int;

    public constructor() {
        this(5);
    }

    public constructor(
        let tuple: {{c.to_type}} = {{caches.value}};
        let a : A = new A(...tuple);
        let method_result = A.bar(...tuple);
    ) {
        this.x = a;
    }
}

/* @@? 20:9 Error Semantic error ESE0124: Expected 2 arguments, got 1. */
/* @@? 24:9 Error Syntax error ESY0316: The keyword 'let' cannot be used as an identifier. */
/* @@? 24:13 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 24:13 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 24:20 Error Syntax error ESY177354: ArkTS does not support inline object types. Declare a class or interface. */
/* @@? 24:21 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 24:23 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 24:23 Error Syntax error ESY0227: Unexpected token '.'. */
/* @@? 24:31 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 28:18 Error Semantic error ESE0143: Cannot resolve name 'a'. */
